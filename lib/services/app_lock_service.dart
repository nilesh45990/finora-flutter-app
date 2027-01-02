import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/branding.dart';

const String _enabledKey = 'hisabniti.appLock.enabled';
const String _biometricsKey = 'hisabniti.appLock.biometrics';
const String _timeoutKey = 'hisabniti.appLock.timeout';
const String _pinSaltKey = 'hisabniti.appLock.pinSalt';
const String _pinHashKey = 'hisabniti.appLock.pinHash';
const String _pinFailuresKey = 'hisabniti.appLock.pinFailures';
const String _pinRetryAtKey = 'hisabniti.appLock.pinRetryAt';
const int _pinSaltLength = 24;

// Versioned so a stronger setting can replace older hashes at the next unlock.
const String _pinHashPrefix = r'pbkdf2-sha256$120000$';
const int _pinHashIterations = 120000;
const int _legacyPinHashRounds = 12000;

const int _attemptsBeforePause = 5;
const List<Duration> _pinPauses = [
  Duration(seconds: 30),
  Duration(minutes: 1),
  Duration(minutes: 5),
  Duration(minutes: 15),
  Duration(hours: 1),
];

const FlutterSecureStorage _appLockStorage = FlutterSecureStorage();
final LocalAuthentication _localAuthentication = LocalAuthentication();

/// Notifies the app-wide lock overlay when settings change on the security page.
final ValueNotifier<int> appLockSettingsRevision = ValueNotifier<int>(0);

/// Requests the app-wide lock screen from an explicit user action.
final ValueNotifier<int> appLockRequest = ValueNotifier<int>(0);

enum AppLockTimeout {
  immediately('Immediately', Duration.zero),
  oneMinute('After 1 minute', Duration(minutes: 1)),
  fiveMinutes('After 5 minutes', Duration(minutes: 5));

  final String label;
  final Duration duration;

  const AppLockTimeout(this.label, this.duration);
}

class AppLockSettings {
  final bool enabled;
  final bool biometricsEnabled;
  final AppLockTimeout timeout;

  const AppLockSettings({
    required this.enabled,
    required this.biometricsEnabled,
    required this.timeout,
  });
}

enum PinCheckStatus { accepted, rejected, paused, unavailable }

class PinCheck {
  final PinCheckStatus status;

  /// When the next attempt is allowed, if attempts are paused.
  final DateTime? retryAt;

  const PinCheck(this.status, {this.retryAt});

  bool get accepted => status == PinCheckStatus.accepted;
}

/// User-facing reason a PIN check did not succeed.
String pinCheckMessage(PinCheck check) => switch (check.status) {
  PinCheckStatus.accepted => '',
  PinCheckStatus.rejected => 'That PIN is incorrect.',
  PinCheckStatus.paused => _pauseMessage(check.retryAt),
  PinCheckStatus.unavailable =>
    'Your PIN is no longer available on this device. Sign out and sign in again to set a new one.',
};

String _pauseMessage(DateTime? retryAt) {
  final seconds = retryAt?.difference(DateTime.now()).inSeconds ?? 0;
  final wait = seconds > Duration.secondsPerMinute
      ? '${(seconds / Duration.secondsPerMinute).ceil()} minutes'
      : '${max(seconds + 1, 1)} seconds';
  return 'Too many attempts. Try again in $wait.';
}

class AppLockService {
  AppLockService._();

  static Future<bool> lockNow() async {
    if (!(await load()).enabled) return false;
    appLockRequest.value++;
    return true;
  }

  static Future<AppLockSettings> load() async {
    final preferences = await SharedPreferences.getInstance();
    final timeoutName = preferences.getString(_timeoutKey);
    final timeout = AppLockTimeout.values.firstWhere(
      (value) => value.name == timeoutName,
      orElse: () => AppLockTimeout.immediately,
    );
    return AppLockSettings(
      enabled: preferences.getBool(_enabledKey) ?? false,
      biometricsEnabled: preferences.getBool(_biometricsKey) ?? false,
      timeout: timeout,
    );
  }

  static Future<void> enableWithPin(String pin) async {
    _validatePin(pin);
    await _storePin(pin);

    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_enabledKey, true);
    await preferences.setString(_timeoutKey, AppLockTimeout.immediately.name);
    appLockSettingsRevision.value++;
  }

  static Future<void> changePin(String pin) async {
    _validatePin(pin);
    final settings = await load();
    if (!settings.enabled) throw StateError('App lock is not enabled');
    await _storePin(pin);
  }

  static Future<void> disable() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_enabledKey, false);
    await preferences.setBool(_biometricsKey, false);
    await _appLockStorage.delete(key: _pinSaltKey);
    await _appLockStorage.delete(key: _pinHashKey);
    await _clearPinFailures();
    appLockSettingsRevision.value++;
  }

  static Future<void> setBiometricsEnabled(bool enabled) async {
    if (enabled && !await canUseBiometrics()) {
      throw StateError('Biometric authentication is unavailable');
    }
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_biometricsKey, enabled);
    appLockSettingsRevision.value++;
  }

  static Future<void> setTimeout(AppLockTimeout timeout) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_timeoutKey, timeout.name);
    appLockSettingsRevision.value++;
  }

  /// Checks the PIN on this device. Failures are saved in secure storage, so
  /// restarting the app does not reset the limit.
  static Future<PinCheck> verifyPin(String pin) async {
    final salt = await _appLockStorage.read(key: _pinSaltKey);
    final expected = await _appLockStorage.read(key: _pinHashKey);
    if (salt == null || expected == null) {
      return const PinCheck(PinCheckStatus.unavailable);
    }
    final pausedUntil = await pinRetryAt();
    if (pausedUntil != null) {
      return PinCheck(PinCheckStatus.paused, retryAt: pausedUntil);
    }

    // Count the attempt first, so closing the app during the check cannot
    // give a free guess.
    final failures = await _pinFailures() + 1;
    final pause = _pauseAfter(failures);
    final retryAt = pause == null ? null : DateTime.now().add(pause);
    if (retryAt != null) {
      await _appLockStorage.write(
        key: _pinRetryAtKey,
        value: '${retryAt.millisecondsSinceEpoch}',
      );
    }
    await _appLockStorage.write(key: _pinFailuresKey, value: '$failures');

    final isLegacy = !expected.startsWith(_pinHashPrefix);
    final actual = await compute(isLegacy ? _legacyHashPin : _hashPin, (
      pin,
      salt,
    ));
    if (!_constantTimeEquals(actual, expected)) {
      return PinCheck(
        retryAt == null ? PinCheckStatus.rejected : PinCheckStatus.paused,
        retryAt: retryAt,
      );
    }
    await _clearPinFailures();
    if (isLegacy) await _storePin(pin);
    return const PinCheck(PinCheckStatus.accepted);
  }

  /// When PIN entry is allowed again, or null if it is allowed now.
  static Future<DateTime?> pinRetryAt() async {
    final stored = int.tryParse(
      await _appLockStorage.read(key: _pinRetryAtKey) ?? '',
    );
    if (stored == null) return null;
    final now = DateTime.now();
    final retryAt = DateTime.fromMillisecondsSinceEpoch(stored);
    if (!retryAt.isAfter(now)) return null;
    // A device clock that moved backwards must not extend the pause.
    final longest = now.add(_pinPauses.last);
    return retryAt.isAfter(longest) ? longest : retryAt;
  }

  static Future<void> _clearPinFailures() async {
    await _appLockStorage.delete(key: _pinFailuresKey);
    await _appLockStorage.delete(key: _pinRetryAtKey);
  }

  static Future<int> _pinFailures() async =>
      int.tryParse(await _appLockStorage.read(key: _pinFailuresKey) ?? '') ?? 0;

  static Duration? _pauseAfter(int failures) {
    final index = failures - _attemptsBeforePause;
    if (index < 0) return null;
    return _pinPauses[min(index, _pinPauses.length - 1)];
  }

  static Future<void> _storePin(String pin) async {
    final salt = base64UrlEncode(
      List<int>.generate(_pinSaltLength, (_) => Random.secure().nextInt(256)),
    );
    final hash = await compute(_hashPin, (pin, salt));
    await _appLockStorage.write(key: _pinSaltKey, value: salt);
    await _appLockStorage.write(key: _pinHashKey, value: hash);
  }

  static Future<bool> canUseBiometrics() async {
    try {
      return await _localAuthentication.isDeviceSupported() &&
          await _localAuthentication.canCheckBiometrics;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> authenticateWithBiometrics() async {
    try {
      final authenticated = await _localAuthentication.authenticate(
        localizedReason:
            'Unlock ${Branding.productName} to view your financial information',
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
          useErrorDialogs: true,
        ),
      );
      if (authenticated) await _clearPinFailures();
      return authenticated;
    } catch (_) {
      return false;
    }
  }

  static bool shouldLock(AppLockSettings settings, DateTime backgroundedAt) {
    if (!settings.enabled) return false;
    return DateTime.now().difference(backgroundedAt) >=
        settings.timeout.duration;
  }

  static void _validatePin(String pin) {
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      throw ArgumentError('PIN must contain 4 to 6 digits');
    }
  }

  /// PBKDF2-HMAC-SHA256 with a single 32-byte output block.
  static String _hashPin((String, String) input) {
    final (pin, salt) = input;
    final hmac = Hmac(sha256, utf8.encode(pin));
    var block = hmac.convert([...base64Url.decode(salt), 0, 0, 0, 1]).bytes;
    final result = List<int>.of(block);
    for (var round = 1; round < _pinHashIterations; round++) {
      block = hmac.convert(block).bytes;
      for (var index = 0; index < result.length; index++) {
        result[index] ^= block[index];
      }
    }
    return '$_pinHashPrefix${base64UrlEncode(result)}';
  }

  /// Checks PINs saved by earlier versions until their next successful unlock.
  static String _legacyHashPin((String, String) input) {
    final (pin, salt) = input;
    List<int> bytes = utf8.encode('$salt:$pin');
    for (var round = 0; round < _legacyPinHashRounds; round++) {
      bytes = sha256.convert(bytes).bytes;
    }
    return base64UrlEncode(bytes);
  }

  static bool _constantTimeEquals(String left, String right) {
    if (left.length != right.length) return false;
    var difference = 0;
    for (var index = 0; index < left.length; index++) {
      difference |= left.codeUnitAt(index) ^ right.codeUnitAt(index);
    }
    return difference == 0;
  }
}

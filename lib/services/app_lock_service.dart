import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/branding.dart';

const String _enabledKey = 'finora.appLock.enabled';
const String _biometricsKey = 'finora.appLock.biometrics';
const String _timeoutKey = 'finora.appLock.timeout';
const String _pinSaltKey = 'finora.appLock.pinSalt';
const String _pinHashKey = 'finora.appLock.pinHash';
const int _pinHashRounds = 12000;

const FlutterSecureStorage _appLockStorage = FlutterSecureStorage();
final LocalAuthentication _localAuthentication = LocalAuthentication();

/// Notifies the app-wide lock overlay when settings change on the security page.
final ValueNotifier<int> appLockSettingsRevision = ValueNotifier<int>(0);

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

class AppLockService {
  AppLockService._();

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
    final saltBytes = List<int>.generate(
      24,
      (_) => Random.secure().nextInt(256),
    );
    final salt = base64UrlEncode(saltBytes);
    final hash = _hashPin(pin, salt);
    await _appLockStorage.write(key: _pinSaltKey, value: salt);
    await _appLockStorage.write(key: _pinHashKey, value: hash);

    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_enabledKey, true);
    await preferences.setString(_timeoutKey, AppLockTimeout.immediately.name);
    appLockSettingsRevision.value++;
  }

  static Future<void> changePin(String pin) async {
    _validatePin(pin);
    final settings = await load();
    if (!settings.enabled) throw StateError('App lock is not enabled');
    final saltBytes = List<int>.generate(
      24,
      (_) => Random.secure().nextInt(256),
    );
    final salt = base64UrlEncode(saltBytes);
    await _appLockStorage.write(key: _pinSaltKey, value: salt);
    await _appLockStorage.write(key: _pinHashKey, value: _hashPin(pin, salt));
  }

  static Future<void> disable() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_enabledKey, false);
    await preferences.setBool(_biometricsKey, false);
    await _appLockStorage.delete(key: _pinSaltKey);
    await _appLockStorage.delete(key: _pinHashKey);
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

  static Future<bool> verifyPin(String pin) async {
    final salt = await _appLockStorage.read(key: _pinSaltKey);
    final expected = await _appLockStorage.read(key: _pinHashKey);
    if (salt == null || expected == null) return false;
    return _constantTimeEquals(_hashPin(pin, salt), expected);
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
      return await _localAuthentication.authenticate(
        localizedReason: 'Unlock ${Branding.productName} to view your financial information',
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
          useErrorDialogs: true,
        ),
      );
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

  static String _hashPin(String pin, String salt) {
    List<int> bytes = utf8.encode('$salt:$pin');
    for (var round = 0; round < _pinHashRounds; round++) {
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

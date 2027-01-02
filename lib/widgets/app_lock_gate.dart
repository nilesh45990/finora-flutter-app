import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/branding.dart';
import '../services/app_lock_service.dart';
import '../services/auth_api.dart';
import '../theme/app_colors.dart';

class AppLockGate extends StatefulWidget {
  final Widget child;
  final VoidCallback? onSignedOut;
  final VoidCallback? onForgotPin;
  final bool requireUnlock;
  final FutureOr<void> Function()? onUnlocked;

  const AppLockGate({
    super.key,
    required this.child,
    this.onSignedOut,
    this.onForgotPin,
    this.requireUnlock = false,
    this.onUnlocked,
  });

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  final _pinController = TextEditingController();
  AppLockSettings? _settings;
  DateTime? _backgroundedAt;
  DateTime? _retryAt;
  Timer? _retryTimer;
  bool _ready = false;
  bool _locked = false;
  bool _authenticating = false;
  bool _showResetConfirmation = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    appLockSettingsRevision.addListener(_reloadSettings);
    appLockRequest.addListener(_lockNow);
    unawaited(_loadInitialState());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    appLockSettingsRevision.removeListener(_reloadSettings);
    appLockRequest.removeListener(_lockNow);
    _retryTimer?.cancel();
    _pinController.dispose();
    super.dispose();
  }

  void _lockNow() {
    unawaited(() async {
      final settings = await AppLockService.load();
      final hasSession = await hasLocalSession();
      if (!mounted || !settings.enabled || !hasSession) return;
      setState(() {
        _settings = settings;
        _locked = true;
        _error = null;
        _pinController.clear();
      });
      unawaited(_restorePinPause());
      if (settings.biometricsEnabled && widget.requireUnlock) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _tryBiometrics());
      }
    }());
  }

  Future<void> _loadInitialState() async {
    final settings = await AppLockService.load();
    final shouldLock =
        widget.requireUnlock || (settings.enabled && await hasLocalSession());
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _locked = shouldLock;
      _ready = true;
    });
    if (settings.enabled) unawaited(_restorePinPause());
    if (_locked && settings.biometricsEnabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _tryBiometrics());
    }
  }

  void _reloadSettings() {
    unawaited(() async {
      final settings = await AppLockService.load();
      if (!mounted) return;
      setState(() {
        _settings = settings;
        if (!settings.enabled) _locked = false;
      });
    }());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_ready || _authenticating) {
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _backgroundedAt = DateTime.now();
      if (_settings?.enabled == true &&
          _settings?.timeout == AppLockTimeout.immediately) {
        setState(() => _locked = true);
      }
      return;
    }
    if (state != AppLifecycleState.resumed) return;
    final settings = _settings;
    final backgroundedAt = _backgroundedAt;
    _backgroundedAt = null;
    if (settings == null ||
        backgroundedAt == null ||
        !AppLockService.shouldLock(settings, backgroundedAt)) {
      return;
    }
    setState(() {
      _locked = true;
      _error = null;
      _pinController.clear();
    });
    unawaited(_restorePinPause());
    if (settings.biometricsEnabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _tryBiometrics());
    }
  }

  Future<void> _tryBiometrics() async {
    final settings = _settings;
    if (!_locked || _authenticating || settings?.biometricsEnabled != true) {
      return;
    }
    setState(() {
      _authenticating = true;
      _error = null;
    });
    final authenticated = await AppLockService.authenticateWithBiometrics();
    if (!mounted) return;
    if (authenticated) {
      await _completeUnlock();
      return;
    }
    setState(() {
      _authenticating = false;
    });
  }

  Future<void> _completeUnlock() async {
    try {
      await widget.onUnlocked?.call();
      if (!mounted) return;
      setState(() {
        _locked = false;
        _authenticating = false;
        _pinController.clear();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _authenticating = false;
        _error = 'Could not resume your session. Try again.';
      });
    }
  }

  Future<void> _verifyPin() async {
    final retryAt = _retryAt;
    if (_authenticating ||
        (retryAt != null && DateTime.now().isBefore(retryAt))) {
      return;
    }
    final pin = _pinController.text;
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
      setState(() => _error = 'Enter your 4–6 digit PIN.');
      return;
    }
    setState(() {
      _authenticating = true;
      _error = null;
    });
    final PinCheck check;
    try {
      check = await AppLockService.verifyPin(pin);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _authenticating = false;
        _error = 'Could not check your PIN. Try again.';
      });
      return;
    }
    if (!mounted) return;
    if (check.accepted) {
      await _completeUnlock();
      return;
    }
    setState(() {
      _authenticating = false;
      _pinController.clear();
    });
    _showPinCheck(check);
  }

  /// Shows why the PIN was refused and re-enables entry when a pause ends.
  void _showPinCheck(PinCheck check) {
    final retryAt = check.retryAt;
    setState(() {
      _error = pinCheckMessage(check);
      _retryAt = retryAt;
    });
    _retryTimer?.cancel();
    if (retryAt == null) return;
    _retryTimer = Timer(retryAt.difference(DateTime.now()), () {
      if (!mounted) return;
      setState(() {
        _retryAt = null;
        _error = null;
      });
    });
  }

  /// A pause started before a restart, or on another lock screen, still applies.
  Future<void> _restorePinPause() async {
    final retryAt = await AppLockService.pinRetryAt();
    if (!mounted || retryAt == null) return;
    _showPinCheck(PinCheck(PinCheckStatus.paused, retryAt: retryAt));
  }

  Future<void> _forgotPin() async {
    if (_authenticating) return;
    setState(() => _authenticating = true);
    await AppLockService.disable();
    if (!mounted) return;
    setState(() {
      _authenticating = false;
      _locked = false;
      _showResetConfirmation = false;
      _pinController.clear();
    });
    widget.onForgotPin?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const ColoredBox(
        color: AppColors.pageBackground,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (!_locked) return widget.child;
    // Keep the navigator mounted while its content is hidden so unlocking returns
    // the user to the exact page they were viewing before the app was backgrounded.
    return Stack(
      children: [
        Offstage(offstage: true, child: widget.child),
        Positioned.fill(child: _lockScreen()),
      ],
    );
  }

  Widget _lockScreen() {
    final biometricsEnabled = _settings?.biometricsEnabled == true;
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: AppColors.pageBackground,
        body: AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.dark,
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: AppRadii.pagePanel,
                      side: const BorderSide(color: AppColors.cardBorder),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 58,
                            height: 58,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppColors.primarySoft,
                            ),
                            child: const Icon(
                              Icons.lock_rounded,
                              color: AppColors.primary,
                              size: 28,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            '${Branding.productName} is locked',
                            style: textStyle(
                              AppTextSizes.headline,
                              weight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            biometricsEnabled
                                ? 'Use biometrics or your ${Branding.productName} PIN to continue.'
                                : 'Enter your ${Branding.productName} PIN to continue.',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.dmSans(
                              fontSize: AppTextSizes.label,
                              height: 1.5,
                              color: AppColors.muted,
                            ),
                          ),
                          const SizedBox(height: 22),
                          ...[
                            TextField(
                              controller: _pinController,
                              autofocus: !biometricsEnabled,
                              obscureText: true,
                              obscuringCharacter: '●',
                              maxLength: 6,
                              keyboardType: TextInputType.number,
                              textInputAction: TextInputAction.done,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              onSubmitted: (_) => _verifyPin(),
                              decoration: InputDecoration(
                                labelText: 'App lock PIN',
                                counterText: '',
                                errorText: _error,
                              ),
                            ),
                            const SizedBox(height: 14),
                            FilledButton(
                              onPressed: _authenticating || _retryAt != null
                                  ? null
                                  : _verifyPin,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(48),
                              ),
                              child: Text(
                                _authenticating ? 'Checking…' : 'Unlock',
                              ),
                            ),
                            if (biometricsEnabled) ...[
                              const SizedBox(height: 10),
                              TextButton.icon(
                                onPressed: _authenticating
                                    ? null
                                    : _tryBiometrics,
                                icon: const Icon(Icons.fingerprint_rounded),
                                label: const Text('Use biometrics'),
                              ),
                            ],
                          ],
                          if (!_showResetConfirmation)
                            TextButton(
                              onPressed: _authenticating
                                  ? null
                                  : () => setState(
                                      () => _showResetConfirmation = true,
                                    ),
                              child: const Text(
                                'Forgot PIN? Sign in with Password',
                              ),
                            )
                          else
                            Container(
                              margin: const EdgeInsets.only(top: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.warningSoft,
                                borderRadius: AppRadii.control,
                              ),
                              child: Column(
                                children: [
                                  Text(
                                    'This clears the PIN and biometrics on this device. Sign in with your account password to continue.',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.dmSans(
                                      fontSize: 12,
                                      color: AppColors.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      TextButton(
                                        onPressed: _authenticating
                                            ? null
                                            : () => setState(
                                                () => _showResetConfirmation =
                                                    false,
                                              ),
                                        child: const Text('Cancel'),
                                      ),
                                      const SizedBox(width: 8),
                                      FilledButton(
                                        onPressed: _authenticating
                                            ? null
                                            : _forgotPin,
                                        child: const Text(
                                          'Sign in with Password',
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../constants/features.dart';
import '../constants/branding.dart';
import '../services/app_lock_service.dart';
import '../services/auth_api.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';

class SecuritySettingsPage extends StatefulWidget {
  const SecuritySettingsPage({super.key});

  @override
  State<SecuritySettingsPage> createState() => _SecuritySettingsPageState();
}

class _SecuritySettingsPageState extends State<SecuritySettingsPage> {
  AppLockSettings? _settings;
  Map<String, dynamic>? _user;
  bool _biometricsAvailable = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final results = await Future.wait([
      AppLockService.load(),
      AppLockService.canUseBiometrics(),
      getStoredUser(),
    ]);
    if (!mounted) return;
    setState(() {
      _settings = results[0] as AppLockSettings;
      _biometricsAvailable = results[1] as bool;
      _user = results[2] as Map<String, dynamic>?;
    });
  }

  Future<void> _setAppLock(bool enabled) async {
    if (_saving) return;
    if (enabled) {
      final pin = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const _CreatePinDialog(),
      );
      if (pin == null || !mounted) return;
      await _runSave(() => AppLockService.enableWithPin(pin));
      await AppLockService.lockNow();
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Turn off app lock?'),
        content: const Text(
          '${Branding.productName} will no longer ask for your PIN or biometrics when the app is reopened.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Turn off'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _runSave(AppLockService.disable);
    }
  }

  Future<void> _setBiometrics(bool enabled) async {
    if (_saving) return;
    if (enabled) {
      final authenticated = await AppLockService.authenticateWithBiometrics();
      if (!authenticated) {
        _message('Biometric authentication was not completed.');
        return;
      }
    }
    await _runSave(() => AppLockService.setBiometricsEnabled(enabled));
  }

  Future<void> _changePin() async {
    final currentPin = await showDialog<String>(
      context: context,
      builder: (_) => const _VerifyPinDialog(),
    );
    if (currentPin == null || !mounted) return;
    final check = await AppLockService.verifyPin(currentPin);
    if (!check.accepted) {
      _message(pinCheckMessage(check));
      return;
    }
    if (!mounted) return;
    final pin = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _CreatePinDialog(title: 'Choose a new PIN'),
    );
    if (pin == null) return;
    await _runSave(() => AppLockService.changePin(pin));
    _message('Your app lock PIN was changed.');
  }

  Future<void> _runSave(Future<void> Function() action) async {
    setState(() => _saving = true);
    try {
      await action();
      await _load();
    } catch (_) {
      _message('Could not update the security setting.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out of this device?'),
        content: const Text(
          smsImportFeatureEnabled
              ? 'Automatic SMS import will pause until you sign in again.'
              : 'You will need your email and password to sign in again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    await logout();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/dashboard', (_) => false);
  }

  void _message(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    return AppShell(
      title: 'Security',
      sub: 'Protect your financial information on this device',
      selectedId: 'settings',
      body: settings == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                _appLockCard(settings),
                const SizedBox(height: 16),
                _accountSecurityCard(),
                const SizedBox(height: 16),
                _currentSessionCard(),
              ],
            ),
    );
  }

  Widget _appLockCard(AppLockSettings settings) {
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const _SecurityIcon(icon: Icons.phonelink_lock_rounded),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'App lock',
                      style: ink(
                        AppTextSizes.bodyLarge,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Require a ${Branding.productName} PIN before showing financial data.',
                      style: muted(AppTextSizes.small),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: settings.enabled,
                onChanged: _saving ? null : _setAppLock,
              ),
            ],
          ),
          if (settings.enabled) ...[
            const SizedBox(height: 18),
            const Divider(height: 1),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _saving ? null : AppLockService.lockNow,
              icon: const Icon(Icons.lock_rounded),
              label: const Text('Lock app now'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<AppLockTimeout>(
              initialValue: settings.timeout,
              decoration: InputDecoration(
                labelText: 'Lock ${Branding.productName}',
              ),
              items: [
                for (final timeout in AppLockTimeout.values)
                  DropdownMenuItem(value: timeout, child: Text(timeout.label)),
              ],
              onChanged: _saving
                  ? null
                  : (value) {
                      if (value != null) {
                        _runSave(() => AppLockService.setTimeout(value));
                      }
                    },
            ),
            const SizedBox(height: 10),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              value: settings.biometricsEnabled,
              onChanged: !_biometricsAvailable || _saving
                  ? null
                  : _setBiometrics,
              title: Text(
                'Use biometrics',
                style: ink(AppTextSizes.body, weight: FontWeight.w600),
              ),
              subtitle: Text(
                _biometricsAvailable
                    ? 'Use fingerprint, face, or your device biometric method.'
                    : 'No enrolled biometric method is available on this device.',
                style: muted(AppTextSizes.small),
              ),
              secondary: const Icon(Icons.fingerprint_rounded),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _saving ? null : _changePin,
              icon: const Icon(Icons.pin_outlined),
              label: const Text('Change app lock PIN'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _accountSecurityCard() {
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const _SecurityIcon(icon: Icons.password_rounded),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Account password',
                      style: ink(
                        AppTextSizes.bodyLarge,
                        weight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Changing your password signs out other active sessions.',
                      style: muted(AppTextSizes.small),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          OutlinedButton(
            onPressed: _saving
                ? null
                : () => Navigator.of(context).pushNamed('/change-password'),
            child: const Text('Change password'),
          ),
        ],
      ),
    );
  }

  Widget _currentSessionCard() {
    final email = _user?['email']?.toString();
    final platform = switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android device',
      TargetPlatform.iOS => 'iPhone or iPad',
      TargetPlatform.macOS => 'Mac',
      TargetPlatform.windows => 'Windows device',
      TargetPlatform.linux => 'Linux device',
      TargetPlatform.fuchsia => 'This device',
    };
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Current login',
            style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w600),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const _SecurityIcon(icon: Icons.smartphone_rounded),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      platform,
                      style: ink(AppTextSizes.body, weight: FontWeight.w600),
                    ),
                    Text(
                      email == null || email.isEmpty
                          ? 'Current ${Branding.productName} session'
                          : email,
                      style: muted(AppTextSizes.small),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Credentials protected by encrypted device storage',
                      style: textStyle(
                        AppTextSizes.caption,
                        color: AppColors.successInk,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (signedIn.value)
            OutlinedButton.icon(
              onPressed: _saving ? null : _signOut,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.dangerInk,
                side: const BorderSide(color: AppColors.errorBorder),
              ),
              icon: const Icon(Icons.logout_rounded),
              label: const Text('Sign out of this device'),
            )
          else
            FilledButton(
              onPressed: () => Navigator.of(context).pushNamed('/login'),
              child: const Text('Sign in or create an account'),
            ),
        ],
      ),
    );
  }
}

class _SecurityIcon extends StatelessWidget {
  final IconData icon;

  const _SecurityIcon({required this.icon});

  @override
  Widget build(BuildContext context) => Container(
    width: 42,
    height: 42,
    decoration: BoxDecoration(
      color: AppColors.primarySoft,
      borderRadius: AppRadii.control,
    ),
    child: Icon(icon, color: AppColors.primary, size: 21),
  );
}

class _VerifyPinDialog extends StatefulWidget {
  const _VerifyPinDialog();

  @override
  State<_VerifyPinDialog> createState() => _VerifyPinDialogState();
}

class _VerifyPinDialogState extends State<_VerifyPinDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Enter current PIN'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      obscureText: true,
      maxLength: 6,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: const InputDecoration(
        labelText: 'Current PIN',
        counterText: '',
      ),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: RegExp(r'^\d{4,6}$').hasMatch(_controller.text)
            ? _submit
            : null,
        child: const Text('Continue'),
      ),
    ],
  );

  void _submit() {
    if (RegExp(r'^\d{4,6}$').hasMatch(_controller.text)) {
      Navigator.pop(context, _controller.text);
    }
  }
}

class _CreatePinDialog extends StatefulWidget {
  final String title;

  const _CreatePinDialog({this.title = 'Create an app lock PIN'});

  @override
  State<_CreatePinDialog> createState() => _CreatePinDialogState();
}

class _CreatePinDialogState extends State<_CreatePinDialog> {
  final _pinController = TextEditingController();
  final _confirmationController = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _pinController.dispose();
    _confirmationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Choose 4–6 digits. This PIN is only for unlocking ${Branding.productName} on this device.',
        ),
        const SizedBox(height: 16),
        _pinField(_pinController, 'New PIN'),
        const SizedBox(height: 12),
        _pinField(_confirmationController, 'Confirm PIN', submit: true),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              _error!,
              style: const TextStyle(
                color: AppColors.dangerInk,
                fontSize: AppTextSizes.small,
              ),
            ),
          ),
        ],
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Save PIN')),
    ],
  );

  Widget _pinField(
    TextEditingController controller,
    String label, {
    bool submit = false,
  }) => TextField(
    controller: controller,
    autofocus: controller == _pinController,
    obscureText: true,
    maxLength: 6,
    keyboardType: TextInputType.number,
    textInputAction: submit ? TextInputAction.done : TextInputAction.next,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    onSubmitted: submit ? (_) => _submit() : null,
    decoration: InputDecoration(labelText: label, counterText: ''),
  );

  void _submit() {
    final pin = _pinController.text;
    setState(() {
      if (!RegExp(r'^\d{4,6}$').hasMatch(pin)) {
        _error = 'PIN must contain 4–6 digits.';
      } else if (pin != _confirmationController.text) {
        _error = 'PINs do not match.';
      } else {
        _error = null;
      }
    });
    if (_error == null) Navigator.pop(context, pin);
  }
}

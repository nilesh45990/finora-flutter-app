import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/branding.dart';
import '../services/auth_api.dart';
import '../theme/app_colors.dart';
import '../utils/navigation.dart';

/// Port of finora-web/src/pages/ChangePassword.tsx (+ ChangePassword.css).
///
/// Same fields and live password-requirement checklist as the web form.
/// On success it clears the fields and shows an inline success alert.

class ChangePasswordPage extends StatefulWidget {
  const ChangePasswordPage({super.key});

  @override
  State<ChangePasswordPage> createState() => _ChangePasswordPageState();
}

class _PasswordRule {
  final String label;
  final bool Function(String) test;
  const _PasswordRule(this.label, this.test);
}

final List<_PasswordRule> _passwordRules = [
  _PasswordRule('At least 8 characters', (v) => v.length >= 8),
  _PasswordRule('One uppercase letter', (v) => v.contains(RegExp(r'[A-Z]'))),
  _PasswordRule('One lowercase letter', (v) => v.contains(RegExp(r'[a-z]'))),
  _PasswordRule('One number', (v) => v.contains(RegExp(r'[0-9]'))),
];

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _showPasswords = false;
  bool _saving = false;
  String? _error;
  bool _success = false;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  List<bool> get _rulesPassed =>
      _passwordRules.map((rule) => rule.test(_newCtrl.text)).toList();

  bool get _passwordIsStrong => _rulesPassed.every((passed) => passed);

  bool get _passwordsMatch =>
      _newCtrl.text.isNotEmpty && _newCtrl.text == _confirmCtrl.text;

  bool get _differentFromCurrent =>
      _currentCtrl.text.isNotEmpty &&
      _newCtrl.text.isNotEmpty &&
      _currentCtrl.text != _newCtrl.text;

  bool get _canSubmit =>
      _currentCtrl.text.isNotEmpty &&
      _passwordIsStrong &&
      _passwordsMatch &&
      _differentFromCurrent &&
      !_saving;

  void _onFieldChanged() {
    // The checklist, match message, and submit state all derive from the
    // controllers, so every edit must rebuild the page.
    setState(() {
      _error = null;
      _success = false;
    });
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() {
      _saving = true;
      _error = null;
      _success = false;
    });
    try {
      await changePassword(
        currentPassword: _currentCtrl.text,
        newPassword: _newCtrl.text,
      );
      if (!mounted) return;
      setState(() {
        _currentCtrl.clear();
        _newCtrl.clear();
        _confirmCtrl.clear();
        _success = true;
      });
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.message.isEmpty
            ? 'Could not change password'
            : err.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Could not change password');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: AppColors.pageBackground,
        appBar: AppBar(
          backgroundColor: AppColors.pageBackground,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          centerTitle: true,
          systemOverlayStyle: SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: AppColors.card,
            systemNavigationBarIconBrightness: Brightness.dark,
          ),
          leading: IconButton(
            onPressed: _saving ? null : () => goBackOrTo(context, '/settings'),
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(
            'Change Password',
            style: textStyle(
              AppTextSizes.title,
              weight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _guideCard(),
                    const SizedBox(height: 20),
                    _whiteCard(
                      Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Change Password',
                              style: textStyle(
                                AppTextSizes.bodyLarge,
                                weight: FontWeight.w600,
                                color: AppColors.ink,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Enter your current password, then choose a strong new password.',
                              style: GoogleFonts.dmSans(
                                fontSize: AppTextSizes.small,
                                height: 1.5,
                                color: AppColors.muted,
                              ),
                            ),
                            const SizedBox(height: 16),
                            if (_error != null) ...[
                              _alert(_error!, error: true),
                              const SizedBox(height: 14),
                            ],
                            if (_success) ...[
                              _alert(
                                'Your password was changed successfully.',
                                error: false,
                              ),
                              const SizedBox(height: 14),
                            ],
                            _passwordField(
                              controller: _currentCtrl,
                              autofillHints: const [AutofillHints.password],
                              label: 'Current Password',
                              hint: 'Enter current password',
                              textInputAction: TextInputAction.next,
                            ),
                            const SizedBox(height: 14),
                            _passwordField(
                              controller: _newCtrl,
                              autofillHints: const [AutofillHints.newPassword],
                              label: 'New Password',
                              hint: 'Create a strong password',
                              textInputAction: TextInputAction.next,
                            ),
                            const SizedBox(height: 14),
                            _passwordField(
                              controller: _confirmCtrl,
                              autofillHints: const [AutofillHints.newPassword],
                              label: 'Confirm New Password',
                              hint: 'Repeat new password',
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) {
                                if (_canSubmit) _submit();
                              },
                            ),
                            if (_confirmCtrl.text.isNotEmpty &&
                                !_passwordsMatch) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Passwords do not match.',
                                style: textStyle(
                                  AppTextSizes.small,
                                  color: AppColors.dangerInk,
                                ),
                              ),
                            ],
                            const SizedBox(height: 6),
                            _showCheckbox(),
                          ],
                        ),
                      ),
                    ),
                    if (_keyboardOpen) ...[
                      const SizedBox(height: 16),
                      _actionButtons(),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        bottomNavigationBar: _keyboardOpen ? null : _actionBar(),
      ),
    );
  }

  bool get _keyboardOpen => MediaQuery.viewInsetsOf(context).bottom > 0;

  Widget _passwordField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required TextInputAction textInputAction,
    required List<String> autofillHints,
    ValueChanged<String>? onSubmitted,
  }) {
    return TextField(
      controller: controller,
      autofillHints: autofillHints,
      obscureText: !_showPasswords,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: textInputAction,
      onChanged: (_) => _onFieldChanged(),
      onSubmitted: onSubmitted,
      style: textStyle(AppTextSizes.body, color: AppColors.ink),
      decoration: _decoration(label, hint).copyWith(
        suffixIcon: IconButton(
          tooltip: _showPasswords ? 'Hide password' : 'Show password',
          icon: Icon(
            _showPasswords
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
            size: 20,
            color: AppColors.muted,
          ),
          onPressed: () => setState(() => _showPasswords = !_showPasswords),
        ),
      ),
    );
  }

  Widget _showCheckbox() {
    return InkWell(
      onTap: () => setState(() => _showPasswords = !_showPasswords),
      borderRadius: AppRadii.compact,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Checkbox(
              value: _showPasswords,
              onChanged: (value) =>
                  setState(() => _showPasswords = value ?? false),
              activeColor: AppColors.primary,
              visualDensity: VisualDensity.compact,
            ),
            const SizedBox(width: 4),
            Text('Show passwords', style: muted(AppTextSizes.small)),
          ],
        ),
      ),
    );
  }

  Widget _guideCard() {
    return _whiteCard(
      Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 46,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: const BorderRadius.vertical(
                      top: AppRadii.cardRadius,
                      bottom: AppRadii.sheetRadius,
                    ),
                    gradient: const LinearGradient(
                      colors: [AppColors.primary, AppColors.logoGradientEnd],
                    ),
                  ),
                  child: const Icon(
                    Icons.shield_outlined,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Password requirements',
                        style: ink(
                          AppTextSizes.bodyLarge,
                          weight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Use a password that is difficult to guess and unique to ${Branding.productName}.',
                        style: GoogleFonts.dmSans(
                          fontSize: AppTextSizes.small,
                          height: 1.5,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < _passwordRules.length; i++)
              _ruleRow(_passwordRules[i].label, _rulesPassed[i]),
            _ruleRow('Different from current password', _differentFromCurrent),
          ],
        ),
      ),
    );
  }

  Widget _ruleRow(String label, bool passed) {
    final color = passed ? AppColors.successInk : AppColors.muted;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: passed ? AppColors.successSoft : AppColors.shellBackground,
              borderRadius: AppRadii.compact,
            ),
            child: Text(
              passed ? '✓' : '○',
              style: textStyle(
                AppTextSizes.small,
                weight: FontWeight.w700,
                color: passed ? AppColors.successInk : AppColors.muted,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: textStyle(
                AppTextSizes.small,
                weight: passed ? FontWeight.w600 : FontWeight.w400,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionBar() {
    return Container(
      color: AppColors.card,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: SafeArea(
        top: false,
        child: Center(
          // A plain Center expands to the maximum height offered to a
          // Scaffold bottomNavigationBar and leaves no room for the body.
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: _actionButtons(),
          ),
        ),
      ),
    );
  }

  Widget _actionButtons() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: _saving ? null : () => goBackOrTo(context, '/settings'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              side: const BorderSide(color: AppColors.fieldBorder),
              shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
            ),
            child: Text(
              'Cancel',
              style: textStyle(
                AppTextSizes.bodyLarge,
                weight: FontWeight.w600,
                color: AppColors.bodyText,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 2,
          child: FilledButton(
            onPressed: _canSubmit ? _submit : null,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              disabledBackgroundColor: AppColors.primary.withValues(alpha: .4),
              disabledForegroundColor: Colors.white,
              minimumSize: const Size.fromHeight(54),
              shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
            ),
            child: _saving
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(
                    'Change Password',
                    style: textStyle(
                      AppTextSizes.bodyLarge,
                      weight: FontWeight.w600,
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _alert(String message, {required bool error}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: error ? AppColors.dangerSoft : AppColors.successSoft,
      borderRadius: AppRadii.control,
      border: Border.all(
        color: (error ? AppColors.danger : AppColors.success).withValues(
          alpha: 0.18,
        ),
      ),
    ),
    child: Text(
      message,
      style: textStyle(
        AppTextSizes.small,
        weight: FontWeight.w600,
        color: error ? AppColors.dangerInk : AppColors.successInk,
      ),
    ),
  );

  Widget _whiteCard(Widget child) => Material(
    color: AppColors.card,
    borderRadius: AppRadii.card,
    clipBehavior: Clip.antiAlias,
    child: child,
  );

  InputDecoration _decoration(String label, String hint) => InputDecoration(
    labelText: label,
    hintText: hint,
    floatingLabelBehavior: FloatingLabelBehavior.always,
    labelStyle: textStyle(
      AppTextSizes.body,
      weight: FontWeight.w600,
      color: AppColors.bodyText,
    ),
    hintStyle: textStyle(AppTextSizes.label, color: AppColors.muted),
    filled: true,
    fillColor: AppColors.fieldBackground,
    contentPadding: const EdgeInsets.all(16),
    enabledBorder: OutlineInputBorder(
      borderRadius: AppRadii.card,
      borderSide: const BorderSide(color: AppColors.fieldBorder),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: AppRadii.card,
      borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
    ),
  );
}

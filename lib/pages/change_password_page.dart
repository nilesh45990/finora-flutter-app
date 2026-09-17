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
            style: GoogleFonts.inter(
              fontSize: 18,
              fontWeight: FontWeight.w700,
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
                              style: GoogleFonts.inter(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Enter your current password, then choose a strong new password.',
                              style: GoogleFonts.inter(
                                fontSize: 12,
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
                              label: 'Current Password',
                              hint: 'Enter current password',
                              textInputAction: TextInputAction.next,
                            ),
                            const SizedBox(height: 14),
                            _passwordField(
                              controller: _newCtrl,
                              label: 'New Password',
                              hint: 'Create a strong password',
                              textInputAction: TextInputAction.next,
                            ),
                            const SizedBox(height: 14),
                            _passwordField(
                              controller: _confirmCtrl,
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
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  color: AppColors.danger,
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
    ValueChanged<String>? onSubmitted,
  }) {
    return TextField(
      controller: controller,
      obscureText: !_showPasswords,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: textInputAction,
      onChanged: (_) => _onFieldChanged(),
      onSubmitted: onSubmitted,
      style: GoogleFonts.inter(fontSize: 14, color: AppColors.ink),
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
      borderRadius: BorderRadius.circular(8),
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
            Text('Show passwords', style: muted(12)),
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
                      top: Radius.circular(22),
                      bottom: Radius.circular(26),
                    ),
                    gradient: const LinearGradient(
                      colors: [AppColors.primary, Color(0xFF8B7CF6)],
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
                        style: ink(15, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Use a password that is difficult to guess and unique to ${Branding.productName}.',
                        style: GoogleFonts.inter(
                          fontSize: 12,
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
    final color = passed ? AppColors.success : AppColors.muted;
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
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              passed ? '✓' : '○',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: passed ? AppColors.success : AppColors.muted,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12,
                color: color,
                fontWeight: passed ? FontWeight.w600 : FontWeight.w400,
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
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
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
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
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
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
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
      borderRadius: BorderRadius.circular(10),
      border: Border.all(
        color: (error ? AppColors.danger : AppColors.success).withValues(
          alpha: 0.18,
        ),
      ),
    ),
    child: Text(
      message,
      style: GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: error ? AppColors.danger : AppColors.success,
      ),
    ),
  );

  Widget _whiteCard(Widget child) => Material(
    color: AppColors.card,
    borderRadius: BorderRadius.circular(24),
    clipBehavior: Clip.antiAlias,
    child: child,
  );

  InputDecoration _decoration(String label, String hint) => InputDecoration(
    labelText: label,
    hintText: hint,
    floatingLabelBehavior: FloatingLabelBehavior.always,
    labelStyle: GoogleFonts.inter(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: AppColors.bodyText,
    ),
    hintStyle: GoogleFonts.inter(fontSize: 13, color: AppColors.muted),
    filled: true,
    fillColor: AppColors.fieldBackground,
    contentPadding: const EdgeInsets.all(16),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: AppColors.fieldBorder),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
    ),
  );
}

TextStyle ink(double size, {FontWeight weight = FontWeight.w400}) =>
    GoogleFonts.inter(fontSize: size, fontWeight: weight, color: AppColors.ink);

TextStyle muted(double size, {FontWeight weight = FontWeight.w400}) =>
    GoogleFonts.inter(
      fontSize: size,
      fontWeight: weight,
      color: AppColors.muted,
    );

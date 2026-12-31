import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/branding.dart';
import '../services/auth_api.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Focused account creation form.
///
/// Behavior:
/// - POST signup with trimmed name/email + SHA-256 derived password.
/// - On success show the "One last step" card; the button becomes
///   "Account created" and is disabled, like web.
/// - "Open verification screen →" goes to VerifyEmailPage with the
///   registered email.
/// - Error card on failure; submit disabled unless all fields are set.
class SignupPage extends StatefulWidget {
  const SignupPage({super.key});

  @override
  State<SignupPage> createState() => _SignupPageState();
}

class _SignupPageState extends State<SignupPage> {
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _termsAccepted = false;
  bool _privacyAccepted = false;
  bool _isLoading = false;
  String _error = '';
  String _registeredEmail = '';

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      _nameController.text.isNotEmpty &&
      _emailController.text.isNotEmpty &&
      _passwordController.text.isNotEmpty &&
      _termsAccepted &&
      _privacyAccepted &&
      !_isLoading &&
      _registeredEmail.isEmpty;

  void _clearError() {
    if (_error.isNotEmpty) setState(() => _error = '');
  }

  Future<void> _handleSignup() async {
    if (_registeredEmail.isNotEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _error = '';
      _isLoading = true;
    });
    try {
      final email = await signup(
        name: _nameController.text.trim(),
        email: _emailController.text.trim(),
        password: _passwordController.text,
        termsAccepted: _termsAccepted,
        privacyAccepted: _privacyAccepted,
      );
      if (!mounted) return;
      TextInput.finishAutofillContext();
      setState(() => _registeredEmail = email);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(
        () => _error = err.message.isNotEmpty ? err.message : 'Signup failed',
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Signup failed');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _openVerification() {
    Navigator.of(context)
        .pushNamed('/verify-email', arguments: {'email': _registeredEmail});
  }

  void _goLogin() {
    Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBackground,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth > 700;
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: math.max(0, constraints.maxHeight - 48),
                ),
                child: Center(
                  child: Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxWidth: 680),
                    padding: EdgeInsets.all(isWide ? 56 : 28),
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(
                        isWide
                            ? AppRadii.pagePanelWideValue
                            : AppRadii.pagePanelValue,
                      ),
                      border: Border.all(color: AppColors.cardBorder),
                      boxShadow: const [
                        BoxShadow(
                          color: AppColors.shadowMedium,
                          blurRadius: 70,
                          offset: Offset(0, 24),
                        ),
                      ],
                    ),
                    child: _buildForm(isWide),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildForm(bool isWide) {
    return AutofillGroup(child: _buildFormFields(isWide));
  }

  Widget _buildFormFields(bool isWide) {
    final registered = _registeredEmail.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 54,
          height: 54,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: AppRadii.card,
            color: AppColors.signupGreenSoft,
          ),
          child: const Icon(
            Icons.person_add_alt_1_rounded,
            size: 24,
            color: AppColors.signupGreenDark,
          ),
        ),
        const SizedBox(height: 25),
        Text(
          'CREATE YOUR ACCOUNT',
          style: GoogleFonts.dmSans(
            fontSize: AppTextSizes.small,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.8,
            color: AppColors.signupGreenDark,
          ),
        ),
        const SizedBox(height: 17),
        Text(
          'Let’s get you started.',
          style: AppTheme.authHeading(
            isWide ? AppTextSizes.hero : AppTextSizes.displayLarge,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Add your details to create your ${Branding.productName} account.',
          style: GoogleFonts.dmSans(
            fontSize: AppTextSizes.bodyLarge,
            height: 1.7,
            color: AppColors.loginMuted,
          ),
        ),
        const SizedBox(height: 32),
        _fieldLabel('Your name'),
        const SizedBox(height: 7),
        TextField(
          controller: _nameController,
          autofillHints: const [AutofillHints.name],
          textInputAction: TextInputAction.next,
          onChanged: (_) {
            _clearError();
            setState(() {});
          },
          decoration: const InputDecoration(hintText: 'Aryan Sharma'),
        ),
        const SizedBox(height: 16),
        _fieldLabel('Email address'),
        const SizedBox(height: 7),
        TextField(
          controller: _emailController,
          autofillHints: const [AutofillHints.email],
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          textInputAction: TextInputAction.next,
          onChanged: (_) {
            _clearError();
            setState(() {});
          },
          decoration: const InputDecoration(hintText: 'you@company.com'),
        ),
        const SizedBox(height: 16),
        _fieldLabel('Create a password'),
        const SizedBox(height: 7),
        TextField(
          controller: _passwordController,
          autofillHints: const [AutofillHints.newPassword],
          obscureText: _obscurePassword,
          textInputAction: TextInputAction.done,
          onChanged: (_) {
            _clearError();
            setState(() {});
          },
          onSubmitted: (_) {
            if (_canSubmit) _handleSignup();
          },
          decoration: InputDecoration(
            hintText: 'Choose a secure password',
            suffixIcon: IconButton(
              onPressed: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
              icon: Icon(
                _obscurePassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                color: AppColors.loginMuted,
                size: 20,
              ),
              tooltip: _obscurePassword ? 'Show password' : 'Hide password',
            ),
          ),
        ),
        const SizedBox(height: 16),
        _buildConsent(
          value: _termsAccepted,
          onChanged: (val) => setState(() => _termsAccepted = val ?? false),
          prefix: 'I accept the ',
          linkText: 'Terms of Service',
          route: '/terms',
        ),
        const SizedBox(height: 8),
        _buildConsent(
          value: _privacyAccepted,
          onChanged: (val) => setState(() => _privacyAccepted = val ?? false),
          prefix: 'I have read the ',
          linkText: 'Privacy Policy',
          route: '/privacy',
        ),
        if (_error.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.errorBackground,
              borderRadius: AppRadii.control,
              border: Border.all(color: AppColors.errorBorder),
            ),
            child: Text(
              _error,
              style: GoogleFonts.dmSans(
                fontSize: AppTextSizes.small,
                fontWeight: FontWeight.w600,
                color: AppColors.errorText,
                height: 1.5,
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 54,
          child: ElevatedButton(
            onPressed: _canSubmit ? _handleSignup : null,
            child: _isLoading
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Colors.white,
                    ),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          registered
                              ? 'Account created'
                              : 'Create my free account',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(height: 1.2),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Icon(
                        registered ? Icons.check : Icons.arrow_forward,
                        size: 18,
                      ),
                    ],
                  ),
          ),
        ),
        if (registered) ...[
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: AppColors.signupSuccessBackground,
              borderRadius: AppRadii.card,
              border: Border.all(color: AppColors.signupSuccessBorder),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.signupGreen,
                    borderRadius: AppRadii.control,
                  ),
                  child: const Text(
                    '✓',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'One last step',
                        style: textStyle(
                          AppTextSizes.label,
                          weight: FontWeight.w600,
                          color: AppColors.signupSuccessText,
                        ),
                      ),
                      const SizedBox(height: 4),
                      RichText(
                        text: TextSpan(
                          style: GoogleFonts.dmSans(
                            fontSize: AppTextSizes.small,
                            height: 1.5,
                            color: AppColors.signupSuccessText,
                          ),
                          children: [
                            const TextSpan(
                              text: 'We sent a verification link to ',
                            ),
                            TextSpan(
                              text: _registeredEmail,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const TextSpan(text: '.'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _openVerification,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: Text(
                          'Open verification screen →',
                          style: textStyle(
                            AppTextSizes.small,
                            weight: FontWeight.w700,
                            color: AppColors.signupSuccessAction,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        Center(
          child: RichText(
            text: TextSpan(
              style: textStyle(AppTextSizes.small, color: AppColors.loginMuted),
              children: [
                const TextSpan(text: 'Already have an account? '),
                TextSpan(
                  text: 'Log in',
                  style: const TextStyle(
                    color: AppColors.loginPrimaryDark,
                    fontWeight: FontWeight.w700,
                  ),
                  recognizer: TapGestureRecognizer()..onTap = _goLogin,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _fieldLabel(String text) {
    return Text(
      text.toUpperCase(),
      style: GoogleFonts.dmSans(
        fontSize: AppTextSizes.small,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
        color: AppColors.fieldLabel,
      ),
    );
  }

  Widget _buildConsent({
    required bool value,
    required ValueChanged<bool?> onChanged,
    required String prefix,
    required String linkText,
    required String route,
  }) {
    return Row(
      children: [
        Checkbox(
          value: value,
          onChanged: onChanged,
          activeColor: AppColors.signupGreenDark,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                prefix,
                style: textStyle(
                  AppTextSizes.label,
                  color: AppColors.loginMuted,
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pushNamed(route),
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  linkText,
                  style: GoogleFonts.dmSans(
                    fontSize: AppTextSizes.label,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

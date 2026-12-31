import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/auth_api.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Port of finora-web/src/pages/ForgotPassword.tsx (+ PasswordRecovery.css).
///
/// Behavior parity:
/// - POST password/forgot with the trimmed email; on success show the
///   "Check your inbox" card (link expires in 1 hour).
/// - Error card on failure; submit disabled unless email is non-empty.
/// - `initialEmail` mirrors the `state: { email }` passed from login.
class ForgotPasswordPage extends StatefulWidget {
  final String initialEmail;

  const ForgotPasswordPage({super.key, this.initialEmail = ''});

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  late final TextEditingController _emailController;
  bool _sending = false;
  bool _sent = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.initialEmail);
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      _emailController.text.trim().isNotEmpty && !_sending && !_sent;

  void _clearError() {
    if (_error.isNotEmpty) setState(() => _error = '');
  }

  Future<void> _submit() async {
    final email = _emailController.text.trim();
    if (email.isEmpty || _sending) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _sending = true;
      _error = '';
    });
    try {
      await requestPasswordReset(email);
      if (!mounted) return;
      setState(() => _sent = true);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(
        () => _error = err.message.isNotEmpty
            ? err.message
            : 'Could not send the reset email',
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Could not send the reset email');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _backToLogin() {
    Navigator.of(context).pushNamedAndRemoveUntil('/login', (_) => false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBackground,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth > 700;
                const panelWidth = 680.0;
                final width = panelWidth > constraints.maxWidth - 24
                    ? constraints.maxWidth - 24
                    : panelWidth;
                return Container(
                  width: width,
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
                  child: _buildContent(isWide),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(bool isWide) {
    final sentEmail = _emailController.text.trim();
    return Padding(
      padding: EdgeInsets.all(isWide ? 56 : 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 54,
            height: 54,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: AppRadii.card,
              color: _sent
                  ? AppColors.signupGreenSoft
                  : AppColors.overviewBadgeBackground,
            ),
            child: Text(
              _sent ? '✓' : '↗',
              style: TextStyle(
                fontSize: AppTextSizes.headline,
                fontWeight: FontWeight.w700,
                color: _sent
                    ? AppColors.signupGreenDark
                    : AppColors.loginPrimary,
              ),
            ),
          ),
          const SizedBox(height: 25),
          Text(
            'SECURE ACCOUNT RECOVERY',
            style: GoogleFonts.dmSans(
              fontSize: AppTextSizes.small,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.8,
              color: AppColors.loginPrimaryDark,
            ),
          ),
          const SizedBox(height: 17),
          Text(
            'Let’s get you back in.',
            style: AppTheme.authHeading(
              isWide ? AppTextSizes.hero : AppTextSizes.displayLarge,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Enter your account email and we’ll send a secure, one-time link to choose a new password.',
            style: GoogleFonts.dmSans(
              fontSize: AppTextSizes.bodyLarge,
              height: 1.7,
              color: AppColors.loginMuted,
            ),
          ),
          const SizedBox(height: 32),
          if (_sent)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.recoverySuccessBackground,
                borderRadius: AppRadii.card,
                border: Border.all(color: AppColors.recoverySuccessBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Check your inbox',
                    style: textStyle(
                      AppTextSizes.bodyLarge,
                      weight: FontWeight.w600,
                      color: AppColors.recoverySuccessTitle,
                    ),
                  ),
                  const SizedBox(height: 6),
                  RichText(
                    text: TextSpan(
                      style: GoogleFonts.dmSans(
                        fontSize: AppTextSizes.small,
                        height: 1.6,
                        color: AppColors.recoverySuccessBody,
                      ),
                      children: [
                        const TextSpan(text: 'If an account exists for '),
                        TextSpan(
                          text: sentEmail,
                          style: const TextStyle(
                            color: AppColors.signupSuccessText,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const TextSpan(
                          text: ', a reset link is on its way. It expires in 1 hour.',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 53,
                    child: ElevatedButton(
                      onPressed: _backToLogin,
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              'Return to login',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(height: 1.2),
                            ),
                          ),
                          SizedBox(width: 12),
                          Icon(Icons.arrow_forward, size: 18),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            Text(
              'EMAIL ADDRESS',
              style: GoogleFonts.dmSans(
                fontSize: AppTextSizes.small,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: AppColors.fieldLabel,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _emailController,
              autofillHints: const [AutofillHints.email],
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              textInputAction: TextInputAction.done,
              onChanged: (_) {
                _clearError();
                setState(() {});
              },
              onSubmitted: (_) {
                if (_canSubmit) _submit();
              },
              decoration: const InputDecoration(hintText: 'you@company.com'),
            ),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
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
              height: 53,
              child: ElevatedButton(
                onPressed: _canSubmit ? _submit : null,
                child: _sending
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : const Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              'Email me a reset link',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(height: 1.2),
                            ),
                          ),
                          SizedBox(width: 12),
                          Icon(Icons.arrow_forward, size: 18),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 14),
            Center(
              child: RichText(
                text: TextSpan(
                  style: textStyle(
                    AppTextSizes.small,
                    color: AppColors.loginMuted,
                  ),
                  children: [
                    TextSpan(
                      text: '← Back to login',
                      style: const TextStyle(
                        color: AppColors.loginPrimaryDark,
                        fontWeight: FontWeight.w700,
                      ),
                      recognizer: TapGestureRecognizer()..onTap = _backToLogin,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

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
      setState(() => _error = err.message.isNotEmpty
          ? err.message
          : 'Could not send the reset email');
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
                final isWide = constraints.maxWidth > 900;
                final panelWidth = isWide ? 1120.0 : 680.0;
                final width = panelWidth > constraints.maxWidth - 48
                    ? constraints.maxWidth - 24
                    : panelWidth;
                return Container(
                  width: width,
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(isWide ? 32 : 24),
                    border: Border.all(color: AppColors.cardBorder),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x1A292053),
                        blurRadius: 70,
                        offset: Offset(0, 24),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: isWide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 93,
                              child: _buildContent(isWide),
                            ),
                            Expanded(
                              flex: 107,
                              child: _buildShowcase(),
                            ),
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildContent(isWide),
                            _buildShowcase(),
                          ],
                        ),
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
              borderRadius: BorderRadius.circular(17),
              color: _sent
                  ? AppColors.signupGreenSoft
                  : AppColors.overviewBadgeBackground,
            ),
            child: Text(
              _sent ? '✓' : '↗',
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w800,
                color: _sent
                    ? AppColors.signupGreenDark
                    : AppColors.loginPurple,
              ),
            ),
          ),
          const SizedBox(height: 25),
          Text(
            'SECURE ACCOUNT RECOVERY',
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.8,
              color: AppColors.loginPurpleDark,
            ),
          ),
          const SizedBox(height: 17),
          Text(
            'Let’s get you back in.',
            style: AppTheme.serifHeading(isWide ? 52 : 43),
          ),
          const SizedBox(height: 16),
          Text(
            'Enter your account email and we’ll send a secure, one-time link to choose a new password.',
            style: GoogleFonts.inter(
              fontSize: 15,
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
                borderRadius: BorderRadius.circular(16),
                border:
                    Border.all(color: AppColors.recoverySuccessBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Check your inbox',
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.recoverySuccessTitle,
                    ),
                  ),
                  const SizedBox(height: 6),
                  RichText(
                    text: TextSpan(
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        height: 1.6,
                        color: AppColors.recoverySuccessBody,
                      ),
                      children: [
                        const TextSpan(
                            text:
                                'If an account exists for '),
                        TextSpan(
                          text: sentEmail,
                          style: const TextStyle(
                            color: Color(0xFF34483F),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const TextSpan(
                            text:
                                ', a reset link is on its way. It expires in 1 hour.'),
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
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: AppColors.fieldLabel,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _emailController,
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
              decoration: const InputDecoration(
                hintText: 'you@company.com',
              ),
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
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: AppColors.errorBorder),
                ),
                child: Text(
                  _error,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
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
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF858091),
                  ),
                  children: [
                    TextSpan(
                      text: '← Back to login',
                      style: const TextStyle(
                        color: AppColors.loginPurpleDark,
                        fontWeight: FontWeight.w800,
                      ),
                      recognizer: TapGestureRecognizer()
                        ..onTap = _backToLogin,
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

  Widget _buildShowcase() {
    return Container(
      padding: const EdgeInsets.all(48),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.showcaseStart, AppColors.showcaseEnd],
          stops: [0.0, 0.68],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -180,
            bottom: -170,
            child: Container(
              width: 430,
              height: 430,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: const Color(0x33AEA2FF),
                ),
              ),
            ),
          ),
          Positioned(
            right: -120,
            bottom: -110,
            child: Container(
              width: 310,
              height: 310,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: const Color(0x33AEA2FF),
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'PRIVATE BY DESIGN',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.8,
                  color: AppColors.showcaseKicker,
                ),
              ),
              const SizedBox(height: 17),
              Text(
                'A short path back to your financial picture.',
                style: AppTheme.serifShowcaseHeading(42),
              ),
              const SizedBox(height: 13),
              Text(
                'The link is private, expires after one hour, and stops working as soon as your password is changed.',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  height: 1.65,
                  color: AppColors.showcaseBody,
                ),
              ),
              const SizedBox(height: 48),
              Transform.rotate(
                angle: -2 * 3.14159 / 180,
                child: Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x47050310),
                        blurRadius: 55,
                        offset: Offset(0, 25),
                      ),
                    ],
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.signupGreenSoft,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: const Text(
                          '✓',
                          style: TextStyle(
                            color: AppColors.signupGreenDark,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment:
                              CrossAxisAlignment.start,
                          children: [
                            Text(
                              'PROTECTED RECOVERY',
                              style: GoogleFonts.inter(
                                fontSize: 9,
                                letterSpacing: 1.0,
                                color: const Color(0xFF8A8597),
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'No password is sent by email',
                              style: TextStyle(
                                fontFamily: 'Georgia',
                                fontFamilyFallback: [
                                  'Times New Roman',
                                  'serif',
                                ],
                                fontSize: 19,
                                color: AppColors.loginInk,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'You choose the new password securely inside Finora.',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                height: 1.5,
                                color: const Color(0xFF777284),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

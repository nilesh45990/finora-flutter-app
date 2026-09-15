import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/auth_api.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';

/// Port of finora-web/src/pages/Signup.tsx (+ Signup.css).
///
/// Behavior parity:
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
      );
      if (!mounted) return;
      setState(() => _registeredEmail = email);
    } on ApiException catch (err) {
      if (!mounted) return;
      setState(() => _error =
          err.message.isNotEmpty ? err.message : 'Signup failed');
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Signup failed');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _openVerification() {
    Navigator.of(context).pushNamed(
      '/verify-email',
      arguments: {'email': _registeredEmail},
    );
  }

  void _goLogin() {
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
                final panelWidth = isWide ? 1180.0 : 680.0;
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
                              flex: 90,
                              child: _buildFormColumn(isWide),
                            ),
                            Expanded(
                              flex: 110,
                              child: _buildShowcase(),
                            ),
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildFormColumn(isWide),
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

  Widget _buildFormColumn(bool isWide) {
    final registered = _registeredEmail.isNotEmpty;
    return Padding(
      padding: EdgeInsets.all(isWide ? 56 : 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'START WITH CLARITY',
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.8,
              color: AppColors.loginPurpleDark,
            ),
          ),
          const SizedBox(height: 17),
          Text(
            'Make your money feel manageable.',
            style: AppTheme.serifHeading(isWide ? 52 : 43),
          ),
          const SizedBox(height: 16),
          Text(
            'Create your free account and bring spending, budgets, bills, and goals into one thoughtful place.',
            style: GoogleFonts.inter(
              fontSize: 15,
              height: 1.65,
              color: AppColors.loginMuted,
            ),
          ),
          const SizedBox(height: 32),
          _fieldLabel('Your name'),
          const SizedBox(height: 7),
          TextField(
            controller: _nameController,
            textInputAction: TextInputAction.next,
            onChanged: (_) {
              _clearError();
              setState(() {});
            },
            decoration: const InputDecoration(
              hintText: 'Aryan Sharma',
            ),
          ),
          const SizedBox(height: 16),
          _fieldLabel('Email address'),
          const SizedBox(height: 7),
          TextField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            textInputAction: TextInputAction.next,
            onChanged: (_) {
              _clearError();
              setState(() {});
            },
            decoration: const InputDecoration(
              hintText: 'you@company.com',
            ),
          ),
          const SizedBox(height: 16),
          _fieldLabel('Create a password'),
          const SizedBox(height: 7),
          TextField(
            controller: _passwordController,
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
                onPressed: () => setState(
                  () => _obscurePassword = !_obscurePassword,
                ),
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  color: const Color(0xFF8C8798),
                  size: 20,
                ),
                tooltip:
                    _obscurePassword ? 'Show password' : 'Hide password',
              ),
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
                          registered
                              ? Icons.check
                              : Icons.arrow_forward,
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
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                    color: AppColors.signupSuccessBorder),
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
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      '✓',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment:
                          CrossAxisAlignment.start,
                      children: [
                        Text(
                          'One last step',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppColors.signupSuccessText,
                          ),
                        ),
                        const SizedBox(height: 4),
                        RichText(
                          text: TextSpan(
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              height: 1.5,
                              color: AppColors.signupSuccessText,
                            ),
                            children: [
                              const TextSpan(
                                  text:
                                      'We sent a verification link to '),
                              TextSpan(
                                text: _registeredEmail,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700),
                              ),
                              const TextSpan(text: '.'),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        GestureDetector(
                          onTap: _openVerification,
                          child: Text(
                            'Open verification screen →',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color:
                                  AppColors.signupSuccessAction,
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
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: const Color(0xFF858091),
                ),
                children: [
                  const TextSpan(text: 'Already have an account? '),
                  TextSpan(
                    text: 'Log in',
                    style: const TextStyle(
                      color: AppColors.loginPurpleDark,
                      fontWeight: FontWeight.w800,
                    ),
                    recognizer: TapGestureRecognizer()
                      ..onTap = _goLogin,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _fieldLabel(String text) {
    return Text(
      text.toUpperCase(),
      style: GoogleFonts.inter(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.8,
        color: AppColors.fieldLabel,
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
          colors: [
            AppColors.signupShowcaseStart,
            AppColors.signupShowcaseEnd
          ],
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
                  color: const Color(0x3389DABB),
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
                  color: const Color(0x3389DABB),
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'BUILT AROUND YOUR GOALS',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.8,
                  color: AppColors.signupShowcaseKicker,
                ),
              ),
              const SizedBox(height: 17),
              Text(
                'Give every rupee a purpose.',
                style: AppTheme.serifShowcaseHeading(42),
              ),
              const SizedBox(height: 13),
              Text(
                'Start with today’s habits, then watch them add up to something meaningful.',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  height: 1.65,
                  color: const Color(0xA6FFFFFF),
                ),
              ),
              const SizedBox(height: 48),
              Transform.rotate(
                angle: 2 * math.pi / 180,
                child: Container(
                  padding: const EdgeInsets.all(27),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x4704120E),
                        blurRadius: 55,
                        offset: Offset(0, 28),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: AppColors.signupGreenSoft,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Text(
                              '⌂',
                              style: TextStyle(
                                color: AppColors.signupGreen,
                                fontSize: 19,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment:
                                  CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Your goal',
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    color: AppColors.statCaption,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                const Text(
                                  'Dream home',
                                  style: TextStyle(
                                    fontFamily: 'Georgia',
                                    fontFamilyFallback: [
                                      'Times New Roman',
                                      'serif',
                                    ],
                                    fontSize: 21,
                                    color: AppColors.loginInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            '64%',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: AppColors.signupGreen,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 25),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: Container(
                          height: 10,
                          color: const Color(0xFFE7ECEA),
                          child: const FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: 0.64,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    AppColors.signupGreen,
                                    Color(0xFF63BD9B),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 11),
                      Row(
                        mainAxisAlignment:
                            MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '₹9,60,000 saved',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              color: const Color(0xFF817C8D),
                            ),
                          ),
                          Text(
                            '₹15,00,000 target',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              color: const Color(0xFF817C8D),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Transform.rotate(
                angle: -2 * math.pi / 180,
                child: Container(
                  margin: const EdgeInsets.only(top: 14, right: 24),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 16,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x4003110C),
                        blurRadius: 40,
                        offset: Offset(0, 18),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 35,
                        height: 35,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.overviewBadgeBackground,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Text(
                          '✦',
                          style: TextStyle(
                            color: AppColors.loginPurple,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment:
                              CrossAxisAlignment.start,
                          children: [
                            Text(
                              'A SIMPLE NEXT STEP',
                              style: GoogleFonts.inter(
                                fontSize: 9,
                                letterSpacing: 0.9,
                                color: const Color(0xFF8C8798),
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Save ₹3,200 more this month to stay ahead of schedule.',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                height: 1.4,
                                fontWeight: FontWeight.w700,
                                color: AppColors.loginInk,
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

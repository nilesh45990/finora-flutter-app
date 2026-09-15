import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../constants/api.dart';
import '../constants/branding.dart';
import '../services/auth_api.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'forgot_password_page.dart';

/// Port of finora-web/src/pages/Login.tsx (+ Login.css).
///
/// Behavior parity:
/// - POST login with SHA-256 derived password (see [login]).
/// - EMAIL_NOT_VERIFIED -> store pending email, go to [VerifyEmailPage].
/// - INVALID_CREDENTIALS + suggest_password_reset -> show recovery hint.
/// - LOGIN_TEMPORARILY_BLOCKED -> show lockout card with scope + retry time.
/// - Submit disabled unless email + password are non-empty and not loading.
enum _LockoutScope { account, ip }

class _LoginLockout {
  final _LockoutScope scope;
  final int retryAfterSeconds;

  const _LoginLockout({required this.scope, required this.retryAfterSeconds});
}

String _formatLockoutTime(int seconds) {
  final hours = math.max(1, (seconds / 3600).ceil());
  return '$hours hour${hours == 1 ? '' : 's'}';
}

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _isLoading = false;
  String _error = '';
  bool _suggestPasswordReset = false;
  _LoginLockout? _lockout;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      _emailController.text.isNotEmpty &&
      _passwordController.text.isNotEmpty &&
      !_isLoading;

  String get _trimmedEmail => _emailController.text.trim();

  void _clearError() {
    if (_error.isNotEmpty) setState(() => _error = '');
  }

  Future<void> _handleLogin() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _error = '';
      _suggestPasswordReset = false;
      _lockout = null;
      _isLoading = true;
    });

    try {
      await login(email: _trimmedEmail, password: _passwordController.text);
      if (!mounted) return;
      Navigator.of(context).pushReplacementNamed('/dashboard');
    } on ApiException catch (err) {
      if (!mounted) return;
      if (err.code == 'EMAIL_NOT_VERIFIED') {
        final detailEmail = err.details?['email']?.toString();
        final pendingEmail = (detailEmail != null && detailEmail.isNotEmpty)
            ? detailEmail
            : _trimmedEmail;
        await setPendingVerificationEmail(pendingEmail);
        if (!mounted) return;
        Navigator.of(context).pushNamed(
          '/verify-email',
          arguments: {'email': pendingEmail},
        );
        setState(() => _isLoading = false);
        return;
      }
      if (err.code == 'INVALID_CREDENTIALS') {
        setState(() {
          _suggestPasswordReset =
              err.details?['suggest_password_reset'] == true;
        });
      }
      if (err.code == 'LOGIN_TEMPORARILY_BLOCKED') {
        final rawRetry = err.details?['retry_after_seconds'];
        final retryAfterSeconds = rawRetry is num
            ? rawRetry.toInt()
            : int.tryParse(rawRetry?.toString() ?? '') ?? 24 * 60 * 60;
        setState(() {
          _lockout = _LoginLockout(
            scope: err.details?['block_scope'] == 'ip'
                ? _LockoutScope.ip
                : _LockoutScope.account,
            retryAfterSeconds: retryAfterSeconds,
          );
        });
      }
      setState(() {
        _error = err.message.isNotEmpty ? err.message : 'Login failed';
        _isLoading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = 'Login failed';
        _isLoading = false;
      });
    }
  }

  void _goForgotPassword() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ForgotPasswordPage(initialEmail: _trimmedEmail),
      ),
    );
  }

  void _goSignup() {
    Navigator.of(context).pushNamed('/signup');
  }

  Future<void> _contactSupport() async {
    final email = ApiConfig.supportEmail.trim();
    if (email.isEmpty) return;
    final uri =
        'mailto:$email?subject=${Uri.encodeComponent('Finora login lockout')}';
    try {
      final launched = await launchUrlString(uri);
      if (!launched && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No mail app found for $email')),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open mail app for $email')),
      );
    }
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
                  // NOTE: no IntrinsicHeight here on purpose. Inside a
                  // SingleChildScrollView it measures with fractional
                  // rounding and then forces that tight height onto the
                  // form Column, producing a 1px bottom overflow.
                  child: isWide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 86,
                              child: _buildFormColumn(isWide),
                            ),
                            Expanded(
                              flex: 114,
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
    return Padding(
      padding: EdgeInsets.all(isWide ? 56 : 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'WELCOME BACK',
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.8,
              color: AppColors.loginPurpleDark,
            ),
          ),
          const SizedBox(height: 17),
          Text(
            'Your money is waiting.',
            style: AppTheme.serifHeading(isWide ? 52 : 43),
          ),
          const SizedBox(height: 16),
          Text(
            'Log in to see what changed, what’s on track, and what deserves your attention.',
            style: GoogleFonts.inter(
              fontSize: 15,
              height: 1.65,
              color: AppColors.loginMuted,
            ),
          ),
          const SizedBox(height: 34),
          _fieldLabel('Email address'),
          const SizedBox(height: 8),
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
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _fieldLabel('Password'),
              TextButton(
                onPressed: _goForgotPassword,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  'Forgot password?',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppColors.loginPurpleDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            textInputAction: TextInputAction.done,
            onChanged: (_) {
              _clearError();
              setState(() {});
            },
            onSubmitted: (_) {
              if (_canSubmit) _handleLogin();
            },
            decoration: InputDecoration(
              hintText: 'Enter your password',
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
          if (_lockout != null) ...[
            const SizedBox(height: 14),
            _buildLockoutCard(_lockout!),
          ],
          if (_suggestPasswordReset && _lockout == null) ...[
            const SizedBox(height: 14),
            _buildRecoveryHint(),
          ],
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 54,
            child: ElevatedButton(
              onPressed: _canSubmit ? _handleLogin : null,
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
                            'Log in to ${Branding.productName}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(height: 1.2),
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Icon(Icons.arrow_forward, size: 18),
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
                  TextSpan(text: 'New to ${Branding.productName}? '),
                  TextSpan(
                    text: 'Create your free account',
                    style: const TextStyle(
                      color: AppColors.loginPurpleDark,
                      fontWeight: FontWeight.w800,
                    ),
                    recognizer: TapGestureRecognizer()..onTap = _goSignup,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLockoutCard(_LoginLockout lockout) {
    final isAccount = lockout.scope == _LockoutScope.account;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: AppColors.lockoutBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.lockoutBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isAccount
                ? 'Your account is temporarily blocked'
                : 'This network is temporarily blocked',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppColors.lockoutTitle,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Try again in approximately ${_formatLockoutTime(lockout.retryAfterSeconds)}. '
            'Contact the support team if you did not make these unsuccessful login attempts.',
            style: GoogleFonts.inter(
              fontSize: 11,
              height: 1.55,
              color: AppColors.lockoutBody,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 8,
            children: [
              GestureDetector(
                onTap: _goForgotPassword,
                child: Text(
                  'Reset your password →',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppColors.lockoutLink,
                  ),
                ),
              ),
              if (ApiConfig.supportEmail.trim().isNotEmpty)
                GestureDetector(
                  onTap: _contactSupport,
                  child: Text(
                    'Contact support',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppColors.lockoutLink,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRecoveryHint() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.loginPurpleSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.loginPurpleBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Forgot your password?',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.recoveryTitle,
                  ),
                ),
                Text(
                  'We can email you a secure reset link.',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    color: AppColors.recoveryBody,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _goForgotPassword,
            child: Text(
              'Reset password →',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: AppColors.loginPurpleDark,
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
          colors: [AppColors.showcaseStart, AppColors.showcaseEnd],
          stops: [0.0, 0.68],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -170,
            bottom: -150,
            child: Container(
              width: 410,
              height: 410,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: const Color(0x33AEA2FF),
                ),
              ),
            ),
          ),
          Positioned(
            right: -115,
            bottom: -95,
            child: Container(
              width: 300,
              height: 300,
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
                'ONE CLEAR VIEW',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.8,
                  color: AppColors.showcaseKicker,
                ),
              ),
              const SizedBox(height: 17),
              Text(
                'Come back to clarity, not clutter.',
                style: AppTheme.serifShowcaseHeading(42),
              ),
              const SizedBox(height: 13),
              Text(
                'Your everyday finances, organized into the signals that matter.',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  height: 1.65,
                  color: AppColors.showcaseBody,
                ),
              ),
              const SizedBox(height: 48),
              Transform.rotate(
                angle: -2 * math.pi / 180,
                child: Container(
                  padding: const EdgeInsets.all(26),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.72),
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x47050310),
                        blurRadius: 55,
                        offset: Offset(0, 28),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'September overview',
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    color: AppColors.statCaption,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                const Text(
                                  '₹17,620 left to spend',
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
                          Container(
                            width: 44,
                            height: 44,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              color: AppColors.overviewBadgeBackground,
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              '68%',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: AppColors.loginPurpleDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 24),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: Container(
                          height: 9,
                          color: AppColors.trackBackground,
                          child: const FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: 0.68,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    AppColors.loginPurple,
                                    Color(0xFFA094F5),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.statBackground,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Income',
                                    style: GoogleFonts.inter(
                                      fontSize: 10,
                                      color: AppColors.statCaption,
                                    ),
                                  ),
                                  Text(
                                    '₹58,500',
                                    style: GoogleFonts.inter(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.loginInk,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.statBackground,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Spent',
                                    style: GoogleFonts.inter(
                                      fontSize: 10,
                                      color: AppColors.statCaption,
                                    ),
                                  ),
                                  Text(
                                    '₹42,380',
                                    style: GoogleFonts.inter(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.loginInk,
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
                ),
              ),
              Transform.rotate(
                angle: 2 * math.pi / 180,
                child: Container(
                  margin: const EdgeInsets.only(top: 14, left: 24),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 17,
                    vertical: 15,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x4004020F),
                        blurRadius: 40,
                        offset: Offset(0, 18),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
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
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${Branding.productName} insight'.toUpperCase(),
                              style: GoogleFonts.inter(
                                fontSize: 9,
                                letterSpacing: 1.0,
                                color: const Color(0xFF8D8899),
                              ),
                            ),
                            Text(
                              'You’re spending 12% less this week.',
                              style: GoogleFonts.inter(
                                fontSize: 11,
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

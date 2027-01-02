import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../constants/api.dart';
import '../constants/branding.dart';
import '../offline/guest_claim.dart';
import '../services/app_lock_service.dart';
import '../services/auth_api.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../widgets/app_lock_gate.dart';
import 'forgot_password_page.dart';

/// Focused login form.
///
/// Behavior:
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
  bool _hasOfflineSession = false;
  bool _offlineSessionLoaded = false;
  bool _passwordSelected = false;
  bool _biometricsEnabled = false;
  String _error = '';
  bool _suggestPasswordReset = false;
  bool _leftLogin = false;
  _LoginLockout? _lockout;

  @override
  void initState() {
    super.initState();
    _error = takeSessionNotice() ?? '';
    _loadOfflineSession();
  }

  Future<void> _loadOfflineSession() async {
    try {
      final available = await hasOfflineLoginSession();
      final settings = await AppLockService.load();
      final user = available ? await getStoredUser() : null;
      if (!mounted) return;
      setState(() {
        _hasOfflineSession = available;
        _biometricsEnabled = settings.biometricsEnabled;
        if (_emailController.text.isEmpty && available) {
          _emailController.text = user?['email']?.toString() ?? '';
        }
      });
    } catch (_) {
      // Password login must stay available if device storage cannot be read.
    } finally {
      if (mounted) setState(() => _offlineSessionLoaded = true);
    }
  }

  Future<void> _loginOffline() async {
    final unlocked = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (routeContext) => AppLockGate(
          requireUnlock: true,
          child: const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
          onSignedOut: () => Navigator.of(routeContext).pop(false),
          onUnlocked: () async {
            try {
              await resumeOfflineLogin();
              if (routeContext.mounted) Navigator.of(routeContext).pop(true);
            } catch (_) {
              if (routeContext.mounted) Navigator.of(routeContext).pop(false);
            }
          },
        ),
      ),
    );
    if (!mounted) return;
    if (unlocked == true) {
      Navigator.of(context).pushReplacementNamed('/dashboard');
    } else {
      await _loadOfflineSession();
      if (mounted && _hasOfflineSession) {
        setState(
          () => _error = 'Could not open your offline session. Try again.',
        );
      }
    }
  }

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
      TextInput.finishAutofillContext();
      if (!mounted || _leftLogin) {
        await bootstrapLocalSession();
        return;
      }
      await claimGuestDataAfterSignIn(context);
      if (!mounted || _leftLogin) return;
      Navigator.of(context).pushReplacementNamed('/dashboard');
    } on ApiException catch (err) {
      if (!mounted || _leftLogin) return;
      if (err.code == 'EMAIL_NOT_VERIFIED') {
        final detailEmail = err.details?['email']?.toString();
        final pendingEmail = (detailEmail != null && detailEmail.isNotEmpty)
            ? detailEmail
            : _trimmedEmail;
        await setPendingVerificationEmail(pendingEmail);
        if (!mounted || _leftLogin) return;
        Navigator.of(context)
            .pushNamed('/verify-email', arguments: {'email': pendingEmail});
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
        _error = err.status == 0
            ? 'No internet connection. Go back to the dashboard to keep using the app offline.'
            : err.message.isNotEmpty
            ? err.message
            : 'Login failed';
        _isLoading = false;
      });
    } catch (err) {
      if (!mounted || _leftLogin) return;
      setState(() {
        _error = 'Login failed';
        _isLoading = false;
      });
    }
  }

  Future<void> _returnToDashboard() async {
    _leftLogin = true;
    await bootstrapLocalSession();
    if (!mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/dashboard', (_) => false);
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
        'mailto:$email?subject=${Uri.encodeComponent('${Branding.productName} login lockout')}';
    try {
      final launched = await launchUrlString(uri);
      if (!launched && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('No mail app found for $email')));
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
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_returnToDashboard());
      },
      child: Scaffold(
        backgroundColor: AppColors.pageBackground,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth > 700;
              return SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 24,
                ),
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
      ),
    );
  }

  Widget _buildForm(bool isWide) {
    if (_offlineSessionLoaded && _hasOfflineSession && !_passwordSelected) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildDashboardBackButton(),
          Text(
            'Welcome back.',
            style: AppTheme.authHeading(AppTextSizes.displayLarge),
          ),
          const SizedBox(height: 12),
          const Text('Choose how to sign in.'),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _loginOffline,
            icon: const Icon(Icons.fingerprint_rounded),
            label: Text(
              _biometricsEnabled ? 'Use PIN or biometrics' : 'Use PIN',
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => setState(() => _passwordSelected = true),
            icon: const Icon(Icons.password_rounded),
            label: const Text('Use email and password'),
          ),
          if (_error.isNotEmpty) ...[const SizedBox(height: 12), Text(_error)],
        ],
      );
    }
    if (_hasOfflineSession) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
            onPressed: _isLoading
                ? null
                : () => setState(() => _passwordSelected = false),
            child: const Text('Choose another sign in method'),
          ),
          AutofillGroup(child: _buildFormFields(isWide)),
        ],
      );
    }
    return AutofillGroup(child: _buildFormFields(isWide));
  }

  Widget _buildDashboardBackButton() {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: _returnToDashboard,
        icon: const Icon(Icons.arrow_back_rounded, size: 18),
        label: const Text('Back to dashboard'),
      ),
    );
  }

  Widget _buildFormFields(bool isWide) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildDashboardBackButton(),
        Container(
          width: 54,
          height: 54,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: AppRadii.card,
            color: AppColors.overviewBadgeBackground,
          ),
          child: const Icon(
            Icons.login_rounded,
            size: 24,
            color: AppColors.loginPrimary,
          ),
        ),
        const SizedBox(height: 25),
        Text(
          'SECURE ACCOUNT ACCESS',
          style: GoogleFonts.dmSans(
            fontSize: AppTextSizes.small,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.8,
            color: AppColors.loginPrimaryDark,
          ),
        ),
        const SizedBox(height: 17),
        Text(
          'Welcome back.',
          style: AppTheme.authHeading(
            isWide ? AppTextSizes.hero : AppTextSizes.displayLarge,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Enter your email and password to continue to your account.',
          style: GoogleFonts.dmSans(
            fontSize: AppTextSizes.bodyLarge,
            height: 1.7,
            color: AppColors.loginMuted,
          ),
        ),
        const SizedBox(height: 32),
        _fieldLabel('Email address'),
        const SizedBox(height: 8),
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
                style: textStyle(
                  AppTextSizes.small,
                  weight: FontWeight.w700,
                  color: AppColors.loginPrimaryDark,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _passwordController,
          autofillHints: const [AutofillHints.password],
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
              style: textStyle(AppTextSizes.small, color: AppColors.loginMuted),
              children: [
                TextSpan(text: 'New to ${Branding.productName}? '),
                TextSpan(
                  text: 'Create your free account',
                  style: const TextStyle(
                    color: AppColors.loginPrimaryDark,
                    fontWeight: FontWeight.w700,
                  ),
                  recognizer: TapGestureRecognizer()..onTap = _goSignup,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: _returnToDashboard,
            child: const Text('Back to dashboard'),
          ),
        ),
      ],
    );
  }

  Widget _buildLockoutCard(_LoginLockout lockout) {
    final isAccount = lockout.scope == _LockoutScope.account;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: AppColors.lockoutBackground,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.lockoutBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isAccount
                ? 'Your account is temporarily blocked'
                : 'This network is temporarily blocked',
            style: textStyle(
              AppTextSizes.small,
              weight: FontWeight.w700,
              color: AppColors.lockoutTitle,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Try again in approximately ${_formatLockoutTime(lockout.retryAfterSeconds)}. '
            'Contact the support team if you did not make these unsuccessful login attempts.',
            style: GoogleFonts.dmSans(
              fontSize: AppTextSizes.small,
              height: 1.55,
              color: AppColors.lockoutBody,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 8,
            children: [
              TextButton(
                onPressed: _goForgotPassword,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(
                  'Reset your password →',
                  style: textStyle(
                    AppTextSizes.small,
                    weight: FontWeight.w700,
                    color: AppColors.lockoutLink,
                  ),
                ),
              ),
              if (ApiConfig.supportEmail.trim().isNotEmpty)
                TextButton(
                  onPressed: _contactSupport,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: Text(
                    'Contact support',
                    style: textStyle(
                      AppTextSizes.small,
                      weight: FontWeight.w700,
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
        color: AppColors.loginPrimarySoft,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.loginPrimaryBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Forgot your password?',
                  style: textStyle(
                    AppTextSizes.small,
                    weight: FontWeight.w600,
                    color: AppColors.recoveryTitle,
                  ),
                ),
                Text(
                  'We can email you a secure reset link.',
                  style: textStyle(
                    AppTextSizes.small,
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
              style: textStyle(
                AppTextSizes.small,
                weight: FontWeight.w700,
                color: AppColors.loginPrimaryDark,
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
      style: GoogleFonts.dmSans(
        fontSize: AppTextSizes.small,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.8,
        color: AppColors.fieldLabel,
      ),
    );
  }
}

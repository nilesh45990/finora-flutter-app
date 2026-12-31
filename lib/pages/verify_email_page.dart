import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher_string.dart';

import '../constants/branding.dart';
import '../services/auth_api.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import '../utils/navigation.dart';

enum VerificationStatus { waiting, verifying, verified, failed }

enum VerificationIssue { expired, invalidOrUsed, other }

class VerifyEmailPage extends StatefulWidget {
  final String email;
  final String token;

  const VerifyEmailPage({super.key, required this.email, this.token = ''});

  @override
  State<VerifyEmailPage> createState() => _VerifyEmailPageState();
}

class _VerifyEmailPageState extends State<VerifyEmailPage> {
  late String _email;
  late VerificationStatus _status;
  late String _message;
  VerificationIssue? _issue;
  bool _isResending = false;
  int _cooldown = 0;
  Timer? _cooldownTimer;
  String? _attemptedToken;

  @override
  void initState() {
    super.initState();
    _email = widget.email;
    _status = widget.token.isNotEmpty
        ? VerificationStatus.verifying
        : VerificationStatus.waiting;
    _message = widget.token.isNotEmpty
        ? 'We’re securely confirming your email address.'
        : 'We sent a verification link to your email address.';

    _initEmail();
    if (widget.token.isNotEmpty) {
      _verifyToken(widget.token);
    }
  }

  Future<void> _initEmail() async {
    if (_email.isEmpty) {
      final pending = await getPendingVerificationEmail();
      if (mounted && pending.isNotEmpty) {
        setState(() => _email = pending);
      }
    }
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    setState(() => _cooldown = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_cooldown <= 1) {
        timer.cancel();
        if (mounted) setState(() => _cooldown = 0);
      } else {
        if (mounted) setState(() => _cooldown -= 1);
      }
    });
  }

  Future<void> _verifyToken(String token) async {
    if (_attemptedToken == token) return;
    _attemptedToken = token;

    try {
      await verifyEmailToken(token);
      if (!mounted) return;
      setState(() {
        _status = VerificationStatus.verified;
        _issue = null;
        _message =
            'Your email is verified and your ${Branding.productName} account is ready.';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _status = VerificationStatus.failed;
        if (e.code == 'VERIFICATION_TOKEN_EXPIRED') {
          _issue = VerificationIssue.expired;
          _message = 'This verification link has expired. Request a fresh link below to finish setting up your account.';
        } else if (e.code == 'INVALID_VERIFICATION_TOKEN') {
          _issue = VerificationIssue.invalidOrUsed;
          _message = 'This verification link is no longer valid. It may have already been used to verify your account.';
        } else {
          _issue = VerificationIssue.other;
          _message = e.message.isNotEmpty ? e.message : 'We could not verify this link. Please request a fresh one and try again.';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _status = VerificationStatus.failed;
        _issue = VerificationIssue.other;
        _message = 'We could not verify this link. Please request a fresh one and try again.';
      });
    }
  }

  Future<void> _handleResend() async {
    final normalized = _email.trim();
    if (normalized.isEmpty) {
      setState(() {
        _status = VerificationStatus.failed;
        _issue = VerificationIssue.other;
        _message =
            'Enter your email address to receive a new verification link.';
      });
      return;
    }

    setState(() => _isResending = true);

    try {
      await resendVerificationEmail(normalized);
      if (!mounted) return;
      setState(() {
        _status = VerificationStatus.waiting;
        _issue = null;
        _message = 'A fresh verification link is on its way. It will expire in 1 hour.';
      });
      _startCooldown(60);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'VERIFICATION_EMAIL_RATE_LIMITED') {
        final retryAfter = e.details?['retry_after_seconds'];
        if (retryAfter is num) {
          _startCooldown(math.max(1, retryAfter.toInt()));
        }
      }
      setState(() {
        _status = VerificationStatus.failed;
        _issue = VerificationIssue.other;
        _message = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _status = VerificationStatus.failed;
        _issue = VerificationIssue.other;
        _message = 'Could not resend the verification email.';
      });
    } finally {
      if (mounted) setState(() => _isResending = false);
    }
  }

  Future<void> _openGmail() async {
    const url = 'https://mail.google.com/mail/u/0/#inbox';
    if (await canLaunchUrlString(url)) {
      await launchUrlString(url);
    }
  }

  void _goLogin() {
    goBackOrTo(context, '/login');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pageBackground,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          onPressed: _goLogin,
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.ink),
          tooltip: 'Back to login',
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth > 700;
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: math.max(0, constraints.maxHeight - 120),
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
                    child: _buildContent(isWide),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildContent(bool isWide) {
    final heading = _getHeading();
    final hasLinkIssue =
        _issue == VerificationIssue.invalidOrUsed ||
        _issue == VerificationIssue.expired;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _StatusIcon(status: _status),
        const SizedBox(height: 25),
        Text(
          'SECURE ACCOUNT VERIFICATION',
          style: GoogleFonts.dmSans(
            fontSize: AppTextSizes.small,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.8,
            color: AppColors.loginPrimaryDark,
          ),
        ),
        const SizedBox(height: 17),
        Text(
          heading,
          style: AppTheme.authHeading(
            isWide ? AppTextSizes.hero : AppTextSizes.displayLarge,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          _message,
          style: GoogleFonts.dmSans(
            fontSize: AppTextSizes.bodyLarge,
            height: 1.7,
            color: _status == VerificationStatus.failed
                ? AppColors.errorText
                : AppColors.loginMuted,
            fontWeight: _status == VerificationStatus.failed
                ? FontWeight.w600
                : FontWeight.normal,
          ),
        ),
        if (hasLinkIssue) ...[const SizedBox(height: 24), _buildIssueCard()],
        const SizedBox(height: 32),
        if (_status == VerificationStatus.verifying)
          _buildVerifyingIndicator()
        else if (_status == VerificationStatus.verified)
          _buildVerifiedActions()
        else
          _buildForm(),
        if (_status != VerificationStatus.verified &&
            _status != VerificationStatus.verifying) ...[
          const SizedBox(height: 24),
          Center(
            child: Wrap(
              alignment: WrapAlignment.center,
              children: [
                Text(
                  'Already verified? ',
                  style: textStyle(
                    AppTextSizes.label,
                    color: AppColors.loginMuted,
                  ),
                ),
                TextButton(
                  onPressed: _goLogin,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: Text(
                    'Return to login',
                    style: textStyle(
                      AppTextSizes.label,
                      weight: FontWeight.w700,
                      color: AppColors.loginPrimaryDark,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  String _getHeading() {
    if (_status == VerificationStatus.verified) return 'You’re all set.';
    if (_status == VerificationStatus.verifying) return 'Confirming email…';
    if (_issue == VerificationIssue.invalidOrUsed) {
      return 'Already used?';
    }
    if (_issue == VerificationIssue.expired) return 'Link expired.';
    if (_status == VerificationStatus.failed) return 'Need a fresh link?';
    return 'Check your inbox.';
  }

  Widget _buildIssueCard() {
    final isInvalid = _issue == VerificationIssue.invalidOrUsed;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.loginPrimarySoft,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.loginPrimaryBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isInvalid ? 'You may already be verified' : 'Links last for 1 hour',
            style: textStyle(
              AppTextSizes.body,
              weight: FontWeight.w700,
              color: AppColors.recoveryTitle,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            isInvalid
                ? 'Try logging in first. If your account still needs verification, request a new email below.'
                : 'Enter your email below and we’ll send a new secure, one-time link.',
            style: GoogleFonts.dmSans(
              fontSize: AppTextSizes.label,
              height: 1.5,
              color: AppColors.recoveryBody,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVerifyingIndicator() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.pageBackground,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: AppColors.loginPrimary,
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Verifying your secure link',
                  style: textStyle(
                    AppTextSizes.body,
                    weight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                Text(
                  'This usually takes only a moment.',
                  style: textStyle(AppTextSizes.small, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVerifiedActions() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          height: 54,
          child: ElevatedButton(
            onPressed: _goLogin,
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('Continue to login'),
                SizedBox(width: 12),
                Icon(Icons.arrow_forward, size: 18),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Your account is ready whenever you are.',
          style: textStyle(AppTextSizes.body, color: AppColors.loginMuted),
        ),
      ],
    );
  }

  Widget _buildForm() {
    final hasLinkIssue =
        _issue == VerificationIssue.invalidOrUsed ||
        _issue == VerificationIssue.expired;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
          onChanged: (val) => setState(() => _email = val),
          controller: TextEditingController(text: _email)
            ..selection = TextSelection.collapsed(offset: _email.length),
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(hintText: 'you@company.com'),
          enabled: !_isResending,
        ),
        const SizedBox(height: 24),
        if (hasLinkIssue)
          SizedBox(
            width: double.infinity,
            height: 54,
            child: ElevatedButton(
              onPressed: _goLogin,
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('Try logging in'),
                  SizedBox(width: 12),
                  Icon(Icons.arrow_forward, size: 18),
                ],
              ),
            ),
          )
        else
          SizedBox(
            width: double.infinity,
            height: 54,
            child: ElevatedButton(
              onPressed: _openGmail,
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('Open Gmail'),
                  SizedBox(width: 12),
                  Icon(Icons.open_in_new, size: 18),
                ],
              ),
            ),
          ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: 54,
          child: OutlinedButton(
            onPressed: (_isResending || _cooldown > 0) ? null : _handleResend,
            child: Text(
              _isResending
                  ? 'Sending a new link…'
                  : _cooldown > 0
                  ? 'Resend available in ${_cooldown}s'
                  : 'Resend verification email',
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusIcon extends StatelessWidget {
  final VerificationStatus status;

  const _StatusIcon({required this.status});

  @override
  Widget build(BuildContext context) {
    Color bgColor = AppColors.overviewBadgeBackground;
    Color iconColor = AppColors.loginPrimary;
    IconData icon = Icons.email_rounded;

    if (status == VerificationStatus.verified) {
      bgColor = AppColors.signupGreenSoft;
      iconColor = AppColors.signupGreen;
      icon = Icons.check_circle_rounded;
    } else if (status == VerificationStatus.failed) {
      bgColor = AppColors.errorBackground;
      iconColor = AppColors.errorText;
      icon = Icons.error_rounded;
    } else if (status == VerificationStatus.verifying) {
      return Container(
        width: 54,
        height: 54,
        alignment: Alignment.center,
        decoration: BoxDecoration(borderRadius: AppRadii.card, color: bgColor),
        child: const SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: AppColors.loginPrimary,
          ),
        ),
      );
    }

    return Container(
      width: 54,
      height: 54,
      alignment: Alignment.center,
      decoration: BoxDecoration(borderRadius: AppRadii.card, color: bgColor),
      child: Icon(icon, size: 24, color: iconColor),
    );
  }
}

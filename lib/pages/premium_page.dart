import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../constants/branding.dart';
import '../services/auth_api.dart';
import '../services/payments_api.dart';
import '../services/razorpay_web_checkout.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';

const int _aiCreditDisplayScale = 1000000;
const int _weeksPerMonth = 4;
const String _checkoutThemeColor = '#635BFF';

class PremiumPage extends StatefulWidget {
  const PremiumPage({super.key});

  @override
  State<PremiumPage> createState() => _PremiumPageState();
}

class _PremiumPageState extends State<PremiumPage> {
  Razorpay? _razorpay;
  SubscriptionPlan? _plan;
  AccessSnapshot? _access;
  UserProfile? _user;
  List<PremiumPayment> _payments = const [];
  String _effectiveFrom = '';
  String? _checkoutSubscriptionId;
  String? _error;
  String? _message;
  String? _paymentsError;
  bool _loading = true;
  bool _paying = false;
  bool _paymentsLoading = false;
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      _razorpay = Razorpay()
        ..on(Razorpay.EVENT_PAYMENT_SUCCESS, _handlePaymentSuccess)
        ..on(Razorpay.EVENT_PAYMENT_ERROR, _handlePaymentError)
        ..on(Razorpay.EVENT_EXTERNAL_WALLET, _handleExternalWallet);
    }
    _load();
  }

  @override
  void dispose() {
    _razorpay?.clear();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait<dynamic>([
        getSubscriptionPlans(),
        getAccessSnapshot(),
        getCurrentUserProfile(),
      ]);
      final matrix = results[0] as SubscriptionPlanMatrix;
      final plan = matrix.plans.where((item) => item.code == premiumPlanCode);
      if (plan.isEmpty) {
        throw StateError('No Premium plan is currently available');
      }
      if (!mounted) return;
      setState(() {
        _plan = plan.first;
        _effectiveFrom = matrix.effectiveFrom;
        _access = results[1] as AccessSnapshot;
        _user = results[2] as UserProfile;
      });
      if (_access?.active == true) await _loadPayments();
    } catch (err) {
      if (!mounted) return;
      setState(() => _error = _errorText(err, 'Could not load Premium'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadPayments() async {
    setState(() {
      _paymentsLoading = true;
      _paymentsError = null;
    });
    try {
      final payments = await getPremiumPayments();
      if (mounted) setState(() => _payments = payments);
    } catch (err) {
      if (mounted) {
        setState(
          () => _paymentsError = _errorText(
            err,
            'Could not load payment history',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _paymentsLoading = false);
    }
  }

  Future<void> _startCheckout() async {
    final plan = _plan;
    if (_paying || plan == null) return;
    if (!plan.availableForPurchase) {
      setState(
        () => _error =
            'The Premium plan is not currently available for purchase.',
      );
      return;
    }
    setState(() {
      _paying = true;
      _error = null;
      _message = null;
    });
    try {
      final subscription = await createPremiumSubscription();
      if (subscription.amount != plan.amount ||
          subscription.currency != plan.currency ||
          subscription.period != plan.billingInterval) {
        throw StateError(
          'The checkout price does not match the current Premium offer. Please try again later.',
        );
      }
      _checkoutSubscriptionId = subscription.subscriptionId;
      final options = <String, dynamic>{
        'key': subscription.keyId,
        'subscription_id': subscription.subscriptionId,
        'name': subscription.name,
        'description': subscription.description,
        'prefill': {'name': _user?.name ?? '', 'email': _user?.email ?? ''},
        'theme': {'color': _checkoutThemeColor},
      };
      if (kIsWeb) {
        await openRazorpayWebCheckout(
          options: options,
          onSuccess: (response) => _completeCheckout(
            subscriptionId: response['razorpay_subscription_id']?.toString(),
            paymentId: response['razorpay_payment_id']?.toString(),
            signature: response['razorpay_signature']?.toString(),
          ),
          onFailure: _showCheckoutError,
          onDismiss: _checkoutDismissed,
        );
      } else if (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS) {
        _razorpay!.open(options);
      } else {
        throw StateError(
          'Razorpay Checkout is available on Android, iOS, and the browser preview.',
        );
      }
    } catch (err) {
      if (!mounted) return;
      _showCheckoutError(
        _errorText(err, 'Could not start subscription checkout'),
      );
    }
  }

  void _handlePaymentSuccess(PaymentSuccessResponse response) {
    final data = response.data;
    _completeCheckout(
      subscriptionId: data?['razorpay_subscription_id']?.toString(),
      paymentId: response.paymentId,
      signature: response.signature,
    );
  }

  Future<void> _completeCheckout({
    String? subscriptionId,
    String? paymentId,
    String? signature,
  }) async {
    subscriptionId ??= _checkoutSubscriptionId;
    if (subscriptionId == null ||
        paymentId == null ||
        signature == null ||
        subscriptionId.isEmpty ||
        paymentId.isEmpty ||
        signature.isEmpty) {
      _showCheckoutError(
        'Checkout completed without the verification details. Please refresh and try again.',
      );
      return;
    }
    try {
      final access = await verifyPremiumSubscription(
        subscriptionId: subscriptionId,
        paymentId: paymentId,
        signature: signature,
      );
      if (!mounted) return;
      setState(() {
        _access = access;
        _message = 'Subscription verified. Premium is now active and will renew automatically.';
        _error = null;
      });
      await _loadPayments();
    } catch (err) {
      if (!mounted) return;
      _showCheckoutError(_errorText(err, 'Could not verify subscription'));
      try {
        final access = await getAccessSnapshot();
        if (mounted) setState(() => _access = access);
      } catch (_) {}
    } finally {
      if (mounted) _checkoutDismissed();
    }
  }

  void _handlePaymentError(PaymentFailureResponse response) {
    if (!mounted) return;
    final description = response.error?['description']?.toString();
    _showCheckoutError(
      description?.isNotEmpty == true
          ? description!
          : response.message ??
                'Subscription authorisation failed. Please try again.',
    );
  }

  void _checkoutDismissed() {
    if (!mounted) return;
    setState(() {
      _paying = false;
      _checkoutSubscriptionId = null;
    });
  }

  void _showCheckoutError(String message) {
    if (!mounted) return;
    setState(() {
      _paying = false;
      _checkoutSubscriptionId = null;
      _error = message;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _handleExternalWallet(ExternalWalletResponse response) {
    if (!mounted) return;
    setState(() {
      _paying = false;
      _checkoutSubscriptionId = null;
      _message = response.walletName == null
          ? 'Continue in your selected wallet to complete the payment.'
          : 'Continue in ${response.walletName} to complete the payment.';
    });
  }

  Future<void> _confirmCancellation() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancel automatic renewal?'),
        content: Text(
          _access?.expiresAt == null
              ? 'Future subscription renewals will stop.'
              : 'You will keep Premium access until ${_formatDate(_access!.expiresAt!)}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep subscription'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('Cancel renewal'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _cancelling = true;
      _error = null;
      _message = null;
    });
    try {
      final access = await cancelPremiumSubscription();
      if (!mounted) return;
      setState(() {
        _access = access;
        _message = access.active && access.expiresAt != null
            ? 'Automatic renewal is cancelled. Premium remains active until ${_formatDate(access.expiresAt!)}.'
            : 'Automatic renewal is cancelled.';
      });
    } catch (err) {
      if (mounted) {
        setState(
          () => _error = _errorText(err, 'Could not cancel the subscription'),
        );
      }
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: 'Plan & Payments',
      sub: 'Manage your plan and view payment history',
      selectedId: 'premium',
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            if (_loading && _plan == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 80),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              if (_access != null) ...[
                _paymentEnvironmentBanner(),
                const SizedBox(height: 16),
              ],
              if (_access?.active == true) _memberSummary() else _upgradeHero(),
              if (_plan != null) ...[const SizedBox(height: 16), _benefits()],
              if (_access?.active == true) ...[
                const SizedBox(height: 16),
                _paymentHistory(),
              ],
              if (_message != null) ...[
                const SizedBox(height: 14),
                _notice(_message!, success: true),
              ],
              if (_error != null) ...[
                const SizedBox(height: 14),
                _notice(_error!),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _paymentEnvironmentBanner() {
    final testMode = _access!.paymentEnvironment == 'test';
    final foreground = testMode
        ? const Color(0xFF854D0E)
        : const Color(0xFF166534);
    final background = testMode
        ? const Color(0xFFFEFCE8)
        : const Color(0xFFF0FDF4);
    final border = testMode ? const Color(0xFFFACC15) : const Color(0xFF86EFAC);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: foreground,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              testMode ? 'TEST' : 'LIVE',
              style: GoogleFonts.inter(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  testMode
                      ? 'Test payment environment'
                      : 'Live payment environment',
                  style: GoogleFonts.inter(
                    color: foreground,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  testMode
                      ? 'Transactions are simulated and no real money will be charged.'
                      : 'Subscription payments use real payment methods and may create actual charges.',
                  style: GoogleFonts.inter(
                    color: foreground,
                    fontSize: 11,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _upgradeHero() {
    final plan = _plan;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.upgradeCardBorder),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, AppColors.upgradeCardBackground],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D211D35),
            blurRadius: 20,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${Branding.productName.toUpperCase()} PREMIUM',
            style: GoogleFonts.inter(
              fontSize: 10,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Make your money make more sense.',
            style: GoogleFonts.inter(
              fontSize: 28,
              height: 1.15,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            plan?.description ?? 'Bring deeper insights and thoughtful planning into one clear financial picture.',
            style: GoogleFonts.inter(
              fontSize: 13,
              height: 1.55,
              color: AppColors.bodyText,
            ),
          ),
          const SizedBox(height: 20),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  plan?.name ?? 'Premium subscription',
                  style: ink(15, weight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _formatPrice(plan),
                      style: ink(30, weight: FontWeight.w800),
                    ),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text('/ month', style: muted(12)),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text('One recurring plan. No hidden tiers.', style: muted(11)),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed:
                        _loading ||
                            _paying ||
                            plan?.availableForPurchase != true
                        ? null
                        : _startCheckout,
                    icon: _paying
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.arrow_forward_rounded, size: 18),
                    label: Text(
                      _paying
                          ? 'Opening secure checkout…'
                          : 'Upgrade to Premium',
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.lock_outline,
                      size: 14,
                      color: AppColors.muted,
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        'Secure recurring payments powered by Razorpay',
                        textAlign: TextAlign.center,
                        style: muted(10),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _assurance('Keep all your existing data'),
          _assurance('Cancel automatic renewal anytime'),
          _assurance('Upgrade takes effect immediately'),
        ],
      ),
    );
  }

  Widget _memberSummary() {
    final access = _access!;
    final cancelled = access.subscriptionStatus == 'cancelled';
    return FinCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${Branding.productName.toUpperCase()} PREMIUM',
            style: GoogleFonts.inter(
              fontSize: 10,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _plan?.name ?? 'Smarter planning, deeper financial insights.',
            style: ink(22, weight: FontWeight.w800),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 18,
            runSpacing: 14,
            children: [
              _metric('Membership', '${Branding.productName} Premium'),
              _metric(
                'Subscription status',
                _titleCase(access.subscriptionStatus ?? 'Active'),
              ),
              _metric(
                cancelled ? 'Access until' : 'Next renewal',
                access.expiresAt == null
                    ? 'Not available'
                    : _formatDate(access.expiresAt!),
              ),
              _metric('Your subscription', _formatPrice(_plan)),
            ],
          ),
          const Divider(height: 32),
          if (cancelled)
            Text(
              access.expiresAt == null
                  ? 'Automatic renewal is cancelled.'
                  : 'Automatic renewal is cancelled. Premium access continues until ${_formatDate(access.expiresAt!)}.',
              style: muted(12),
            )
          else
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Manage your subscription',
                        style: ink(13, weight: FontWeight.w600),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Review or cancel automatic renewal here.',
                        style: muted(11),
                      ),
                    ],
                  ),
                ),
                if (access.canCancel)
                  OutlinedButton(
                    onPressed: _cancelling ? null : _confirmCancellation,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                    ),
                    child: Text(_cancelling ? 'Cancelling…' : 'Cancel renewal'),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _benefits() {
    final features = _features(_plan!.rules);
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _access?.active == true
                ? 'YOUR PREMIUM BENEFITS'
                : 'EVERYTHING IN PREMIUM',
            style: GoogleFonts.inter(
              fontSize: 10,
              letterSpacing: 1.1,
              fontWeight: FontWeight.w800,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _access?.active == true
                ? 'Your features and monthly allowances'
                : 'Your complete Premium allowance.',
            style: ink(18, weight: FontWeight.w700),
          ),
          if (_access?.active != true && _effectiveFrom.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              'Prices and limits from the plan effective ${_formatDate(_effectiveFrom)}.',
              style: muted(11),
            ),
          ],
          const SizedBox(height: 16),
          for (var index = 0; index < features.length; index++) ...[
            _featureRow(features[index]),
            if (index != features.length - 1) const Divider(height: 22),
          ],
        ],
      ),
    );
  }

  Widget _paymentHistory() {
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Payment history',
                  style: ink(16, weight: FontWeight.w700),
                ),
              ),
              if (!_paymentsLoading && _paymentsError == null)
                Text(
                  '${_payments.length} ${_payments.length == 1 ? 'payment' : 'payments'}',
                  style: muted(11, weight: FontWeight.w600),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text('Your Premium payments, in one place.', style: muted(11)),
          const SizedBox(height: 16),
          if (_paymentsLoading)
            const Center(child: CircularProgressIndicator())
          else if (_paymentsError != null)
            _notice(_paymentsError!)
          else if (_payments.isEmpty)
            Text('No payment transactions found.', style: muted(12))
          else
            for (var index = 0; index < _payments.length; index++) ...[
              _paymentRow(_payments[index]),
              if (index != _payments.length - 1) const Divider(height: 22),
            ],
        ],
      ),
    );
  }

  Widget _paymentRow(PremiumPayment payment) {
    final successful = const {
      'captured',
      'paid',
      'authorized',
    }.contains(payment.status.toLowerCase());
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: successful ? AppColors.successSoft : AppColors.primarySoft,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(
            Icons.receipt_long_outlined,
            size: 18,
            color: successful ? AppColors.successInk : AppColors.primary,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _formatDate(payment.paidAt),
                style: ink(12, weight: FontWeight.w600),
              ),
              const SizedBox(height: 3),
              Text(
                payment.id,
                overflow: TextOverflow.ellipsis,
                style: muted(10),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              _formatAmount(payment.amount, payment.currency),
              style: ink(12, weight: FontWeight.w700),
            ),
            const SizedBox(height: 3),
            Text(_titleCase(payment.status), style: muted(10)),
          ],
        ),
      ],
    );
  }

  Widget _featureRow(_PlanFeature feature) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(feature.icon, size: 19, color: AppColors.primary),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(feature.title, style: ink(13, weight: FontWeight.w600)),
            const SizedBox(height: 3),
            Text(
              feature.copy,
              style: GoogleFonts.inter(
                fontSize: 11,
                height: 1.45,
                color: AppColors.muted,
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _metric(String label, String value) => SizedBox(
    width: 150,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: muted(10)),
        const SizedBox(height: 4),
        Text(value, style: ink(12, weight: FontWeight.w700)),
      ],
    ),
  );

  Widget _assurance(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        const Icon(Icons.check_circle, size: 15, color: AppColors.success),
        const SizedBox(width: 8),
        Text(
          text,
          style: GoogleFonts.inter(fontSize: 11, color: AppColors.bodyText),
        ),
      ],
    ),
  );

  Widget _notice(String text, {bool success = false}) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: success ? AppColors.successSoft : AppColors.dangerSoft,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: success
            ? AppColors.success.withValues(alpha: 0.35)
            : AppColors.danger.withValues(alpha: 0.3),
      ),
    ),
    child: Text(
      text,
      style: GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: success ? AppColors.successInk : AppColors.dangerInk,
      ),
    ),
  );
}

class _PlanFeature {
  final String title;
  final String copy;
  final IconData icon;

  const _PlanFeature(this.title, this.copy, this.icon);
}

List<_PlanFeature> _features(SubscriptionPlanRules rules) => [
  _PlanFeature(
    'Monthly transactions',
    _formatLimit(rules.monthlyTransactions, 'transactions every month'),
    Icons.receipt_long_outlined,
  ),
  _PlanFeature(
    'Custom categories',
    rules.customCategories == null
        ? 'Unlimited custom categories, plus ${rules.systemCategories} system defaults'
        : '${rules.customCategories} custom categories, plus ${rules.systemCategories} system defaults',
    Icons.category_outlined,
  ),
  _PlanFeature(
    'Accounts',
    _formatLimit(rules.maxAccounts, 'accounts'),
    Icons.account_balance_wallet_outlined,
  ),
  _PlanFeature(
    'Goals',
    _formatLimit(rules.maxGoals, 'financial goals'),
    Icons.emoji_events_outlined,
  ),
  _PlanFeature(
    'Budgets',
    _formatLimit(rules.maxBudgets, 'budgets'),
    Icons.savings_outlined,
  ),
  _PlanFeature(
    'Recurring transactions',
    _formatLimit(rules.recurringTransactions, 'recurring transactions'),
    Icons.event_repeat_outlined,
  ),
  _PlanFeature(
    'AI processing credits',
    '${rules.monthlyAiCreditMicros / _aiCreditDisplayScale} shared AI credits every month for chat and image scans',
    Icons.auto_awesome_outlined,
  ),
  _PlanFeature(
    'AI insights',
    '${rules.monthlyAiInsights} AI insights every month — about ${(rules.monthlyAiInsights / _weeksPerMonth).round()} each week',
    Icons.lightbulb_outline,
  ),
  const _PlanFeature(
    'Document scans',
    'Transaction image scanning uses the same AI credit balance based on actual processing',
    Icons.document_scanner_outlined,
  ),
];

String _formatLimit(int? value, String label) =>
    value == null ? 'Unlimited $label' : '$value $label';

String _formatPrice(SubscriptionPlan? plan) =>
    plan == null ? '—' : _formatAmount(plan.amount, plan.currency);

String _formatAmount(int amount, String currency) {
  try {
    return NumberFormat.simpleCurrency(
      locale: 'en_IN',
      name: currency,
      decimalDigits: amount % 100 == 0 ? 0 : 2,
    ).format(amount / 100);
  } catch (_) {
    return '$currency ${(amount / 100).toStringAsFixed(2)}';
  }
}

String _formatDate(String value) {
  final normalized = value.contains('T') ? value : value.replaceFirst(' ', 'T');
  final date = DateTime.tryParse(normalized);
  return date == null ? value : DateFormat.yMMMd().format(date.toLocal());
}

String _titleCase(String value) => value.isEmpty
    ? value
    : '${value[0].toUpperCase()}${value.substring(1).toLowerCase()}';

String _errorText(Object error, String fallback) =>
    error is ApiException && error.message.isNotEmpty
    ? error.message
    : error is StateError
    ? error.message
    : fallback;

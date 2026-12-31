import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/api.dart';
import '../constants/branding.dart';
import '../services/auth_api.dart';
import '../services/payments_api.dart';
import '../services/store_purchases.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';

const int _aiCreditDisplayScale = 1000000;
const int _monthsPerYear = 12;
const String _googleMonthlyBillingPeriod = 'P1M';
const String _googleYearlyBillingPeriod = 'P1Y';
const String _storeUnavailableMessage =
    'We could not load Premium from the app store. Check your connection and try again.';
const String _signInRequiredMessage = 'Sign in to purchase or restore Premium.';

class PremiumPage extends StatefulWidget {
  const PremiumPage({super.key});

  @override
  State<PremiumPage> createState() => _PremiumPageState();
}

class _PremiumPageState extends State<PremiumPage> {
  final InAppPurchase _store = InAppPurchase.instance;
  List<ProductDetails> _storeProducts = const [];
  List<SubscriptionPlan> _plans = const [];
  String _billingInterval = yearlyBillingInterval;
  AccessSnapshot? _access;
  List<PremiumPayment> _payments = const [];
  String _effectiveFrom = '';
  // Set when the plan or its store price could not be loaded.
  String? _loadError;
  String? _error;
  String? _message;
  String? _paymentsError;
  bool _loading = true;
  bool _paymentsLoading = false;
  bool _cancelling = false;
  bool _offerSupport = false;
  String _checkoutMode = checkoutModeInApp;
  String? _storeName;

  bool get _paying => storePurchases.paying;

  bool get _restoring => storePurchases.restoring;

  bool get _usesNativeStore => _checkoutMode == checkoutModeInApp;

  SubscriptionPlan? get _plan => _planFor(_billingInterval);

  SubscriptionPlan? _planFor(String interval) {
    for (final plan in _plans) {
      if (plan.billingInterval == interval) return plan;
    }
    return null;
  }

  /// The yearly plan, when this member can switch to it in Google Play.
  SubscriptionPlan? get _switchPlan {
    final access = _access;
    if (access == null ||
        !access.active ||
        !_usesNativeStore ||
        _storeName != storeGoogle ||
        access.provider != storeGoogle ||
        access.subscriptionStatus != activeSubscriptionStatus ||
        access.billingInterval != monthlyBillingInterval ||
        (access.subscriptionId ?? '').isEmpty) {
      return null;
    }
    final plan = _planFor(yearlyBillingInterval);
    return plan != null &&
            plan.availableForPurchase &&
            _storeProductFor(plan) != null
        ? plan
        : null;
  }

  ProductDetails? _storeProductFor(SubscriptionPlan? plan) {
    if (plan == null) return null;
    final productId = plan.storeProductId ?? plan.storeProductIds[_storeName];
    if (productId == null || productId.isEmpty) return null;
    final matches = _storeProducts
        .where((product) => _matchesStorePlan(product, plan, productId))
        .toList();
    if (matches.isEmpty) return null;
    for (final product in matches) {
      if (_isGoogleBasePlan(product)) return product;
    }
    return matches.first;
  }

  ProductDetails? _storeProductForAccess(AccessSnapshot access) {
    final productId = access.productId;
    if (productId == null || productId.isEmpty) return null;
    final interval = access.billingInterval;
    for (final plan in _plans) {
      if (interval != null && plan.billingInterval != interval) continue;
      final product = _storeProductFor(plan);
      if (product != null && product.id == productId) return product;
    }
    for (final product in _storeProducts) {
      if (product.id == productId) return product;
    }
    return null;
  }

  bool _matchesStorePlan(
    ProductDetails product,
    SubscriptionPlan plan,
    String productId,
  ) {
    if (product.id != productId) return false;
    if (defaultTargetPlatform != TargetPlatform.android) return true;
    final billingPeriod = _googleBillingPeriod(product);
    if (billingPeriod == null) return true;
    return billingPeriod == _googlePeriodForInterval(plan.billingInterval);
  }

  bool _isGoogleBasePlan(ProductDetails product) {
    if (product is! GooglePlayProductDetails) return true;
    final offer = _googleOffer(product);
    return offer == null || offer.offerId == null;
  }

  String? _googleBillingPeriod(ProductDetails product) {
    final phases = _googleOffer(product)?.pricingPhases;
    if (phases == null || phases.isEmpty) return null;
    return phases.last.billingPeriod;
  }

  SubscriptionOfferDetailsWrapper? _googleOffer(ProductDetails product) {
    if (product is! GooglePlayProductDetails) return null;
    final index = product.subscriptionIndex;
    final offers = product.productDetails.subscriptionOfferDetails;
    if (index == null || offers == null || index >= offers.length) return null;
    return offers[index];
  }

  String _googlePeriodForInterval(String interval) =>
      interval == yearlyBillingInterval
      ? _googleYearlyBillingPeriod
      : _googleMonthlyBillingPeriod;

  // Yearly is offered first when it exists because it costs less per month.
  void _setPlans(List<SubscriptionPlan> plans) {
    _plans = plans;
    if (_plan != null || plans.isEmpty) return;
    _billingInterval = plans.first.billingInterval;
  }

  @override
  void initState() {
    super.initState();
    storePurchases.addListener(_syncStorePurchases);
    _load();
    // Show a result that arrived while this page was closed, and retry any
    // purchase that could not be confirmed earlier.
    _syncStorePurchases();
    unawaited(storePurchases.recoverUnfinished());
  }

  @override
  void dispose() {
    storePurchases.removeListener(_syncStorePurchases);
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _loadError = null;
        _error = null;
      });
    }
    try {
      final token = await getToken();
      if (token == null || token.isEmpty) {
        throw StateError(_signInRequiredMessage);
      }
      final results = await Future.wait<dynamic>([
        getSubscriptionPlans(),
        getAccessSnapshot(),
      ]);
      final matrix = results[0] as SubscriptionPlanMatrix;
      final plans = matrix.plans
          .where((item) => item.code == premiumPlanCode)
          .toList();
      if (plans.isEmpty) {
        throw StateError('No Premium plan is currently available');
      }
      if (!mounted) return;
      setState(() {
        _setPlans(plans);
        _effectiveFrom = matrix.effectiveFrom;
        _checkoutMode = matrix.checkoutMode;
        _storeName = matrix.store ?? deviceStoreName();
        _access = results[1] as AccessSnapshot;
      });
      if (matrix.checkoutMode == checkoutModeInApp) await _loadStoreProducts();
      if (_access?.active == true) await _loadPayments();
    } catch (err) {
      if (!mounted) return;
      setState(() => _loadError = _errorText(err, 'Could not load Premium'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadStoreProducts() async {
    final storeName = _storeName;
    final productIds = _plans
        .map((plan) => plan.storeProductId ?? plan.storeProductIds[storeName])
        .whereType<String>()
        .where((id) => id.isNotEmpty)
        .toSet();
    if (productIds.isEmpty) {
      throw StateError(_storeUnavailableMessage);
    }
    if (!await _store.isAvailable()) {
      throw StateError(_storeUnavailableMessage);
    }
    final response = await _store.queryProductDetails(productIds);
    if (response.error != null || response.productDetails.isEmpty) {
      throw StateError(_storeUnavailableMessage);
    }
    if (!mounted) return;
    setState(() {
      _storeProducts = response.productDetails;
      // Only offer billing periods the store can actually sell.
      _setPlans(
        _plans.where((plan) => _storeProductFor(plan) != null).toList(),
      );
    });
    if (_plans.isEmpty) throw StateError(_storeUnavailableMessage);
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
    final product = _storeProductFor(plan);
    if (!plan.availableForPurchase || !_usesNativeStore || product == null) {
      setState(
        () => _error =
            'The Premium plan is not currently available for purchase.',
      );
      return;
    }
    _clearNotices();
    await storePurchases.buy(product, plan.billingInterval);
  }

  Future<void> _startPlanSwitch() async {
    final plan = _switchPlan;
    final product = _storeProductFor(plan);
    if (_paying || plan == null || product == null) return;
    _clearNotices();
    await storePurchases.buy(
      product,
      plan.billingInterval,
      replacesPurchaseToken: _access?.subscriptionId,
    );
  }

  Future<void> _restoreStorePurchases() async {
    if (!_usesNativeStore || _restoring) return;
    _clearNotices();
    await storePurchases.restore();
  }

  void _clearNotices() => setState(() {
    _error = null;
    _message = null;
    _offerSupport = false;
  });

  /// Shows the state of the app-wide purchase service.
  void _syncStorePurchases() {
    if (!mounted) return;
    final notice = storePurchases.takeNotice();
    setState(() {
      _access = premiumAccess.value ?? _access;
      if (notice == null) return;
      _message = notice.success ? notice.message : null;
      _error = notice.success ? null : notice.message;
      _offerSupport = notice.offerSupport;
    });
    if (notice == null) return;
    // The inline notice can be below the visible part of the page.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showSnackBar(notice.message);
    });
  }

  Future<void> _openSubscriptionManagement() async {
    final value = _access?.managementUrl;
    final uri = value == null ? null : Uri.tryParse(value);
    if (uri == null ||
        !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        _showCheckoutError(
          'Could not open your app store subscription settings.',
        );
      }
    }
  }

  String get _supportEmail => ApiConfig.supportEmail.trim();

  Future<void> _contactSupport() async {
    final subject = Uri.encodeComponent(
      '${Branding.productName} Premium purchase',
    );
    if (!await launchUrl(Uri.parse('mailto:$_supportEmail?subject=$subject'))) {
      _showCheckoutError('Email us at $_supportEmail for help.');
    }
  }

  void _showCheckoutError(String message) {
    if (!mounted) return;
    setState(() {
      _error = message;
      _offerSupport = false;
    });
    _showSnackBar(message);
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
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
            style: TextButton.styleFrom(foregroundColor: AppColors.dangerInk),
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
              if (_access?.active == true) _memberSummary() else _upgradeHero(),
              if (_plan != null) ...[const SizedBox(height: 16), _benefits()],
              if (_access?.active == true &&
                  !{'apple', 'google'}.contains(_access?.provider)) ...[
                const SizedBox(height: 16),
                _paymentHistory(),
              ],
              if (_access?.active == true && _loadError != null) ...[
                const SizedBox(height: 14),
                _loadFailure(_loadError!),
              ],
              if (_message != null) ...[
                const SizedBox(height: 14),
                _notice(_message!, success: true),
              ],
              if (_error != null) ...[
                const SizedBox(height: 14),
                _notice(_error!),
                if (_offerSupport && _supportEmail.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _contactSupport,
                      icon: const Icon(Icons.support_agent_outlined),
                      label: const Text('Contact support'),
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  // Store prices take precedence because they are what the customer is charged.
  String _planPrice(SubscriptionPlan? plan) =>
      _storeProductFor(plan)?.price ??
      (_usesNativeStore ? '—' : _formatPrice(plan));

  double _planAmount(SubscriptionPlan plan) =>
      _storeProductFor(plan)?.rawPrice ?? plan.amount / 100;

  int? get _yearlySavingsPercent {
    final monthly = _planFor(monthlyBillingInterval);
    final yearly = _planFor(yearlyBillingInterval);
    if (monthly == null || yearly == null) return null;
    final monthlyTotal = _planAmount(monthly) * _monthsPerYear;
    final yearlyTotal = _planAmount(yearly);
    if (monthlyTotal <= yearlyTotal) return null;
    return ((1 - yearlyTotal / monthlyTotal) * 100).floor();
  }

  String _memberPrice(AccessSnapshot access) {
    final amount = access.subscriptionAmount;
    final price =
        _storeProductForAccess(access)?.price ??
        (amount == null
            ? null
            : _formatAmount(amount, access.subscriptionCurrency ?? 'INR'));
    final interval = access.billingInterval;
    if (price == null) return 'Not available';
    return interval == null ? price : '$price ${_billingCadence(interval)}';
  }

  Widget _billingIntervalPicker() {
    return SizedBox(
      width: double.infinity,
      child: SegmentedButton<String>(
        showSelectedIcon: false,
        segments: [
          for (final plan in _plans)
            ButtonSegment<String>(
              value: plan.billingInterval,
              label: Text(
                plan.billingInterval == yearlyBillingInterval
                    ? 'Yearly'
                    : 'Monthly',
              ),
            ),
        ],
        selected: {_billingInterval},
        onSelectionChanged: _paying
            ? null
            : (selection) => setState(() => _billingInterval = selection.first),
      ),
    );
  }

  Widget _upgradeHero() {
    final plan = _plan;
    final yearly = plan?.billingInterval == yearlyBillingInterval;
    final savings = _yearlySavingsPercent;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.upgradeCardBorder),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, AppColors.upgradeCardBackground],
        ),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadowSubtle,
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
            style: GoogleFonts.dmSans(
              fontSize: AppTextSizes.small,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Make your money make more sense.',
            style: GoogleFonts.dmSans(
              fontSize: AppTextSizes.display,
              height: 1.15,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            plan?.description ?? 'Bring deeper insights and thoughtful planning into one clear financial picture.',
            style: GoogleFonts.dmSans(
              fontSize: AppTextSizes.label,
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
              borderRadius: AppRadii.card,
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  plan?.name ?? 'Premium subscription',
                  style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w600),
                ),
                if (_plans.length > 1) ...[
                  const SizedBox(height: 12),
                  _billingIntervalPicker(),
                ],
                const SizedBox(height: 12),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 6,
                  children: [
                    Text(
                      _planPrice(plan),
                      style: ink(
                        AppTextSizes.displayLarge,
                        weight: FontWeight.w700,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text(
                        _billingCadence(_billingInterval),
                        style: muted(AppTextSizes.small),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                if (yearly && savings != null)
                  Text(
                    'Save $savings% compared with monthly.',
                    style: muted(AppTextSizes.small),
                  ),
                const SizedBox(height: 16),
                if (_loadError != null)
                  _loadFailure(_loadError!)
                else ...[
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
                            ? 'Waiting for the app store…'
                            : 'Upgrade to Premium',
                      ),
                    ),
                  ),
                  if (plan != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _subscriptionTerms(plan),
                      style: muted(AppTextSizes.small),
                    ),
                  ],
                ],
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
                        _usesNativeStore
                            ? 'Secure recurring payment through ${_storeName == storeApple ? 'the App Store' : 'Google Play'}'
                            : 'Premium checkout in this app uses the App Store or Google Play.',
                        textAlign: TextAlign.center,
                        style: muted(AppTextSizes.small),
                      ),
                    ),
                  ],
                ),
                if (_usesNativeStore) ...[
                  const SizedBox(height: 4),
                  Center(
                    child: TextButton(
                      onPressed: _restoring ? null : _restoreStorePurchases,
                      child: Text(
                        _restoring
                            ? 'Restoring purchases…'
                            : 'Restore purchases',
                      ),
                    ),
                  ),
                ],
                _legalLinks(),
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

  /// Everything the customer agrees to, in one place beside the buy button.
  String _subscriptionTerms(SubscriptionPlan plan) {
    final period = plan.billingInterval == yearlyBillingInterval
        ? 'year'
        : 'month';
    final cancelSteps = switch (_usesNativeStore ? _storeName : null) {
      storeApple => 'in your iPhone Settings > your name > Subscriptions',
      storeGoogle => 'in Google Play > Payments & subscriptions',
      _ => 'from Plan & Payments',
    };
    return '${Branding.productName} ${plan.name} costs ${_planPrice(plan)} every $period. '
        'It renews automatically until you cancel. Cancel anytime $cancelSteps.';
  }

  Widget _loadFailure(String text) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _notice(text),
      const SizedBox(height: 10),
      OutlinedButton.icon(
        onPressed: _loading ? null : _load,
        icon: const Icon(Icons.refresh, size: 18),
        label: Text(_loading ? 'Loading…' : 'Try again'),
      ),
    ],
  );

  Widget _legalLinks() {
    // Tight padding keeps both links on one line on a small phone.
    final style = TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 8),
    );
    return Center(
      child: Wrap(
        alignment: WrapAlignment.center,
        children: [
          TextButton(
            style: style,
            onPressed: () => Navigator.of(context).pushNamed('/terms'),
            child: const Text('Terms of Service'),
          ),
          TextButton(
            style: style,
            onPressed: () => Navigator.of(context).pushNamed('/privacy'),
            child: const Text('Privacy Policy'),
          ),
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
            style: GoogleFonts.dmSans(
              fontSize: AppTextSizes.small,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _plan?.name ?? 'Smarter planning, deeper financial insights.',
            style: ink(AppTextSizes.headline, weight: FontWeight.w700),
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
              _metric('Your subscription', _memberPrice(access)),
            ],
          ),
          const Divider(height: 32),
          if (cancelled)
            Row(
              children: [
                Expanded(
                  child: Text(
                    access.expiresAt == null
                        ? 'Automatic renewal is cancelled.'
                        : 'Automatic renewal is cancelled. Premium access continues until ${_formatDate(access.expiresAt!)}.',
                    style: muted(AppTextSizes.small),
                  ),
                ),
                if (access.managementUrl != null) ...[
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: _openSubscriptionManagement,
                    child: const Text('Manage in store'),
                  ),
                ],
              ],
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
                        style: ink(AppTextSizes.label, weight: FontWeight.w600),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Review or cancel automatic renewal here.',
                        style: muted(AppTextSizes.small),
                      ),
                    ],
                  ),
                ),
                if (access.managementUrl != null)
                  OutlinedButton(
                    onPressed: _openSubscriptionManagement,
                    child: const Text('Manage in store'),
                  )
                else if (access.canCancel)
                  OutlinedButton(
                    onPressed: _cancelling ? null : _confirmCancellation,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.dangerInk,
                    ),
                    child: Text(_cancelling ? 'Cancelling…' : 'Cancel renewal'),
                  ),
              ],
            ),
          if (_switchPlan case final plan?) ...[
            const Divider(height: 32),
            _planSwitch(plan),
          ],
        ],
      ),
    );
  }

  Widget _planSwitch(SubscriptionPlan plan) {
    final savings = _yearlySavingsPercent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          savings == null
              ? 'Switch to yearly'
              : 'Switch to yearly and save $savings%',
          style: ink(AppTextSizes.label, weight: FontWeight.w600),
        ),
        const SizedBox(height: 3),
        Text(
          'Pay ${_planPrice(plan)} today and yearly starts right away. '
          'The unused part of your month is added as extra time.',
          style: muted(AppTextSizes.small),
        ),
        const SizedBox(height: 12),
        ElevatedButton(
          onPressed: _loading || _paying ? null : _startPlanSwitch,
          child: Text(
            _paying ? 'Waiting for Google Play…' : 'Switch to yearly',
          ),
        ),
        const SizedBox(height: 10),
        Text(_subscriptionTerms(plan), style: muted(AppTextSizes.small)),
      ],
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
            style: GoogleFonts.dmSans(
              fontSize: AppTextSizes.small,
              letterSpacing: 1.1,
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _access?.active == true
                ? 'Your features and monthly allowances'
                : 'Your complete Premium allowance.',
            style: ink(AppTextSizes.title, weight: FontWeight.w600),
          ),
          if (_access?.active != true && _effectiveFrom.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              'Prices and limits from the plan effective ${_formatDate(_effectiveFrom)}.',
              style: muted(AppTextSizes.small),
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
                  style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w600),
                ),
              ),
              if (!_paymentsLoading && _paymentsError == null)
                Text(
                  '${_payments.length} ${_payments.length == 1 ? 'payment' : 'payments'}',
                  style: muted(AppTextSizes.small, weight: FontWeight.w600),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Your Premium payments, in one place.',
            style: muted(AppTextSizes.small),
          ),
          const SizedBox(height: 16),
          if (_paymentsLoading)
            const Center(child: CircularProgressIndicator())
          else if (_paymentsError != null)
            _notice(_paymentsError!)
          else if (_payments.isEmpty)
            Text(
              'No payment transactions found.',
              style: muted(AppTextSizes.small),
            )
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
            borderRadius: AppRadii.control,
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
                style: ink(AppTextSizes.small, weight: FontWeight.w600),
              ),
              const SizedBox(height: 3),
              Text(
                payment.id,
                overflow: TextOverflow.ellipsis,
                style: muted(AppTextSizes.small),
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
              style: ink(AppTextSizes.small, weight: FontWeight.w600),
            ),
            const SizedBox(height: 3),
            Text(_titleCase(payment.status), style: muted(AppTextSizes.small)),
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
          borderRadius: AppRadii.card,
        ),
        child: Icon(feature.icon, size: 19, color: AppColors.primary),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              feature.title,
              style: ink(AppTextSizes.label, weight: FontWeight.w600),
            ),
            const SizedBox(height: 3),
            Text(
              feature.copy,
              style: GoogleFonts.dmSans(
                fontSize: AppTextSizes.small,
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
        Text(label, style: muted(AppTextSizes.small)),
        const SizedBox(height: 4),
        Text(value, style: ink(AppTextSizes.small, weight: FontWeight.w600)),
      ],
    ),
  );

  Widget _assurance(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        const Icon(Icons.check_circle, size: 15, color: AppColors.success),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: textStyle(AppTextSizes.small, color: AppColors.bodyText),
          ),
        ),
      ],
    ),
  );

  Widget _notice(String text, {bool success = false}) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: success ? AppColors.successSoft : AppColors.dangerSoft,
      borderRadius: AppRadii.card,
      border: Border.all(
        color: success
            ? AppColors.success.withValues(alpha: 0.35)
            : AppColors.danger.withValues(alpha: 0.3),
      ),
    ),
    child: Text(
      text,
      style: textStyle(
        AppTextSizes.small,
        weight: FontWeight.w600,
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
    'Goals',
    _formatLimit(rules.maxGoals, 'active goals'),
    Icons.emoji_events_outlined,
  ),
  _PlanFeature(
    'Budgets',
    _formatLimit(rules.maxBudgets, 'budget categories'),
    Icons.savings_outlined,
  ),
  _PlanFeature(
    'AI processing credits',
    '${rules.monthlyAiCreditMicros / _aiCreditDisplayScale} shared AI credits every month for chat, image scans, manual summaries, and explanations',
    Icons.auto_awesome_outlined,
  ),
  const _PlanFeature(
    'Advanced insights & AI brief',
    'Advanced comparisons, projections, patterns, and subscription analysis, plus one automatic weekly AI brief; manual AI actions use shared credits',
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

String _billingCadence(String interval) =>
    interval == yearlyBillingInterval ? '/ year' : '/ month';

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

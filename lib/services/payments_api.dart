import 'package:flutter/foundation.dart';

import '../constants/api.dart';
import 'auth_api.dart';

const String activeSubscriptionStatus = 'active';
const String premiumPlanCode = 'premium';
const String monthlyBillingInterval = 'monthly';
const String yearlyBillingInterval = 'yearly';
const String paymentClientAndroid = 'android';
const String paymentClientIos = 'ios';
const String paymentClientWeb = 'web';
const String checkoutModeInApp = 'in_app';

String paymentClientType() {
  if (kIsWeb) return paymentClientWeb;
  if (defaultTargetPlatform == TargetPlatform.android) {
    return paymentClientAndroid;
  }
  if (defaultTargetPlatform == TargetPlatform.iOS) return paymentClientIos;
  return paymentClientWeb;
}

final ValueNotifier<AccessSnapshot?> premiumAccess =
    ValueNotifier<AccessSnapshot?>(null);
String? _premiumAccessToken;

Future<void> _publishAccess(AccessSnapshot snapshot) async {
  _premiumAccessToken = await getToken();
  premiumAccess.value = snapshot;
}

Future<AccessSnapshot?> getCachedPremiumAccess() async {
  final token = await getToken();
  return token != null && token == _premiumAccessToken
      ? premiumAccess.value
      : null;
}

void clearPremiumAccess() {
  _premiumAccessToken = null;
  premiumAccess.value = null;
}

Map<String, dynamic> _dataMap(dynamic response) {
  if (response is Map<String, dynamic>) {
    final data = response['data'];
    if (data is Map<String, dynamic>) return data;
  }
  throw const FormatException('The server returned an invalid response');
}

int? _nullableInt(dynamic value) =>
    value == null ? null : (value as num).toInt();

class SubscriptionPlanRules {
  final int? monthlyTransactions;
  final int? customCategories;
  final int systemCategories;
  final int? maxAccounts;
  final int? maxGoals;
  final int? maxBudgets;
  final int? recurringTransactions;
  final int monthlyAiInsights;
  final int monthlyAiCreditMicros;

  const SubscriptionPlanRules({
    required this.monthlyTransactions,
    required this.customCategories,
    required this.systemCategories,
    required this.maxAccounts,
    required this.maxGoals,
    required this.maxBudgets,
    required this.recurringTransactions,
    required this.monthlyAiInsights,
    required this.monthlyAiCreditMicros,
  });

  factory SubscriptionPlanRules.fromJson(Map<String, dynamic> json) =>
      SubscriptionPlanRules(
        monthlyTransactions: _nullableInt(json['monthlyTransactions']),
        customCategories: _nullableInt(json['customCategories']),
        systemCategories: (json['systemCategories'] as num?)?.toInt() ?? 0,
        maxAccounts: _nullableInt(json['maxAccounts']),
        maxGoals: _nullableInt(json['maxGoals']),
        maxBudgets: _nullableInt(json['maxBudgets']),
        recurringTransactions: _nullableInt(json['recurringTransactions']),
        monthlyAiInsights: (json['monthlyAiInsights'] as num?)?.toInt() ?? 0,
        monthlyAiCreditMicros:
            (json['monthlyAiCreditMicros'] as num?)?.toInt() ?? 0,
      );
}

class SubscriptionPlan {
  final String code;
  final String name;
  final String description;
  final int amount;
  final String currency;
  final String billingInterval;
  final bool availableForPurchase;
  final SubscriptionPlanRules rules;
  final Map<String, String?> storeProductIds;
  final String? storeProductId;
  final String checkoutMode;

  const SubscriptionPlan({
    required this.code,
    required this.name,
    required this.description,
    required this.amount,
    required this.currency,
    required this.billingInterval,
    required this.availableForPurchase,
    required this.rules,
    required this.storeProductIds,
    required this.storeProductId,
    required this.checkoutMode,
  });

  factory SubscriptionPlan.fromJson(Map<String, dynamic> json) =>
      SubscriptionPlan(
        code: json['code']?.toString() ?? '',
        name: json['name']?.toString() ?? 'Premium',
        description: json['description']?.toString() ?? '',
        amount: (json['amount'] as num?)?.toInt() ?? 0,
        currency: json['currency']?.toString() ?? 'INR',
        billingInterval:
            json['billingInterval']?.toString() ?? monthlyBillingInterval,
        availableForPurchase: json['availableForPurchase'] == true,
        storeProductIds: json['storeProductIds'] is Map<String, dynamic>
            ? (json['storeProductIds'] as Map<String, dynamic>).map(
                (key, value) => MapEntry(key, value?.toString()),
              )
            : const <String, String?>{},
        storeProductId: json['storeProductId']?.toString(),
        checkoutMode: json['checkoutMode']?.toString() ?? checkoutModeInApp,
        rules: SubscriptionPlanRules.fromJson(
          json['rules'] is Map<String, dynamic>
              ? json['rules'] as Map<String, dynamic>
              : const <String, dynamic>{},
        ),
      );
}

class SubscriptionPlanMatrix {
  final String effectiveFrom;
  final String clientType;
  final String checkoutMode;
  final String? store;
  final List<SubscriptionPlan> plans;

  const SubscriptionPlanMatrix({
    required this.effectiveFrom,
    required this.clientType,
    required this.checkoutMode,
    required this.store,
    required this.plans,
  });
}

class PremiumPayment {
  final String id;
  final int amount;
  final String currency;
  final String status;
  final String paidAt;

  const PremiumPayment({
    required this.id,
    required this.amount,
    required this.currency,
    required this.status,
    required this.paidAt,
  });

  factory PremiumPayment.fromJson(Map<String, dynamic> json) => PremiumPayment(
    id: json['id']?.toString() ?? '',
    amount: (json['amount'] as num?)?.toInt() ?? 0,
    currency: json['currency']?.toString() ?? 'INR',
    status: json['status']?.toString() ?? 'unknown',
    paidAt: json['paidAt']?.toString() ?? '',
  );
}

const Set<String> _storePaymentProblemStatuses = {
  'in_grace_period',
  'grace_period',
  'on_hold',
};

class AccessSnapshot {
  final String plan;
  final bool active;
  final String paymentEnvironment;
  final String? expiresAt;
  final String? subscriptionStatus;
  final String? subscriptionId;
  final String? billingInterval;
  final int? subscriptionAmount;
  final String? subscriptionCurrency;
  final bool canCancel;
  final String? provider;
  final String? productId;
  final String? managementUrl;
  final String storeAccountToken;
  final AccessFeatureUsage documentScans;

  const AccessSnapshot({
    required this.plan,
    required this.active,
    required this.paymentEnvironment,
    required this.expiresAt,
    required this.subscriptionStatus,
    required this.subscriptionId,
    required this.billingInterval,
    required this.subscriptionAmount,
    required this.subscriptionCurrency,
    required this.canCancel,
    required this.provider,
    required this.productId,
    required this.managementUrl,
    required this.storeAccountToken,
    required this.documentScans,
  });

  /// The store is still retrying, or has paused Premium after, a failed renewal.
  bool get hasStorePaymentProblem =>
      _storePaymentProblemStatuses.contains(subscriptionStatus);

  factory AccessSnapshot.fromJson(Map<String, dynamic> json) => AccessSnapshot(
    plan: json['plan']?.toString() ?? 'free',
    active: json['active'] == true,
    paymentEnvironment: json['paymentEnvironment'] == 'test' ? 'test' : 'live',
    expiresAt: json['expiresAt']?.toString(),
    subscriptionStatus: json['subscriptionStatus']?.toString(),
    subscriptionId: json['subscriptionId']?.toString(),
    billingInterval: json['billingInterval']?.toString(),
    subscriptionAmount: _nullableInt(json['subscriptionAmount']),
    subscriptionCurrency: json['subscriptionCurrency']?.toString(),
    canCancel: json['canCancel'] == true,
    provider: json['provider']?.toString(),
    productId: json['productId']?.toString(),
    managementUrl: json['managementUrl']?.toString(),
    storeAccountToken: json['storeAccountToken']?.toString() ?? '',
    documentScans: AccessFeatureUsage.fromJson(
      json['features'] is Map<String, dynamic> &&
              (json['features'] as Map<String, dynamic>)['documentScans']
                  is Map<String, dynamic>
          ? (json['features'] as Map<String, dynamic>)['documentScans']
                as Map<String, dynamic>
          : const <String, dynamic>{},
    ),
  );
}

class AccessFeatureUsage {
  final bool enabled;
  final double used;
  final double limit;
  final double remaining;

  const AccessFeatureUsage({
    required this.enabled,
    required this.used,
    required this.limit,
    required this.remaining,
  });

  factory AccessFeatureUsage.fromJson(Map<String, dynamic> json) =>
      AccessFeatureUsage(
        enabled: json['enabled'] == true,
        used: (json['used'] as num?)?.toDouble() ?? 0,
        limit: (json['limit'] as num?)?.toDouble() ?? 0,
        remaining: (json['remaining'] as num?)?.toDouble() ?? 0,
      );
}

Future<SubscriptionPlanMatrix> getSubscriptionPlans() async {
  final client = paymentClientType();
  final response = await apiGet(
    '${ApiConfig.apiBase}/api/v1/payments/plans?client=$client',
  );
  final data = _dataMap(response);
  final plans = data['plans'] is List
      ? (data['plans'] as List)
            .whereType<Map<String, dynamic>>()
            .map(SubscriptionPlan.fromJson)
            .toList()
      : <SubscriptionPlan>[];
  return SubscriptionPlanMatrix(
    effectiveFrom: data['effectiveFrom']?.toString() ?? '',
    clientType: data['clientType']?.toString() ?? client,
    checkoutMode: data['checkoutMode']?.toString() ?? checkoutModeInApp,
    store: data['store']?.toString(),
    plans: plans,
  );
}

Future<AccessSnapshot> getAccessSnapshot() async {
  final response = await apiGet('${ApiConfig.apiBase}/api/v1/payments/access');
  final snapshot = AccessSnapshot.fromJson(_dataMap(response));
  await _publishAccess(snapshot);
  return snapshot;
}

Future<String> startStoreCheckout({
  required String store,
  required String productId,
  required String billingInterval,
  String? replacesPurchaseToken,
}) async {
  final response = await apiPost(
    '${ApiConfig.apiBase}/api/v1/payments/store/checkout',
    {
      'store': store,
      'product_id': productId,
      'billing_interval': billingInterval,
      'replaces_purchase_token': ?replacesPurchaseToken,
    },
  );
  final accountToken = _dataMap(response)['storeAccountToken']?.toString() ?? '';
  if (accountToken.isEmpty) {
    throw const FormatException('The server returned an invalid response');
  }
  return accountToken;
}

Future<AccessSnapshot> verifyStorePurchase({
  required String store,
  required String productId,
  required String verificationData,
  String? purchaseId,
}) async {
  final response = await apiPost(
    '${ApiConfig.apiBase}/api/v1/payments/store/verify',
    {
      'store': store,
      'product_id': productId,
      'verification_data': verificationData,
      if (purchaseId != null && purchaseId.isNotEmpty)
        'purchase_id': purchaseId,
    },
  );
  final snapshot = AccessSnapshot.fromJson(_dataMap(response));
  await _publishAccess(snapshot);
  return snapshot;
}

Future<AccessSnapshot> cancelPremiumSubscription() async {
  final response = await apiPost(
    '${ApiConfig.apiBase}/api/v1/payments/premium/subscription/cancel',
    null,
  );
  final snapshot = AccessSnapshot.fromJson(_dataMap(response));
  await _publishAccess(snapshot);
  return snapshot;
}

Future<List<PremiumPayment>> getPremiumPayments() async {
  final response = await apiGet(
    '${ApiConfig.apiBase}/api/v1/payments/premium/transactions',
  );
  if (response is! Map<String, dynamic> || response['data'] is! List) {
    throw const FormatException('The server returned an invalid response');
  }
  return (response['data'] as List)
      .whereType<Map<String, dynamic>>()
      .map(PremiumPayment.fromJson)
      .toList();
}

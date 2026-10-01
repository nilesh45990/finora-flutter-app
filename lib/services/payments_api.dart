import 'package:flutter/foundation.dart';

import '../constants/api.dart';
import 'auth_api.dart';

const String premiumPlanCode = 'premium';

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

  const SubscriptionPlan({
    required this.code,
    required this.name,
    required this.description,
    required this.amount,
    required this.currency,
    required this.billingInterval,
    required this.availableForPurchase,
    required this.rules,
  });

  factory SubscriptionPlan.fromJson(Map<String, dynamic> json) =>
      SubscriptionPlan(
        code: json['code']?.toString() ?? '',
        name: json['name']?.toString() ?? 'Premium',
        description: json['description']?.toString() ?? '',
        amount: (json['amount'] as num?)?.toInt() ?? 0,
        currency: json['currency']?.toString() ?? 'INR',
        billingInterval: json['billingInterval']?.toString() ?? 'monthly',
        availableForPurchase: json['availableForPurchase'] == true,
        rules: SubscriptionPlanRules.fromJson(
          json['rules'] is Map<String, dynamic>
              ? json['rules'] as Map<String, dynamic>
              : const <String, dynamic>{},
        ),
      );
}

class SubscriptionPlanMatrix {
  final String effectiveFrom;
  final List<SubscriptionPlan> plans;

  const SubscriptionPlanMatrix({
    required this.effectiveFrom,
    required this.plans,
  });
}

class PremiumSubscription {
  final String keyId;
  final String paymentEnvironment;
  final String subscriptionId;
  final String name;
  final String description;
  final int amount;
  final String currency;
  final String period;

  const PremiumSubscription({
    required this.keyId,
    required this.paymentEnvironment,
    required this.subscriptionId,
    required this.name,
    required this.description,
    required this.amount,
    required this.currency,
    required this.period,
  });

  factory PremiumSubscription.fromJson(Map<String, dynamic> json) =>
      PremiumSubscription(
        keyId: json['keyId']?.toString() ?? '',
        paymentEnvironment: json['paymentEnvironment'] == 'test'
            ? 'test'
            : 'live',
        subscriptionId: json['subscriptionId']?.toString() ?? '',
        name: json['name']?.toString() ?? 'Finora Premium',
        description: json['description']?.toString() ?? '',
        amount: (json['amount'] as num?)?.toInt() ?? 0,
        currency: json['currency']?.toString() ?? 'INR',
        period: json['period']?.toString() ?? 'monthly',
      );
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

class AccessSnapshot {
  final String plan;
  final bool active;
  final String paymentEnvironment;
  final String? expiresAt;
  final String? subscriptionStatus;
  final String? subscriptionId;
  final bool canCancel;
  final AccessFeatureUsage documentScans;

  const AccessSnapshot({
    required this.plan,
    required this.active,
    required this.paymentEnvironment,
    required this.expiresAt,
    required this.subscriptionStatus,
    required this.subscriptionId,
    required this.canCancel,
    required this.documentScans,
  });

  factory AccessSnapshot.fromJson(Map<String, dynamic> json) => AccessSnapshot(
    plan: json['plan']?.toString() ?? 'free',
    active: json['active'] == true,
    paymentEnvironment: json['paymentEnvironment'] == 'test' ? 'test' : 'live',
    expiresAt: json['expiresAt']?.toString(),
    subscriptionStatus: json['subscriptionStatus']?.toString(),
    subscriptionId: json['subscriptionId']?.toString(),
    canCancel: json['canCancel'] == true,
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
  final response = await apiGet('${ApiConfig.apiBase}/api/v1/payments/plans');
  final data = _dataMap(response);
  final plans = data['plans'] is List
      ? (data['plans'] as List)
            .whereType<Map<String, dynamic>>()
            .map(SubscriptionPlan.fromJson)
            .toList()
      : <SubscriptionPlan>[];
  return SubscriptionPlanMatrix(
    effectiveFrom: data['effectiveFrom']?.toString() ?? '',
    plans: plans,
  );
}

Future<AccessSnapshot> getAccessSnapshot() async {
  final response = await apiGet('${ApiConfig.apiBase}/api/v1/payments/access');
  final snapshot = AccessSnapshot.fromJson(_dataMap(response));
  await _publishAccess(snapshot);
  return snapshot;
}

Future<PremiumSubscription> createPremiumSubscription() async {
  final response = await apiPost(
    '${ApiConfig.apiBase}/api/v1/payments/premium/subscription',
    null,
  );
  return PremiumSubscription.fromJson(_dataMap(response));
}

Future<AccessSnapshot> verifyPremiumSubscription({
  required String subscriptionId,
  required String paymentId,
  required String signature,
}) async {
  final response = await apiPost(
    '${ApiConfig.apiBase}/api/v1/payments/premium/verify',
    {
      'razorpay_subscription_id': subscriptionId,
      'razorpay_payment_id': paymentId,
      'razorpay_signature': signature,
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

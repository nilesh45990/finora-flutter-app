import 'dart:math' as math;

import 'package:intl/intl.dart';

import '../constants/api.dart';
import '../offline/local_reports.dart';
import '../offline/offline_store.dart';
import '../offline/planning_sync.dart';
import '../state/period.dart';
import '../utils/coercion.dart';
import '../utils/number_parsers.dart';
import 'auth_api.dart';

class RecurringTemplateDetail {
  final int recurringFrequencyId;
  final int intervalCount;
  final String startDate;
  final String? endDate;
  final String createMode;
  final bool reminderEnabled;

  const RecurringTemplateDetail({
    required this.recurringFrequencyId,
    required this.intervalCount,
    required this.startDate,
    this.endDate,
    required this.createMode,
    required this.reminderEnabled,
  });

  factory RecurringTemplateDetail.fromJson(Map<String, dynamic> json) {
    int intValue(dynamic value, int fallback) => value is num
        ? value.toInt()
        : int.tryParse('${value ?? ''}') ?? fallback;
    return RecurringTemplateDetail(
      recurringFrequencyId: intValue(json['recurring_frequency_id'], 3),
      intervalCount: intValue(json['interval_count'], 1),
      startDate: '${json['start_date'] ?? ''}',
      endDate: json['end_date']?.toString(),
      createMode: '${json['create_mode'] ?? 'AUTO_CREATE'}',
      reminderEnabled: parseOptionalBool(json['reminder_enabled']) == true,
    );
  }
}

/// Transaction detail returned by GET /api/v1/transactions/:id.
class TransactionDetail {
  final String id;
  final double amount;
  final String type;
  final String account;
  final String? sourceAccountId;
  final String? destinationId;
  final String? destinationType;
  final String? categoryId;
  final String category;
  final String note;
  final String? description;
  final int date;
  final String createdAt;
  final String updatedAt;
  final String? toAccount;
  final String? toAccountType;
  final String? paymentMethodId;
  final bool isRecurring;
  final bool excludeFromBudget;
  final RecurringTemplateDetail? recurringTemplate;

  /// Kept on this device, outside balances and sync, until it has an account.
  final bool isHeld;

  const TransactionDetail({
    required this.id,
    required this.amount,
    required this.type,
    required this.account,
    this.sourceAccountId,
    this.destinationId,
    this.destinationType,
    this.categoryId,
    required this.category,
    required this.note,
    this.description,
    required this.date,
    required this.createdAt,
    required this.updatedAt,
    this.toAccount,
    this.toAccountType,
    this.paymentMethodId,
    this.isRecurring = false,
    this.excludeFromBudget = false,
    this.recurringTemplate,
    this.isHeld = false,
  });

  factory TransactionDetail.fromJson(Map<String, dynamic> json) {
    return TransactionDetail(
      id: '${json['id'] ?? ''}',
      amount: _num(json['amount']),
      type: json['type']?.toString() ?? 'expense',
      account: json['account']?.toString() ?? '',
      sourceAccountId: json['source_account_id']?.toString(),
      destinationId: json['destination_id']?.toString(),
      destinationType: json['destination_type']?.toString(),
      categoryId: json['category_id']?.toString(),
      category: json['category']?.toString() ?? '',
      note: json['note']?.toString() ?? '',
      description: json['description']?.toString(),
      date: json['date'] is num
          ? (json['date'] as num).toInt()
          : int.tryParse('${json['date'] ?? ''}') ?? 0,
      createdAt: json['created_at']?.toString() ?? '',
      updatedAt: json['updated_at']?.toString() ?? '',
      toAccount: json['to_account']?.toString(),
      toAccountType: json['to_account_type']?.toString(),
      paymentMethodId: json['payment_method_id']?.toString(),
      isRecurring:
          parseOptionalBool(json['is_recurring']) == true ||
          json['recurring_template_id'] != null,
      excludeFromBudget: parseOptionalBool(json['exclude_from_budget']) == true,
      recurringTemplate: json['recurring_template'] is Map<String, dynamic>
          ? RecurringTemplateDetail.fromJson(
              json['recurring_template'] as Map<String, dynamic>,
            )
          : null,
      isHeld: json[heldTransactionKey] == true,
    );
  }
}

/// Port of finora-web/src/api/dashboard.ts (+ transactions/budgets/goals
/// shapes used by Dashboard.tsx). All responses are unwrapped from `{data}`
/// and coerced defensively, mirroring the web client.

/// Query string for the global period (mirrors `periodParams` in web).
String _pq(PeriodSelection period) =>
    Uri(queryParameters: {...period.toQuery()}).query;

double _num(dynamic value) => parseDouble(value);

dynamic _unwrap(dynamic body) => unwrapApiData(body);

List<dynamic> _asList(dynamic value) =>
    coerceList(value, collectionKeys: const ['items', 'categories', 'results']);

// ---------------------------------------------------------------------------
// Formatting (mirrors formatters in Dashboard.tsx)
// ---------------------------------------------------------------------------

final NumberFormat _inr = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);

String formatCurrency(dynamic value) {
  if (value == null) return '—';
  final n = value is num ? value.toDouble() : double.tryParse('$value');
  if (n == null || n.isNaN) return '—';
  return _inr.format(n);
}

String formatPercent(double? value) {
  if (value == null || value.isNaN) return '—';
  return '${value.toStringAsFixed(1)}%';
}

String formatSignedPercent(double? value) {
  if (value == null || value.isNaN) return '—';
  final sign = value > 0 ? '+' : '';
  return '$sign${value.toStringAsFixed(1)}%';
}

String formatChangeLabel(double? delta, String label) {
  if (delta == null || delta.isNaN) return '— $label';
  return '${formatSignedPercent(delta)} $label';
}

final DateFormat _shortDate = DateFormat('dd MMM');
final DateFormat _dateTime = DateFormat('dd MMM, HH:mm');

String formatShortDate(String? value) {
  if (value == null || value.isEmpty) return '—';
  final date = DateTime.tryParse(value);
  if (date == null) return value;
  return _shortDate.format(date);
}

String formatDateTime(String? value) {
  if (value == null || value.isEmpty) return '—';
  final date = DateTime.tryParse(value);
  if (date == null) return value;
  // Server timestamps arrive in UTC; show them in the user's local time.
  return _dateTime.format(date.isUtc ? date.toLocal() : date);
}

final DateFormat _monthLabel = DateFormat('MMM yy');

/// Label for one chart point: a month for monthly buckets, otherwise a day.
String formatChartPointDate(String? value, {required bool monthly}) {
  if (!monthly) return formatShortDate(value);
  if (value == null || value.isEmpty) return '—';
  final date = DateTime.tryParse(value);
  if (date == null) return value;
  return _monthLabel.format(date);
}

String formatChartRange(String? start, String? end) {
  if (start == null || end == null || start.isEmpty || end.isEmpty) return '';
  final s = DateTime.tryParse(start);
  final e = DateTime.tryParse(end);
  if (s == null || e == null) return '';
  final fmt = DateFormat('d MMM y');
  return '${fmt.format(s)} – ${fmt.format(e)}';
}

String formatAxisValue(double v) {
  if (v >= 10000) return '₹${(v / 1000).round()}k';
  return '₹${v.round()}';
}

String formatBillDueLabel(int daysUntilDue) {
  if (daysUntilDue < 0) {
    final overdueDays = daysUntilDue.abs();
    return '$overdueDays day${overdueDays == 1 ? '' : 's'} overdue';
  }
  if (daysUntilDue == 0) return 'Due today';
  if (daysUntilDue == 1) return 'Due tomorrow';
  return 'Due in $daysUntilDue days';
}

String previousMonthLabel(String month) {
  final parts = month.split('-');
  if (parts.length != 2) return '';
  final year = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (year == null || m == null) return '';
  // DateTime normalizes month 0 -> December of the previous year.
  return DateFormat('MMM y').format(DateTime(year, m - 1));
}

// ---------------------------------------------------------------------------
// Models
// ---------------------------------------------------------------------------

class DashboardMetric {
  final double value;
  final double previousValue;
  final double? changePercent;

  const DashboardMetric({
    required this.value,
    required this.previousValue,
    required this.changePercent,
  });

  factory DashboardMetric.fromJson(Map<String, dynamic> json) {
    final rawChange = json['changePercent'] ?? json['change_percent'];
    return DashboardMetric(
      value: _num(json['value']),
      previousValue: _num(json['previousValue'] ?? json['previous_value']),
      changePercent: rawChange == null ? null : _num(rawChange),
    );
  }
}

class DashboardSummary {
  final DashboardMetric totalBalance;
  final double openingBalance;
  final DashboardMetric totalIncome;
  final DashboardMetric totalExpenses;
  final DashboardMetric accountOutflow;
  final DashboardMetric cashSpending;
  final DashboardMetric creditSpending;
  final DashboardMetric debtPayments;
  final DashboardMetric otherOutflow;
  final DashboardMetric internalTransfers;
  final DashboardMetric netCashFlow;
  final DashboardMetric cashRetentionRate;
  final DashboardMetric totalSavings;
  final DashboardMetric totalLiabilities;
  final DashboardMetric savingsRate;
  final SafeToSpend? safeToSpend;

  const DashboardSummary({
    required this.totalBalance,
    required this.openingBalance,
    required this.totalIncome,
    required this.totalExpenses,
    required this.accountOutflow,
    required this.cashSpending,
    required this.creditSpending,
    required this.debtPayments,
    required this.otherOutflow,
    required this.internalTransfers,
    required this.netCashFlow,
    required this.cashRetentionRate,
    required this.totalSavings,
    required this.totalLiabilities,
    required this.savingsRate,
    required this.safeToSpend,
  });

  factory DashboardSummary.fromJson(Map<String, dynamic> json) {
    DashboardMetric metric(String camel, String snake) {
      final raw = json[camel] ?? json[snake];
      if (raw is Map<String, dynamic>) return DashboardMetric.fromJson(raw);
      return const DashboardMetric(
        value: 0,
        previousValue: 0,
        changePercent: null,
      );
    }

    final totalBalance = metric('totalBalance', 'total_balance');
    final rawOpeningBalance = json['openingBalance'] ?? json['opening_balance'];

    return DashboardSummary(
      totalBalance: totalBalance,
      openingBalance: rawOpeningBalance == null
          ? totalBalance.previousValue
          : _num(rawOpeningBalance),
      totalIncome: metric('totalIncome', 'total_income'),
      totalExpenses: metric('totalExpenses', 'total_expenses'),
      accountOutflow: metric('accountOutflow', 'account_outflow'),
      cashSpending: metric('cashSpending', 'cash_spending'),
      creditSpending: metric('creditSpending', 'credit_spending'),
      debtPayments: metric('debtPayments', 'debt_payments'),
      otherOutflow: metric('otherOutflow', 'other_outflow'),
      internalTransfers: metric('internalTransfers', 'internal_transfers'),
      netCashFlow: metric('netCashFlow', 'net_cash_flow'),
      cashRetentionRate: metric('cashRetentionRate', 'cash_retention_rate'),
      totalSavings: metric('totalSavings', 'total_savings'),
      totalLiabilities: metric('totalLiabilities', 'total_liabilities'),
      savingsRate: metric('savingsRate', 'savings_rate'),
      safeToSpend: json['safeToSpend'] is Map<String, dynamic>
          ? SafeToSpend.fromJson(json['safeToSpend'] as Map<String, dynamic>)
          : json['safe_to_spend'] is Map<String, dynamic>
          ? SafeToSpend.fromJson(json['safe_to_spend'] as Map<String, dynamic>)
          : null,
    );
  }
}

class SafeToSpend {
  final double amount;
  final double shortfall;
  final double availableBalance;
  final double upcomingCommitments;
  final double budgetReserve;
  final String asOfDate;
  final String horizonDate;
  final String? nextIncomeDate;
  final String basis;
  final int daysCovered;

  const SafeToSpend({
    required this.amount,
    required this.shortfall,
    required this.availableBalance,
    required this.upcomingCommitments,
    required this.budgetReserve,
    required this.asOfDate,
    required this.horizonDate,
    required this.nextIncomeDate,
    required this.basis,
    required this.daysCovered,
  });

  factory SafeToSpend.fromJson(Map<String, dynamic> json) {
    final rawDaysCovered = json['daysCovered'] ?? json['days_covered'];
    return SafeToSpend(
      amount: _num(json['amount']),
      shortfall: _num(json['shortfall']),
      availableBalance: _num(
        json['availableBalance'] ?? json['available_balance'],
      ),
      upcomingCommitments: _num(
        json['upcomingCommitments'] ?? json['upcoming_commitments'],
      ),
      budgetReserve: _num(json['budgetReserve'] ?? json['budget_reserve']),
      asOfDate: '${json['asOfDate'] ?? json['as_of_date'] ?? ''}',
      horizonDate: '${json['horizonDate'] ?? json['horizon_date'] ?? ''}',
      nextIncomeDate: (json['nextIncomeDate'] ?? json['next_income_date'])
          ?.toString(),
      basis: '${json['basis'] ?? 'month_end'}',
      daysCovered: rawDaysCovered is num
          ? rawDaysCovered.toInt()
          : int.tryParse('${rawDaysCovered ?? ''}') ?? 0,
    );
  }
}

class ExpenseOverviewPoint {
  final String date;
  final double income;
  final double expenses;

  const ExpenseOverviewPoint({
    required this.date,
    required this.income,
    required this.expenses,
  });

  factory ExpenseOverviewPoint.fromJson(Map<String, dynamic> json) {
    return ExpenseOverviewPoint(
      date: json['date']?.toString() ?? '',
      income: _num(json['income']),
      expenses: _num(json['expenses']),
    );
  }
}

class ExpenseOverview {
  final String start;
  final String end;
  final List<ExpenseOverviewPoint> points;

  /// Server bucket size: `day`, `week` or `month`.
  final String bucket;

  const ExpenseOverview({
    required this.start,
    required this.end,
    required this.points,
    this.bucket = 'day',
  });

  bool get isMonthly => bucket == 'month';
}

class CategoryItem {
  final String id;
  final String name;
  final double amount;
  final double percentage;
  final int colorValue;
  final String? icon;

  const CategoryItem({
    required this.id,
    required this.name,
    required this.amount,
    required this.percentage,
    required this.colorValue,
    this.icon,
  });
}

const List<int> defaultCategoryColors = [
  0xFF6C5CE7,
  0xFFEF4444,
  0xFFF59E0B,
  0xFF22C55E,
  0xFFEC4899,
  0xFF8A8FA3,
];

int _parseColor(String? raw, int fallback) {
  if (raw == null || raw.isEmpty) return fallback;
  var hex = raw.trim().replaceFirst('#', '');
  if (hex.length == 6) hex = 'FF$hex';
  if (hex.length != 8) return fallback;
  return int.tryParse(hex, radix: 16) ?? fallback;
}

class CategoryData {
  final double total;
  final List<CategoryItem> items;

  const CategoryData({required this.total, required this.items});
}

class InsightItem {
  final String id;
  final String type;
  final String ruleVersion;
  final String tone; // red | green | blue
  final String title;
  final String message;
  final String? action;
  final InsightAccess access;
  final List<InsightMetric> metrics;
  final List<InsightChartDatum> chart;
  final InsightPremiumDetails? premiumDetails;
  final bool isRead;

  const InsightItem({
    required this.id,
    required this.type,
    required this.ruleVersion,
    required this.tone,
    required this.title,
    required this.message,
    this.action,
    this.access = const InsightAccess(),
    this.metrics = const [],
    this.chart = const [],
    this.premiumDetails,
    this.isRead = false,
  });

  factory InsightItem.fromJson(Map<String, dynamic> json) {
    final rawTone = json['tone']?.toString() ?? '';
    final tone = (rawTone == 'critical' || rawTone == 'warning')
        ? 'red'
        : rawTone == 'positive'
        ? 'green'
        : 'blue';
    return InsightItem(
      id: json['id']?.toString() ?? '',
      type: json['type']?.toString() ?? 'cash_flow',
      ruleVersion: json['ruleVersion']?.toString() ?? 'legacy-v0',
      tone: tone,
      title: json['title']?.toString() ?? '',
      message:
          json['explanation']?.toString() ?? json['message']?.toString() ?? '',
      action: json['action']?.toString(),
      access: json['access'] is Map<String, dynamic>
          ? InsightAccess.fromJson(json['access'] as Map<String, dynamic>)
          : const InsightAccess(),
      metrics: _asList(json['metrics'])
          .whereType<Map<String, dynamic>>()
          .map(InsightMetric.fromJson)
          .toList(),
      chart: _asList(json['chart'])
          .whereType<Map<String, dynamic>>()
          .map(InsightChartDatum.fromJson)
          .toList(),
      premiumDetails: json['premiumDetails'] is Map<String, dynamic>
          ? InsightPremiumDetails.fromJson(
              json['premiumDetails'] as Map<String, dynamic>,
            )
          : null,
      isRead: json['isRead'] == true,
    );
  }

  InsightItem copyWith({bool? isRead}) => InsightItem(
    id: id,
    type: type,
    ruleVersion: ruleVersion,
    tone: tone,
    title: title,
    message: message,
    action: action,
    access: access,
    metrics: metrics,
    chart: chart,
    premiumDetails: premiumDetails,
    isRead: isRead ?? this.isRead,
  );
}

// Where each insight's next step can actually be taken.
const Map<String, String> _insightActionRoutes = {
  'cash_flow': '/transactions',
  'spending_pace': '/transactions',
  'weekend_spike': '/transactions',
  'category_overspend': '/categories',
  'category_change': '/categories',
  'budget_risk': '/budget',
  'burn_rate_runway': '/budget',
  'subscription_audit': '/recurring-payments',
  'upcoming_bills': '/recurring-payments',
};

/// Screen for an insight's action; locked or unknown insights open Insights.
String insightActionRoute(InsightItem insight) => insight.access.locked
    ? '/insights'
    : _insightActionRoutes[insight.type] ?? '/insights';

class InsightAccess {
  final String tier;
  final bool locked;
  final List<String> lockedFields;
  final String? upgradePath;

  const InsightAccess({
    this.tier = 'free',
    this.locked = false,
    this.lockedFields = const [],
    this.upgradePath,
  });

  factory InsightAccess.fromJson(Map<String, dynamic> json) => InsightAccess(
    tier: json['tier']?.toString() ?? 'free',
    locked: json['locked'] == true,
    lockedFields: _asList(json['lockedFields'])
        .map((value) => value.toString())
        .toList(),
    upgradePath: json['upgradePath']?.toString(),
  );
}

class InsightMetric {
  final String label;
  final double value;
  final String format;

  const InsightMetric({
    required this.label,
    required this.value,
    required this.format,
  });

  factory InsightMetric.fromJson(Map<String, dynamic> json) => InsightMetric(
    label: json['label']?.toString() ?? '',
    value: _num(json['value']),
    format: json['format']?.toString() ?? 'count',
  );
}

class InsightChartDatum {
  final String label;
  final double value;

  const InsightChartDatum({required this.label, required this.value});

  factory InsightChartDatum.fromJson(Map<String, dynamic> json) =>
      InsightChartDatum(
        label: json['label']?.toString() ?? '',
        value: _num(json['value']),
      );
}

class InsightPriceHike {
  final String name;
  final double previousAmount;
  final double currentAmount;

  const InsightPriceHike({
    required this.name,
    required this.previousAmount,
    required this.currentAmount,
  });

  factory InsightPriceHike.fromJson(Map<String, dynamic> json) =>
      InsightPriceHike(
        name: json['name']?.toString() ?? '',
        previousAmount: _num(json['previousAmount']),
        currentAmount: _num(json['currentAmount']),
      );
}

class InsightSuggestedGoal {
  final String name;
  final double amount;

  const InsightSuggestedGoal({required this.name, required this.amount});

  factory InsightSuggestedGoal.fromJson(Map<String, dynamic> json) =>
      InsightSuggestedGoal(
        name: json['name']?.toString() ?? '',
        amount: _num(json['amount']),
      );
}

class InsightPremiumDetails {
  final String? projectedExhaustionDate;
  final double? recommendedDailyLimit;
  final List<InsightPriceHike> priceHikes;
  final InsightSuggestedGoal? suggestedGoal;
  final String? advice;

  const InsightPremiumDetails({
    this.projectedExhaustionDate,
    this.recommendedDailyLimit,
    this.priceHikes = const [],
    this.suggestedGoal,
    this.advice,
  });

  factory InsightPremiumDetails.fromJson(Map<String, dynamic> json) {
    final dailyLimit = json['recommendedDailyLimit'];
    return InsightPremiumDetails(
      projectedExhaustionDate: json['projectedExhaustionDate']?.toString(),
      recommendedDailyLimit: dailyLimit == null ? null : _num(dailyLimit),
      priceHikes: _asList(json['priceHikes'])
          .whereType<Map<String, dynamic>>()
          .map(InsightPriceHike.fromJson)
          .toList(),
      suggestedGoal: json['suggestedGoal'] is Map<String, dynamic>
          ? InsightSuggestedGoal.fromJson(
              json['suggestedGoal'] as Map<String, dynamic>,
            )
          : null,
      advice: json['advice']?.toString(),
    );
  }
}

class InsightFeedPage {
  final List<InsightItem> items;
  final int total;
  final bool hasMore;
  final String disclaimer;
  final String disclaimerVersion;

  const InsightFeedPage({
    required this.items,
    required this.total,
    required this.hasMore,
    required this.disclaimer,
    required this.disclaimerVersion,
  });
}

class AiInsightNarrative {
  final int id;
  final String kind;
  final List<String> sourceInsightIds;
  final String headline;
  final String summary;
  final List<String> actions;
  final String disclaimer;
  final String disclaimerVersion;
  final String generatedAt;

  const AiInsightNarrative({
    required this.id,
    required this.kind,
    required this.sourceInsightIds,
    required this.headline,
    required this.summary,
    required this.actions,
    required this.disclaimer,
    required this.disclaimerVersion,
    required this.generatedAt,
  });

  factory AiInsightNarrative.fromJson(Map<String, dynamic> json) =>
      AiInsightNarrative(
        id: (json['id'] as num?)?.toInt() ?? 0,
        kind: json['kind']?.toString() ?? '',
        sourceInsightIds: _asList(json['sourceInsightIds'])
            .map((value) => '$value')
            .toList(),
        headline: json['headline']?.toString() ?? '',
        summary: json['summary']?.toString() ?? '',
        actions: _asList(json['actions']).map((value) => '$value').toList(),
        disclaimer: json['disclaimer']?.toString() ?? '',
        disclaimerVersion: json['disclaimerVersion']?.toString() ?? '',
        generatedAt: json['generatedAt']?.toString() ?? '',
      );
}

/// Sent by the server in place of a category name when none is set.
const _missingCategoryName = 'N/A';

class TxnItem {
  final String id;
  final String type; // income | expense | transfer
  final double amount;
  final String title;
  final String date;
  final String sourceAccountName;
  final String sourceAccountId;
  final String destinationName;
  final String destinationId;
  final String destinationType;
  final String categoryName;
  final bool isRecurring;

  /// Kept on this device, outside balances and sync, until it has an account.
  final bool isHeld;

  bool get needsCategory => type != 'transfer' && categoryName.isEmpty;

  const TxnItem({
    required this.id,
    required this.type,
    required this.amount,
    required this.title,
    required this.date,
    this.sourceAccountName = '',
    this.sourceAccountId = '',
    this.destinationName = '',
    this.destinationId = '',
    this.destinationType = '',
    this.categoryName = '',
    this.isRecurring = false,
    this.isHeld = false,
  });

  factory TxnItem.fromJson(Map<String, dynamic> json) {
    final type = json['type']?.toString() ?? 'expense';
    final note = json['note']?.toString().trim() ?? '';
    final description = json['description']?.toString().trim() ?? '';
    final rawCategory = json['category'];
    final savedCategory =
        (json['category_name'] ??
                (rawCategory is Map ? rawCategory['name'] : rawCategory) ??
                '')
            .toString()
            .trim();
    final category = savedCategory == _missingCategoryName ? '' : savedCategory;
    final label = type == 'income'
        ? 'Income'
        : type == 'expense'
        ? 'Expense'
        : 'Transfer';
    final rawDate = json['date'];
    String dateStr = rawDate?.toString() ?? '';
    if (dateStr.isNotEmpty) {
      final ts = int.tryParse(dateStr);
      if (ts != null) {
        dateStr = DateTime.fromMillisecondsSinceEpoch(ts).toIso8601String();
      }
    }
    return TxnItem(
      id: '${json['id'] ?? ''}',
      type: type,
      amount: _num(json['amount']),
      title: note.isNotEmpty
          ? note
          : description.isNotEmpty
          ? description
          : category.isNotEmpty
          ? category
          : label,
      date: dateStr,
      sourceAccountName: (json['source_account_name'] ?? json['account'] ?? '')
          .toString(),
      sourceAccountId:
          (json['source_account_id'] ?? json['from_account_id'] ?? '')
              .toString(),
      destinationName: (json['destination_name'] ?? json['to_account'] ?? '')
          .toString(),
      destinationId: (json['destination_id'] ?? '').toString(),
      destinationType: (json['destination_type'] ?? '').toString(),
      categoryName: category,
      isRecurring:
          parseOptionalBool(json['is_recurring']) == true ||
          json['recurring_template_id'] != null,
      isHeld: json[heldTransactionKey] == true,
    );
  }
}

class RecurringPaymentItem {
  final String id;
  final String name;
  final double amount;
  final String dueDate;
  final int daysUntilDue;
  final String category;
  final String? categoryIcon;
  final String? categoryColor;
  final String createMode;
  final bool reminderEnabled;
  final String paymentKind;
  final String? lenderName;
  final double? outstandingBalance;
  final int? remainingInstallments;
  final int sourceAccountId;
  final int? categoryId;
  final int? paymentMethodId;
  final int? destinationId;
  final String? destinationType;
  final String transactionType;
  final String? description;
  final String? note;

  const RecurringPaymentItem({
    required this.id,
    required this.name,
    required this.amount,
    required this.dueDate,
    required this.daysUntilDue,
    required this.category,
    this.categoryIcon,
    this.categoryColor,
    required this.createMode,
    required this.reminderEnabled,
    required this.paymentKind,
    this.lenderName,
    this.outstandingBalance,
    this.remainingInstallments,
    required this.sourceAccountId,
    this.categoryId,
    this.paymentMethodId,
    this.destinationId,
    this.destinationType,
    required this.transactionType,
    this.description,
    this.note,
  });

  factory RecurringPaymentItem.fromJson(Map<String, dynamic> json) {
    final days = json['daysUntilDue'] ?? json['days_until_due'] ?? 0;
    final remaining =
        json['remainingInstallments'] ?? json['remaining_installments'];
    int? intValue(dynamic value) => value == null
        ? null
        : value is num
        ? value.toInt()
        : int.tryParse('$value');
    return RecurringPaymentItem(
      id: '${json['id'] ?? ''}',
      name: json['name']?.toString() ?? '',
      amount: _num(json['amount']),
      dueDate:
          json['dueDate']?.toString() ?? json['due_date']?.toString() ?? '',
      daysUntilDue: days is num ? days.toInt() : int.tryParse('$days') ?? 0,
      category: json['category']?.toString() ?? '',
      categoryIcon:
          json['categoryIcon']?.toString() ?? json['category_icon']?.toString(),
      categoryColor:
          json['categoryColor']?.toString() ??
          json['category_color']?.toString(),
      createMode:
          json['createMode']?.toString() ??
          json['create_mode']?.toString() ??
          'AUTO_CREATE',
      reminderEnabled:
          json['reminderEnabled'] == true ||
          json['reminder_enabled'] == true ||
          json['reminder_enabled'] == 1,
      paymentKind:
          json['paymentKind']?.toString() ??
          json['payment_kind']?.toString() ??
          'RECURRING_PAYMENT',
      lenderName:
          json['lenderName']?.toString() ?? json['lender_name']?.toString(),
      outstandingBalance:
          json['outstandingBalance'] == null &&
              json['outstanding_balance'] == null
          ? null
          : _num(json['outstandingBalance'] ?? json['outstanding_balance']),
      remainingInstallments: remaining == null
          ? null
          : remaining is num
          ? remaining.toInt()
          : int.tryParse('$remaining'),
      sourceAccountId:
          intValue(json['sourceAccountId'] ?? json['source_account_id']) ?? 0,
      categoryId: intValue(json['categoryId'] ?? json['category_id']),
      paymentMethodId: intValue(
        json['paymentMethodId'] ?? json['payment_method_id'],
      ),
      destinationId: intValue(json['destinationId'] ?? json['destination_id']),
      destinationType:
          json['destinationType']?.toString() ??
          json['destination_type']?.toString(),
      transactionType:
          json['transactionType']?.toString() ??
          json['transaction_type']?.toString() ??
          'expense',
      description: json['description']?.toString(),
      note: json['note']?.toString(),
    );
  }
}

class UpcomingPaymentsSummary {
  final String asOfDate;
  final String? windowStart;
  final String? windowEnd;
  final int totalCount;
  final double totalAmount;
  final int overdueCount;
  final double overdueAmount;
  final int dueTodayCount;
  final double dueTodayAmount;
  final int upcomingCount;
  final double upcomingAmount;

  const UpcomingPaymentsSummary({
    required this.asOfDate,
    this.windowStart,
    this.windowEnd,
    required this.totalCount,
    required this.totalAmount,
    required this.overdueCount,
    required this.overdueAmount,
    required this.dueTodayCount,
    required this.dueTodayAmount,
    required this.upcomingCount,
    required this.upcomingAmount,
  });

  factory UpcomingPaymentsSummary.fromJson(Map<String, dynamic> json) {
    int count(String camel, String snake) {
      final value = json[camel] ?? json[snake];
      return value is num ? value.toInt() : int.tryParse('$value') ?? 0;
    }

    return UpcomingPaymentsSummary(
      asOfDate: (json['asOfDate'] ?? json['as_of_date'] ?? '').toString(),
      windowStart: (json['windowStart'] ?? json['window_start'])?.toString(),
      windowEnd: (json['windowEnd'] ?? json['window_end'])?.toString(),
      totalCount: count('totalCount', 'total_count'),
      totalAmount: _num(json['totalAmount'] ?? json['total_amount']),
      overdueCount: count('overdueCount', 'overdue_count'),
      overdueAmount: _num(json['overdueAmount'] ?? json['overdue_amount']),
      dueTodayCount: count('dueTodayCount', 'due_today_count'),
      dueTodayAmount: _num(json['dueTodayAmount'] ?? json['due_today_amount']),
      upcomingCount: count('upcomingCount', 'upcoming_count'),
      upcomingAmount: _num(json['upcomingAmount'] ?? json['upcoming_amount']),
    );
  }
}

class RecurringScheduleItem {
  final String id;
  final int sourceAccountId;
  final String sourceAccountName;
  final int? categoryId;
  final String categoryName;
  final String? categoryIcon;
  final String type;
  final double amount;
  final int? paymentMethodId;
  final int? destinationId;
  final String? destinationType;
  final String? description;
  final String? note;
  final int recurringFrequencyId;
  final int intervalCount;
  final String startDate;
  final String? endDate;
  final String nextRunDate;
  final String createMode;
  final String status;
  final bool isDebtCommitment;

  const RecurringScheduleItem({
    required this.id,
    required this.sourceAccountId,
    required this.sourceAccountName,
    this.categoryId,
    required this.categoryName,
    this.categoryIcon,
    required this.type,
    required this.amount,
    this.paymentMethodId,
    this.destinationId,
    this.destinationType,
    this.description,
    this.note,
    required this.recurringFrequencyId,
    required this.intervalCount,
    required this.startDate,
    this.endDate,
    required this.nextRunDate,
    required this.createMode,
    required this.status,
    required this.isDebtCommitment,
  });

  factory RecurringScheduleItem.fromJson(Map<String, dynamic> json) {
    int? intValue(dynamic value) => value == null
        ? null
        : value is num
        ? value.toInt()
        : int.tryParse('$value');
    return RecurringScheduleItem(
      id: '${json['id'] ?? ''}',
      sourceAccountId:
          intValue(json['sourceAccountId'] ?? json['source_account_id']) ?? 0,
      sourceAccountName:
          '${json['sourceAccountName'] ?? json['source_account_name'] ?? ''}',
      categoryId: intValue(json['categoryId'] ?? json['category_id']),
      categoryName:
          '${json['categoryName'] ?? json['category_name'] ?? 'Uncategorized'}',
      categoryIcon:
          json['categoryIcon']?.toString() ?? json['category_icon']?.toString(),
      type: '${json['type'] ?? 'expense'}',
      amount: _num(json['amount']),
      paymentMethodId: intValue(
        json['paymentMethodId'] ?? json['payment_method_id'],
      ),
      destinationId: intValue(json['destinationId'] ?? json['destination_id']),
      destinationType:
          json['destinationType']?.toString() ??
          json['destination_type']?.toString(),
      description: json['description']?.toString(),
      note: json['note']?.toString(),
      recurringFrequencyId:
          intValue(
            json['recurringFrequencyId'] ?? json['recurring_frequency_id'],
          ) ??
          3,
      intervalCount:
          intValue(json['intervalCount'] ?? json['interval_count']) ?? 1,
      startDate: '${json['startDate'] ?? json['start_date'] ?? ''}',
      endDate: (json['endDate'] ?? json['end_date'])?.toString(),
      nextRunDate: '${json['nextRunDate'] ?? json['next_run_date'] ?? ''}',
      createMode:
          '${json['createMode'] ?? json['create_mode'] ?? 'AUTO_CREATE'}',
      status: '${json['status'] ?? 'ACTIVE'}',
      isDebtCommitment:
          json['isDebtCommitment'] == true ||
          json['is_debt_commitment'] == true,
    );
  }
}

class BudgetRow {
  final String id;
  final String name;
  final String budgetType;
  final String categoryId;
  final String categoryName;
  final String period;
  final double used;
  final double actual;
  final double excluded;
  final double limit;
  final double progress;
  final double remaining;
  final int daysRemaining;
  final double dailyAllowance;
  final double projectedSpend;
  final double projectedVariance;
  final String paceStatus;
  final String startDate;
  final String? endDate;
  final String cycleStart;
  final String cycleEnd;
  final String asOfDate;
  final List<int> alertThresholds;
  final String notes;
  final String status;
  final String icon;
  final String tone; // green | red | blue | orange

  const BudgetRow({
    required this.id,
    required this.name,
    this.budgetType = 'expense',
    this.categoryId = '',
    this.categoryName = '',
    this.period = 'monthly',
    required this.used,
    this.actual = 0,
    this.excluded = 0,
    required this.limit,
    required this.progress,
    required this.remaining,
    this.daysRemaining = 0,
    this.dailyAllowance = 0,
    this.projectedSpend = 0,
    this.projectedVariance = 0,
    this.paceStatus = 'ON_PACE',
    this.startDate = '',
    this.endDate,
    this.cycleStart = '',
    this.cycleEnd = '',
    this.asOfDate = '',
    this.alertThresholds = const [],
    this.notes = '',
    this.status = 'active',
    required this.icon,
    required this.tone,
  });

  factory BudgetRow.fromJson(Map<String, dynamic> json) {
    final limit = _num(json['amount'] ?? json['limit']);
    final used = _num(
      json['spent_amount'] ??
          json['spentAmount'] ??
          json['spent'] ??
          json['used'],
    );
    final progress = _num(
      json['utilization_percentage'] ?? json['utilizationPercentage'],
    );
    final resolvedProgress = progress > 0
        ? progress
        : limit > 0
        ? (used / limit * 100).clamp(0, double.infinity).toDouble()
        : 0.0;
    final category = json['category'];
    final categoryName =
        (json['category_name'] ??
                json['categoryName'] ??
                (category is Map ? category['name'] : null) ??
                '')
            .toString();
    final name = (json['name'] ?? categoryName).toString();
    final rawThresholds = json['alert_thresholds'] ?? json['alertThresholds'];
    final rawDaysRemaining = json['days_remaining'] ?? json['daysRemaining'];
    final thresholds = rawThresholds is List
        ? rawThresholds
              .map(
                (value) =>
                    value is num ? value.toInt() : int.tryParse('$value'),
              )
              .whereType<int>()
              .where((value) => value >= 0 && value <= 100)
              .toSet()
              .toList()
        : <int>[];
    thresholds.sort();

    return BudgetRow(
      id: '${json['id'] ?? json['budget_id'] ?? ''}',
      name: name,
      budgetType: (json['budget_type'] ?? json['budgetType'] ?? 'expense')
          .toString(),
      categoryId:
          '${json['category_id'] ?? json['categoryId'] ?? (category is Map ? category['id'] : '')}',
      categoryName: categoryName,
      period: (json['period'] ?? 'monthly').toString(),
      used: used,
      actual: _num(json['actual_amount'] ?? json['actualAmount'] ?? used),
      excluded: _num(json['excluded_amount'] ?? json['excludedAmount']),
      limit: limit,
      progress: resolvedProgress,
      remaining: _num(
        json['remaining_amount'] ?? json['remainingAmount'] ?? limit - used,
      ),
      daysRemaining: rawDaysRemaining is num
          ? rawDaysRemaining.toInt()
          : int.tryParse('$rawDaysRemaining') ?? 0,
      dailyAllowance: _num(json['daily_allowance'] ?? json['dailyAllowance']),
      projectedSpend: _num(json['projected_spend'] ?? json['projectedSpend']),
      projectedVariance: _num(
        json['projected_variance'] ?? json['projectedVariance'],
      ),
      paceStatus: (json['pace_status'] ?? json['paceStatus'] ?? 'ON_PACE')
          .toString(),
      startDate: (json['start_date'] ?? json['startDate'] ?? '').toString(),
      endDate: (json['end_date'] ?? json['endDate'])?.toString(),
      cycleStart: (json['cycle_start'] ?? json['cycleStart'] ?? '').toString(),
      cycleEnd: (json['cycle_end'] ?? json['cycleEnd'] ?? '').toString(),
      asOfDate: (json['as_of_date'] ?? json['asOfDate'] ?? '').toString(),
      alertThresholds: thresholds,
      notes: (json['notes'] ?? '').toString(),
      status: (json['status'] ?? 'active').toString(),
      icon: categoryName.isNotEmpty
          ? categoryName.substring(0, 1).toUpperCase()
          : (name.isNotEmpty ? name.substring(0, 1).toUpperCase() : '•'),
      tone: _budgetToneForProgress(resolvedProgress),
    );
  }
}

class GoalRow {
  final String id;
  final String name;
  final double target;
  final double contributed;
  final double progress;
  final double? requiredMonthlyContribution;
  final String? projectedCompletionDate;
  final bool? isOnTrack;
  final String projectionStatus;
  final String? targetDate;
  final String priority;
  final String status;
  final String? icon;
  final int? colorValue;

  const GoalRow({
    required this.id,
    required this.name,
    required this.target,
    required this.contributed,
    required this.progress,
    this.requiredMonthlyContribution,
    this.projectedCompletionDate,
    this.isOnTrack,
    this.projectionStatus = 'NO_PACE',
    this.targetDate,
    required this.priority,
    required this.status,
    this.icon,
    this.colorValue,
  });
}

class HealthDriver {
  final String key;
  final String name;
  final String description;
  final double? points;
  final double max;
  final double? numerator;
  final double? denominator;
  final bool excluded;
  final String? excludedReason;

  const HealthDriver({
    required this.key,
    required this.name,
    required this.description,
    required this.points,
    required this.max,
    required this.numerator,
    required this.denominator,
    required this.excluded,
    required this.excludedReason,
  });

  /// Plain-language numerator/denominator caption, or why the driver was left out.
  String get basis {
    if (excluded) return excludedReason ?? 'Not enough data yet';
    final top = numerator ?? 0;
    final bottom = denominator ?? 0;
    switch (key) {
      case 'savings_rate':
        return 'Saved ${formatCurrency(top)} of ${formatCurrency(bottom)} income';
      case 'emergency_cushion':
        final months = bottom > 0 ? math.max(0, top) / bottom : 0;
        return '${formatCurrency(top)} covers ${months.toStringAsFixed(1)} months of ${formatCurrency(bottom)} average spending';
      case 'budget_adherence':
        return '${top.round()} of ${bottom.round()} budgets within limit';
      case 'debt_load':
        return top > 0
            ? '${formatCurrency(top)} monthly loan payments vs ${formatCurrency(bottom)} monthly income'
            : 'No monthly loan commitments';
      case 'consistency':
        return 'Activity recorded on ${top.round()} of ${bottom.round()} target days';
      default:
        return description;
    }
  }
}

class HealthScore {
  /// 0..100, or null when there is not enough data (for example, no income).
  final double? score;
  final String label;
  final List<HealthDriver> drivers;

  const HealthScore({
    required this.score,
    required this.label,
    required this.drivers,
  });
}

// ---------------------------------------------------------------------------
// Fetchers (endpoint paths mirror finora-web api modules)
// ---------------------------------------------------------------------------

Future<({List<TxnItem> items, int total, bool hasMore})>
fetchRecentTransactions({required PeriodSelection period}) async {
  return _fetchTransactions(period, limit: 5, offset: 0, includeHeld: true);
}

Future<({List<TxnItem> items, int total, bool hasMore})> fetchTransactions({
  required PeriodSelection? period,
  required int limit,
  required int offset,
  bool includeHeld = false,
  bool needsReview = false,
  String? type,
  String? category,
  String? account,
  String? fromAccount,
  String? destinationType,
  String? destination,
  String? search,
}) async {
  return _fetchTransactions(
    period,
    limit: limit,
    offset: offset,
    includeHeld: includeHeld,
    needsReview: needsReview,
    type: type,
    category: category,
    account: account,
    fromAccount: fromAccount,
    destinationType: destinationType,
    destination: destination,
    search: search,
  );
}

/// How many entries on this device still need a category or an account.
Future<int> fetchNeedsReviewCount() async {
  if (!await offlineStore.initialized) return 0;
  return (await _localTransactions(
    null,
    limit: 0,
    offset: 0,
    includeHeld: true,
    needsReview: true,
  )).total;
}

Future<List<TxnItem>> fetchAccountTransactions({
  required int relatedAccountId,
  int pageSize = 100,
}) async {
  if (await offlineStore.initialized) {
    return (await _localTransactions(
      null,
      limit: 1000000,
      offset: 0,
      account: '$relatedAccountId',
    )).items;
  }
  final transactions = <TxnItem>[];
  var offset = 0;
  while (true) {
    final query = Uri(
      queryParameters: {
        'related_account_id': '$relatedAccountId',
        'offset': '$offset',
        'limit': '$pageSize',
      },
    ).query;
    final body = await apiGet(
      '${ApiConfig.apiBase}/api/v1/transactions?$query',
    );
    final page = _asList(_unwrap(body))
        .whereType<Map<String, dynamic>>()
        .map(TxnItem.fromJson)
        .toList();
    transactions.addAll(page);
    if (page.length < pageSize) return transactions;
    offset += page.length;
  }
}

/// One page of an account's activity across all time, newest first.
Future<({List<TxnItem> items, int total, bool hasMore})>
fetchAccountTransactionPage({
  required String accountId,
  required int limit,
  required int offset,
}) async {
  return _fetchTransactions(
    null,
    limit: limit,
    offset: offset,
    account: accountId,
  );
}

Future<({List<TxnItem> items, int total, bool hasMore})> _fetchTransactions(
  PeriodSelection? period, {
  required int limit,
  required int offset,
  bool includeHeld = false,
  bool needsReview = false,
  String? type,
  String? category,
  String? account,
  String? fromAccount,
  String? destinationType,
  String? destination,
  String? search,
}) async {
  if (await offlineStore.initialized) {
    return _localTransactions(
      period,
      limit: limit,
      offset: offset,
      includeHeld: includeHeld,
      needsReview: needsReview,
      type: type,
      category: category,
      account: account,
      fromAccount: fromAccount,
      destinationType: destinationType,
      destination: destination,
      search: search,
    );
  }
  final params = <String, String>{
    ...?period?.toQuery(),
    'offset': offset.toString(),
    'limit': limit.toString(),
    if (type != null && type != 'all') 'type': type,
    if (category != null && category.isNotEmpty) 'category': category,
    // Matches the account as source or destination, so incoming transfers show too.
    if (account != null && account.isNotEmpty) 'related_account_id': account,
    if (fromAccount != null && fromAccount.isNotEmpty)
      'from_account_id': fromAccount,
    if (destinationType != null && destinationType.isNotEmpty)
      'destination_type': destinationType,
    if (destination != null && destination.isNotEmpty)
      'destination_id': destination,
    if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
  };
  final query = Uri(queryParameters: params).query;
  final body = await apiGet('${ApiConfig.apiBase}/api/v1/transactions?$query');
  final rawItems = _asList(_unwrap(body));
  final items = rawItems
      .whereType<Map<String, dynamic>>()
      .map(TxnItem.fromJson)
      .toList();
  int? total;
  bool? hasMore;
  if (body is Map<String, dynamic>) {
    final meta = body['meta'] ?? body['pagination'];
    if (meta is Map<String, dynamic>) {
      final t = meta['total'] ?? meta['total_count'] ?? meta['count'];
      if (t is num) {
        total = t.toInt();
      } else if (t is String) {
        total = int.tryParse(t);
      }
      final more = meta['hasMore'] ?? meta['has_more'];
      if (more is bool) hasMore = more;
    } else if (body['total'] is num) {
      total = (body['total'] as num).toInt();
    }
  }
  final resolvedTotal = total ?? offset + items.length;
  final resolvedHasMore =
      hasMore ??
      (total != null ? offset + items.length < total : items.length == limit);
  return (items: items, total: resolvedTotal, hasMore: resolvedHasMore);
}

Future<({List<TxnItem> items, int total, bool hasMore})> _localTransactions(
  PeriodSelection? period, {
  required int limit,
  required int offset,
  bool includeHeld = false,
  bool needsReview = false,
  String? type,
  String? category,
  String? account,
  String? fromAccount,
  String? destinationType,
  String? destination,
  String? search,
}) async {
  final rows =
      [
          ...await offlineStore.rows('transactions'),
          if (includeHeld) ...await offlineStore.heldTransactions(),
        ].where((row) {
          if (needsReview &&
              row[heldTransactionKey] != true &&
              !TxnItem.fromJson(row).needsCategory) {
            return false;
          }
          final date =
              (row['local_transaction_date'] ??
                      (row['date'] is num
                          ? formatDateOnly(
                              DateTime.fromMillisecondsSinceEpoch(
                                (row['date'] as num).toInt(),
                              ),
                            )
                          : ''))
                  .toString();
          final businessDate = date.length >= 10 ? date.substring(0, 10) : date;
          if (period != null) {
            if (period.mode == PeriodMode.month &&
                !businessDate.startsWith(period.month)) {
              return false;
            }
            if (period.mode == PeriodMode.range &&
                (businessDate.compareTo(period.fromDate) < 0 ||
                    businessDate.compareTo(period.toDate) > 0)) {
              return false;
            }
          }
          if (type != null && type != 'all' && row['type'] != type)
            return false;
          if (category != null &&
              category.isNotEmpty &&
              '${row['category_id']}' != category) {
            return false;
          }
          final source = '${row['source_account_id']}';
          final dest = '${row['destination_id']}';
          if (account != null &&
              account.isNotEmpty &&
              source != account &&
              !(row['destination_type'] == 'ACCOUNT' && dest == account)) {
            return false;
          }
          if (fromAccount != null &&
              fromAccount.isNotEmpty &&
              source != fromAccount) {
            return false;
          }
          if (destinationType != null &&
              destinationType.isNotEmpty &&
              row['destination_type'] != destinationType) {
            return false;
          }
          if (destination != null &&
              destination.isNotEmpty &&
              dest != destination) {
            return false;
          }
          if (search != null &&
              search.trim().isNotEmpty &&
              !('${row['note'] ?? ''}').toLowerCase().startsWith(
                search.trim().toLowerCase(),
              )) {
            return false;
          }
          return true;
        }).toList()
        ..sort((a, b) {
          final dateA = int.tryParse('${a['date']}') ?? 0;
          final dateB = int.tryParse('${b['date']}') ?? 0;
          return dateB != dateA
              ? dateB.compareTo(dateA)
              : '${b['id']}'.compareTo('${a['id']}');
        });
  final items = rows.skip(offset).take(limit).map(TxnItem.fromJson).toList();
  return (
    items: items,
    total: rows.length,
    hasMore: offset + items.length < rows.length,
  );
}

/// GET /api/v1/transactions/:id — full transaction detail.
Future<TransactionDetail> fetchTransaction(String id) async {
  Json? local;
  if (await offlineStore.initialized) {
    final held = await offlineStore.heldTransaction(int.parse(id));
    if (held != null) return TransactionDetail.fromJson(held);
    local = await offlineStore.record('transactions', int.parse(id));
    if (local == null) throw const ApiException('Transaction not found', 404);
    if (local['_offline_editable'] == true) {
      return TransactionDetail.fromJson(local);
    }
  }
  try {
    final body = await apiGet('${ApiConfig.apiBase}/api/v1/transactions/$id');
    final data = _unwrap(body);
    if (data is Map<String, dynamic>) return TransactionDetail.fromJson(data);
    throw ApiException('Invalid transaction response', 200);
  } on ApiException catch (error) {
    if (local != null && (error.status == 0 || error.status >= 500)) {
      return TransactionDetail.fromJson(local);
    }
    rethrow;
  }
}

/// PATCH /api/v1/transactions/:id — update a transaction.
/// Fields mirror the web's `UpdateTransactionRequest` (all optional).
String _localTransactionDateFromTimestamp(int timestamp) =>
    DateFormat('yyyy-MM-dd')
        .format(DateTime.fromMillisecondsSinceEpoch(timestamp));

Future<TransactionDetail> updateTransaction(
  String id, {
  double? amount,
  String? type,
  int? categoryId,
  int? sourceAccountId,
  int? destinationId,
  String? destinationType,
  String? note,
  String? description,
  int? date,
  String? editScope,
  bool? isRecurring,
  int? recurringFrequencyId,
  int? intervalCount,
  String? startDate,
  String? endDate,
  String? createMode,
  bool? reminderEnabled,
  bool? excludeFromBudget,
  required int? paymentMethodId,
}) async {
  final body = <String, dynamic>{};
  if (amount != null) body['amount'] = amount;
  if (type != null) body['type'] = type;
  if (categoryId != null) body['category_id'] = categoryId;
  if (sourceAccountId != null) body['source_account_id'] = sourceAccountId;
  if (destinationId != null) body['destination_id'] = destinationId;
  if (destinationType != null) body['destination_type'] = destinationType;
  if (note != null) body['note'] = note;
  if (description != null) body['description'] = description;
  if (date != null) {
    body['date'] = date;
    body['local_transaction_date'] = _localTransactionDateFromTimestamp(date);
  }
  if (editScope != null) body['edit_scope'] = editScope;
  if (isRecurring != null) body['is_recurring'] = isRecurring;
  if (recurringFrequencyId != null) {
    body['recurring_frequency_id'] = recurringFrequencyId;
  }
  if (intervalCount != null) body['interval_count'] = intervalCount;
  if (startDate != null) body['start_date'] = startDate;
  if (endDate != null) body['end_date'] = endDate;
  if (createMode != null) body['create_mode'] = createMode;
  if (reminderEnabled != null) body['reminder_enabled'] = reminderEnabled;
  if (excludeFromBudget != null) {
    body['exclude_from_budget'] = excludeFromBudget;
  }
  if (paymentMethodId != null) {
    body['payment_method_id'] = paymentMethodId;
  }
  if (await offlineStore.initialized) {
    final row = await offlineStore.record('transactions', int.parse(id));
    if (row?['_local_only_recurring'] == true) {
      return TransactionDetail.fromJson(
        await offlineStore.mutate(
          'transactions',
          'update',
          body,
          id: int.parse(id),
          queue: false,
        ),
      );
    }
    final localDestination =
        destinationType ?? row?['destination_type']?.toString();
    if (row != null && isLiabilityPayment(row)) {
      throw const ApiException(
        'Liability payments cannot be edited because they update the linked liability balance',
        409,
      );
    }
    if (row?['_offline_editable'] == true &&
        (editScope == null || editScope == 'current_only') &&
        isRecurring != true &&
        (localDestination == null ||
            localDestination == accountDestination ||
            localDestination == goalDestination)) {
      return TransactionDetail.fromJson(
        await offlineStore.mutate(
          'transactions',
          'update',
          body,
          id: int.parse(id),
        ),
      );
    }
  }
  final resp = await apiPatch(
    '${ApiConfig.apiBase}/api/v1/transactions/$id',
    body,
  );
  invalidateApiGetCache('${ApiConfig.apiBase}/api/v1/accounts');
  invalidateApiGetCache('${ApiConfig.apiBase}/api/v1/transactions');
  invalidateApiGetCache('${ApiConfig.apiBase}/api/v1/dashboard/upcoming-bills');
  final data = _unwrap(resp);
  offlineStore.onLocalChange?.call();
  if (data is Map<String, dynamic>) return TransactionDetail.fromJson(data);
  throw ApiException('Invalid update response', 200);
}

/// DELETE /api/v1/transactions/:id — soft-delete a transaction.
Future<void> deleteTransaction(String id, {String? reason}) async {
  if (await offlineStore.initialized) {
    if (await offlineStore.deleteHeldTransaction(int.parse(id))) return;
    final row = await offlineStore.record('transactions', int.parse(id));
    if (row?['_local_only_recurring'] == true) {
      await offlineStore.mutate(
        'transactions',
        'delete',
        {if (reason != null && reason.isNotEmpty) 'reason': reason},
        id: int.parse(id),
        queue: false,
      );
      for (final schedule in await localPlanningRows('recurring')) {
        if ('${schedule['_local_transaction_id']}' == id) {
          await writePlanning(
            'recurring',
            'delete',
            const {},
            id: int.parse('${schedule['id']}'),
          );
        }
      }
      return;
    }
    if (row != null && isLiabilityPayment(row)) {
      if (row['sync_status'] == 'pending' || row['_offline_editable'] == true) {
        await offlineStore.mutate('transactions', 'delete', {
          if (reason != null && reason.isNotEmpty) 'reason': reason,
        }, id: int.parse(id));
        return;
      }
      throw const ApiException(
        'Liability payments cannot be deleted because they update the linked liability balance',
        409,
      );
    }
    if (row?['_offline_editable'] == true) {
      await offlineStore.mutate('transactions', 'delete', {
        if (reason != null && reason.isNotEmpty) 'reason': reason,
      }, id: int.parse(id));
      return;
    }
  }
  final body = <String, dynamic>{};
  if (reason != null && reason.isNotEmpty) body['reason'] = reason;
  await apiDelete(
    '${ApiConfig.apiBase}/api/v1/transactions/$id',
    jsonBody: body.isNotEmpty ? body : null,
  );
  invalidateApiGetCache('${ApiConfig.apiBase}/api/v1/accounts');
  offlineStore.onLocalChange?.call();
}

/// POST /api/v1/transactions/:id/restore — undo a recent soft-delete.
Future<void> restoreTransaction(String id) async {
  if (await offlineStore.initialized &&
      await offlineStore.undoDeletion(int.parse(id))) {
    return;
  }
  await apiPost('${ApiConfig.apiBase}/api/v1/transactions/$id/restore', null);
  offlineStore.onLocalChange?.call();
  invalidateApiGetCache('${ApiConfig.apiBase}/api/v1/accounts');
}

/// ---------------------------------------------------------------------------
/// Categories, Accounts, Goals (for Add/Edit transaction forms)
/// ---------------------------------------------------------------------------

class CategoryOption {
  final int id;
  final String name;
  final String type;
  final String? icon;
  final int? parentCategoryId;
  final String? parentName;
  final bool isSelectable;
  final int? colorValue;
  const CategoryOption({
    required this.id,
    required this.name,
    required this.type,
    this.icon,
    this.parentCategoryId,
    this.parentName,
    this.isSelectable = true,
    this.colorValue,
  });
  String get displayName => parentName == null ? name : '$parentName · $name';

  CategoryOption withParentName(String? value) => CategoryOption(
    id: id,
    name: name,
    type: type,
    icon: icon,
    parentCategoryId: parentCategoryId,
    parentName: value,
    isSelectable: isSelectable,
    colorValue: colorValue,
  );

  factory CategoryOption.fromJson(Map<String, dynamic> json) => CategoryOption(
    id: json['id'] is num
        ? (json['id'] as num).toInt()
        : int.tryParse('${json['id'] ?? 0}') ?? 0,
    name: json['name']?.toString() ?? '',
    type: json['type']?.toString() ?? 'expense',
    icon: json['icon']?.toString(),
    parentCategoryId: parseOptionalInt(json['parent_category_id']),
    isSelectable:
        json['is_selectable'] == null ||
        parseOptionalBool(json['is_selectable']) == true,
    colorValue: json['color_code'] == null
        ? null
        : _parseColor(
            json['color_code'].toString(),
            defaultCategoryColors.last,
          ),
  );
}

class AccountOption {
  final int id;
  final String name;
  final String type;
  final double balance;
  final double? creditLimit;
  final double? availableCredit;
  final bool isDefault;
  final String? icon;
  final int? defaultPaymentMethodId;
  const AccountOption({
    required this.id,
    required this.name,
    required this.type,
    required this.balance,
    this.creditLimit,
    this.availableCredit,
    required this.isDefault,
    this.icon,
    this.defaultPaymentMethodId,
  });
  factory AccountOption.fromJson(Map<String, dynamic> json) => AccountOption(
    id: json['id'] is num
        ? (json['id'] as num).toInt()
        : int.tryParse('${json['id'] ?? 0}') ?? 0,
    name: json['name']?.toString() ?? '',
    type: json['type']?.toString() ?? 'bank',
    balance: _num(json['current_balance'] ?? json['balance']),
    creditLimit: json['credit_limit'] == null
        ? null
        : _num(json['credit_limit']),
    availableCredit: json['available_credit'] == null
        ? null
        : _num(json['available_credit']),
    isDefault: json['is_default'] == true || json['is_default'] == 1,
    icon: json['icon']?.toString(),
    defaultPaymentMethodId: parseOptionalInt(json['default_payment_method_id']),
  );

  bool get isSelectable => true;
}

int? defaultPaymentMethodIdForAccount(AccountOption account) =>
    switch (account.type) {
      'credit_card' => 2,
      'cash' => 5,
      'wallet' => 8,
      'investment' => 4,
      _ => account.defaultPaymentMethodId,
    };

class GoalOption {
  final int id;
  final String name;
  final double targetAmount;
  final double contributedAmount;
  const GoalOption({
    required this.id,
    required this.name,
    required this.targetAmount,
    required this.contributedAmount,
  });
  factory GoalOption.fromJson(Map<String, dynamic> json) => GoalOption(
    id: json['id'] is num
        ? (json['id'] as num).toInt()
        : int.tryParse('${json['id'] ?? 0}') ?? 0,
    name: json['name']?.toString() ?? '',
    targetAmount: _num(json['target_amount']),
    contributedAmount: _num(
      json['contributed_amount'] ?? json['achieved_contribution'],
    ),
  );
}

Future<List<CategoryOption>> fetchCategories({String? type}) async {
  if (await offlineStore.initialized) {
    final rows = (await offlineStore.rows('categories'))
        .where((row) => type == null || row['type'] == type);
    final categories = rows.map(CategoryOption.fromJson).toList();
    final byId = {for (final category in categories) category.id: category};
    return categories
        .map(
          (category) =>
              category.withParentName(byId[category.parentCategoryId]?.name),
        )
        .toList();
  }
  final extra = type != null ? '?type=$type' : '';
  final body = await apiGetCached(
    '${ApiConfig.apiBase}/api/v1/categories$extra',
  );
  final data = _unwrap(body);
  final list = data is List ? data : _asList(data);
  final categories = list
      .whereType<Map<String, dynamic>>()
      .map(CategoryOption.fromJson)
      .toList();
  final byId = {for (final category in categories) category.id: category};
  return categories
      .map(
        (category) => category.withParentName(
          category.parentCategoryId == null
              ? null
              : byId[category.parentCategoryId]?.name,
        ),
      )
      .toList();
}

Future<List<AccountOption>> fetchAccounts() async {
  if (await offlineStore.initialized) {
    return (await offlineStore.rows('accounts'))
        .map(AccountOption.fromJson)
        .toList();
  }
  final body = await apiGetCached('${ApiConfig.apiBase}/api/v1/accounts');
  final data = _unwrap(body);
  final list = data is List ? data : _asList(data);
  return list
      .whereType<Map<String, dynamic>>()
      .map(AccountOption.fromJson)
      .toList();
}

Future<List<GoalOption>> fetchGoalOptions() async {
  if (await useLocalPlanning()) {
    return (await localPlanningRows('goals'))
        .where(
          (row) => '${row['status'] ?? 'ACTIVE'}'.toUpperCase() == 'ACTIVE',
        )
        .map(GoalOption.fromJson)
        .toList();
  }
  final body = await apiGet('${ApiConfig.apiBase}/api/v1/goals?status=ACTIVE');
  final data = _unwrap(body);
  final list = data is List ? data : _asList(data);
  return list
      .whereType<Map<String, dynamic>>()
      .map(GoalOption.fromJson)
      .toList();
}

class LiabilityOption {
  final int id;
  final String name;
  final double currentBalance;
  final String liabilityType;
  final String repaymentModel;
  final String status;
  final int? linkedAccountId;
  final double? regularPaymentAmount;
  final double currentInstallmentDue;
  final bool isAccountProjection;
  const LiabilityOption({
    required this.id,
    required this.name,
    required this.currentBalance,
    required this.liabilityType,
    required this.repaymentModel,
    required this.status,
    required this.linkedAccountId,
    required this.regularPaymentAmount,
    required this.currentInstallmentDue,
    required this.isAccountProjection,
  });
  factory LiabilityOption.fromJson(Map<String, dynamic> json) =>
      LiabilityOption(
        id: json['id'] is num
            ? (json['id'] as num).toInt()
            : int.tryParse('${json['id'] ?? 0}') ?? 0,
        name: json['name']?.toString() ?? '',
        currentBalance: _num(json['current_balance']),
        liabilityType: json['liability_type']?.toString() ?? '',
        repaymentModel: json['repayment_model']?.toString() ?? '',
        status: json['status']?.toString() ?? '',
        linkedAccountId: json['linked_account_id'] is num
            ? (json['linked_account_id'] as num).toInt()
            : int.tryParse('${json['linked_account_id'] ?? ''}'),
        regularPaymentAmount: json['regular_payment_amount'] == null
            ? null
            : _num(json['regular_payment_amount']),
        currentInstallmentDue: json['current_installment_due'] == null
            ? _num(json['regular_payment_amount'])
            : _num(json['current_installment_due']),
        isAccountProjection: json['is_account_projection'] == true,
      );
}

Future<List<LiabilityOption>> fetchLiabilities() async {
  if (await useLocalPlanning()) {
    return (await localPlanningRows('liabilities'))
        .map(LiabilityOption.fromJson)
        .where((item) => item.id > 0 && !item.isAccountProjection)
        .toList();
  }
  final body = await apiGet('${ApiConfig.apiBase}/api/v1/liabilities');
  final data = _unwrap(body);
  final list = data is List ? data : _asList(data);
  return list
      .whereType<Map<String, dynamic>>()
      .map(LiabilityOption.fromJson)
      .where((item) => item.id > 0 && !item.isAccountProjection)
      .toList();
}

/// POST /api/v1/transactions — create a new transaction.
/// Without [sourceAccountId] the entry is held on this device. Pass [heldId] to
/// update a held entry, or to turn it into a transaction once it has an account.
Future<TransactionDetail> createTransactionApi({
  required String clientRequestId,
  required double amount,
  required String type,
  String? note,
  required int date,
  int? categoryId,
  int? sourceAccountId,
  int? destinationId,
  String? destinationType,
  String? description,
  int? paymentMethodId,
  double? interestAmount,
  double? feeAmount,
  String? splitSource,
  Map<String, dynamic>? emiPlan,
  bool isRecurring = false,
  int? recurringFrequencyId,
  int? intervalCount,
  String? startDate,
  String? endDate,
  String? createMode,
  bool? reminderEnabled,
  int? recurringTemplateId,
  String? recurringDueDate,
  bool excludeFromBudget = false,
  int? heldId,
}) async {
  final body = <String, dynamic>{
    'client_request_id': clientRequestId,
    'amount': amount,
    'type': type,
    'date': date,
    'local_transaction_date': _localTransactionDateFromTimestamp(date),
    'exclude_from_budget': type == 'expense' && excludeFromBudget,
  };
  if (note != null && note.trim().isNotEmpty) body['note'] = note.trim();
  if (categoryId != null) body['category_id'] = categoryId;
  if (sourceAccountId != null) body['source_account_id'] = sourceAccountId;
  if (destinationId != null) body['destination_id'] = destinationId;
  if (destinationType != null) body['destination_type'] = destinationType;
  if (description != null && description.isNotEmpty) {
    body['description'] = description;
  }
  if (paymentMethodId != null) body['payment_method_id'] = paymentMethodId;
  if (interestAmount != null) body['interest_amount'] = interestAmount;
  if (feeAmount != null) body['fee_amount'] = feeAmount;
  if (splitSource != null) body['split_source'] = splitSource;
  if (emiPlan != null) body['emi_plan'] = emiPlan;
  if (recurringTemplateId != null) {
    body['recurring_template_id'] = recurringTemplateId;
    body['recurring_due_date'] = recurringDueDate;
  }
  if (isRecurring) {
    body['is_recurring'] = true;
    body['recurring_frequency_id'] = recurringFrequencyId;
    body['interval_count'] = intervalCount;
    body['start_date'] = startDate;
    if (endDate != null) body['end_date'] = endDate;
    body['create_mode'] = createMode;
    body['reminder_enabled'] = reminderEnabled;
  }
  if (sourceAccountId == null) {
    return TransactionDetail.fromJson(
      await offlineStore.holdTransaction(body, id: heldId),
    );
  }
  final simpleDestination =
      destinationType == null || destinationType == accountDestination;
  final linkedDestination =
      destinationType == goalDestination ||
      destinationType == liabilityDestination;
  final localLinked =
      linkedDestination &&
      emiPlan == null &&
      interestAmount == null &&
      feeAmount == null &&
      (splitSource == null || splitSource == unallocatedSplitSource);
  if (await offlineStore.initialized &&
      !isRecurring &&
      ((recurringTemplateId == null &&
              !(type == 'expense' &&
                  categoryId == liabilityPaymentCategoryId) &&
              emiPlan == null &&
              interestAmount == null &&
              feeAmount == null &&
              splitSource == null &&
              simpleDestination) ||
          localLinked)) {
    return TransactionDetail.fromJson(
      await offlineStore.mutate('transactions', 'create', body, heldId: heldId),
    );
  }
  if (await offlineStore.initialized && isRecurring) {
    if (!await isGuestSession()) {
      try {
        final resp = await apiPost(
          '${ApiConfig.apiBase}/api/v1/transactions',
          body,
        );
        if (heldId != null) await offlineStore.deleteHeldTransaction(heldId);
        invalidateApiGetCache('${ApiConfig.apiBase}/api/v1/accounts');
        await hydratePlanningVault();
        final data = _unwrap(resp);
        offlineStore.onLocalChange?.call();
        if (data is Map<String, dynamic>) {
          return TransactionDetail.fromJson(data);
        }
        throw ApiException('Invalid create response', 201);
      } on ApiException catch (error) {
        if (error.status > 0 && error.status < 500) rethrow;
        // Keep the schedule and first entry on this device until the server is reachable.
      } catch (_) {
        // Keep the schedule and first entry on this device until the server is reachable.
      }
    }
    return _createLocalRecurringTransaction(body, heldId: heldId);
  }
  final resp = await apiPost('${ApiConfig.apiBase}/api/v1/transactions', body);
  if (heldId != null) await offlineStore.deleteHeldTransaction(heldId);
  invalidateApiGetCache('${ApiConfig.apiBase}/api/v1/accounts');
  final data = _unwrap(resp);
  offlineStore.onLocalChange?.call();
  if (data is Map<String, dynamic>) return TransactionDetail.fromJson(data);
  throw ApiException('Invalid create response', 201);
}

Future<DashboardSummary> fetchSummary({required PeriodSelection period}) async {
  if (await offlineStore.initialized) {
    return DashboardSummary.fromJson(await localDashboardSummary(period));
  }
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/dashboard/summary?${_pq(period)}',
  );
  final data = _unwrap(body);
  if (data is Map<String, dynamic>) return DashboardSummary.fromJson(data);
  throw ApiException('Invalid summary response', 200);
}

Future<ExpenseOverview> fetchExpenseOverview({
  required PeriodSelection period,
  required String overviewPeriod,
}) async {
  // Web passes the chart `period` only in month mode; in range mode the
  // fromDate/toDate query drives the buckets.
  final extra = period.mode == PeriodMode.month
      ? '&period=$overviewPeriod'
      : '';
  final data = await offlineStore.initialized
      ? (await localLedger()).expenseOverview(period, overviewPeriod)
      : _unwrap(
          await apiGet(
            '${ApiConfig.apiBase}/api/v1/dashboard/expense-overview?${_pq(period)}$extra',
          ),
        );
  if (data is! Map<String, dynamic>) {
    return const ExpenseOverview(start: '', end: '', points: []);
  }
  final range = data['range'];
  final points = _asList(data['points'])
      .whereType<Map<String, dynamic>>()
      .map(ExpenseOverviewPoint.fromJson)
      .toList();
  return ExpenseOverview(
    start: range is Map ? range['start']?.toString() ?? '' : '',
    end: range is Map ? range['end']?.toString() ?? '' : '',
    points: points,
    bucket: data['bucket']?.toString() ?? 'day',
  );
}

Future<CategoryData> fetchExpenseCategories({
  required PeriodSelection period,
}) async {
  final dynamic data = await offlineStore.initialized
      ? (await localLedger()).expenseCategories(period)
      : _unwrap(
          await apiGet(
            '${ApiConfig.apiBase}/api/v1/dashboard/expense-category?${_pq(period)}',
          ),
        );
  final map = data is Map<String, dynamic> ? data : <String, dynamic>{};
  final raw = _asList(
    data is List ? data : (map['items'] ?? map['categories'] ?? data),
  );
  final normalized = <CategoryItem>[];
  for (var i = 0; i < raw.length; i++) {
    final item = raw[i];
    if (item is! Map<String, dynamic>) continue;
    final name =
        (item['name'] ??
                item['label'] ??
                item['category'] ??
                'Category ${i + 1}')
            .toString();
    if (name.trim().isEmpty) continue;
    final amount = _num(
      item['amount'] ?? item['total'] ?? item['value'] ?? item['expense'],
    );
    final pct = _num(item['percentage'] ?? item['percent'] ?? item['share']);
    normalized.add(
      CategoryItem(
        id: (item['id'] ?? name).toString(),
        name: name,
        amount: amount,
        percentage: pct,
        colorValue: _parseColor(
          item['color_code']?.toString(),
          defaultCategoryColors[i % defaultCategoryColors.length],
        ),
        icon: item['icon']?.toString(),
      ),
    );
  }
  normalized.sort((a, b) => b.amount.compareTo(a.amount));
  final total = _num(map['total'] ?? map['amount']) > 0
      ? _num(map['total'] ?? map['amount'])
      : normalized.fold<double>(0, (sum, e) => sum + e.amount);
  final top = normalized.take(_categoryPreviewCount).toList();
  final rest = normalized.skip(_categoryPreviewCount);
  if (rest.isNotEmpty) {
    // Group the long tail so the chart and its percentages still cover all spending.
    final otherAmount = rest.fold<double>(0, (sum, e) => sum + e.amount);
    top.add(
      CategoryItem(
        id: otherCategoryId,
        name: 'Other categories',
        amount: otherAmount,
        percentage: total > 0 ? otherAmount / total * 100 : 0,
        colorValue: _otherCategoryColor,
      ),
    );
  }
  return CategoryData(total: total, items: top);
}

const int _categoryPreviewCount = 5;
const int _otherCategoryColor = 0xFF9CA3AF;

/// Id of the synthetic slice that groups categories beyond the top five.
const String otherCategoryId = 'other';

Future<List<InsightItem>> fetchInsights({
  required PeriodSelection period,
}) async {
  final feed = await fetchInsightFeed(period: period, limit: 3);
  return feed.items;
}

Future<InsightFeedPage> fetchInsightFeed({
  required PeriodSelection period,
  int limit = 12,
  int offset = 0,
}) async {
  if (await isGuestSession()) {
    return const InsightFeedPage(
      items: [],
      total: 0,
      hasMore: false,
      disclaimer: '',
      disclaimerVersion: '',
    );
  }
  final params = {...period.toQuery(), 'limit': '$limit', 'offset': '$offset'};
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/insights?${Uri(queryParameters: params).query}',
  );
  final data = _unwrap(body);
  final map = data is Map<String, dynamic> ? data : <String, dynamic>{};
  final items = data is Map<String, dynamic>
      ? _asList(data['items'])
      : _asList(data);
  final parsed = items
      .whereType<Map<String, dynamic>>()
      .map(InsightItem.fromJson)
      .toList();
  final pagination = map['pagination'] is Map<String, dynamic>
      ? map['pagination'] as Map<String, dynamic>
      : <String, dynamic>{};
  final total = (pagination['total'] as num?)?.toInt() ?? parsed.length;
  return InsightFeedPage(
    items: parsed,
    total: total,
    hasMore: pagination['hasMore'] == true || offset + parsed.length < total,
    disclaimer: map['disclaimer']?.toString() ?? '',
    disclaimerVersion: map['disclaimerVersion']?.toString() ?? '',
  );
}

Future<InsightItem> markInsightRead(String id) async {
  final body = await apiPost(
    '${ApiConfig.apiBase}/api/v1/insights/$id/read',
    null,
  );
  final data = _unwrap(body);
  if (data is Map<String, dynamic>) return InsightItem.fromJson(data);
  throw const ApiException('Invalid insight response', 200);
}

Future<void> dismissInsight(String id) async {
  await apiPost('${ApiConfig.apiBase}/api/v1/insights/$id/dismiss', null);
}

Future<AiInsightNarrative?> fetchLatestWeeklyAiSummary() async {
  if (await isGuestSession()) return null;
  final body = await apiGet('${ApiConfig.apiBase}/api/v1/ai-summaries/latest');
  final data = _unwrap(body);
  return data is Map<String, dynamic>
      ? AiInsightNarrative.fromJson(data)
      : null;
}

Future<AiInsightNarrative> generateWeeklyAiSummary() async {
  final body = await apiPost(
    '${ApiConfig.apiBase}/api/v1/ai-summaries/generate',
    null,
    timeout: slowRequestTimeout,
  );
  final data = _unwrap(body);
  if (data is Map<String, dynamic>) return AiInsightNarrative.fromJson(data);
  throw const ApiException('Invalid AI summary response', 200);
}

Future<AiInsightNarrative> explainInsightWithAi(String insightId) async {
  final body = await apiPost('${ApiConfig.apiBase}/api/v1/ai-explanations', {
    'insightId': int.parse(insightId),
  }, timeout: slowRequestTimeout);
  final data = _unwrap(body);
  if (data is Map<String, dynamic>) return AiInsightNarrative.fromJson(data);
  throw const ApiException('Invalid AI explanation response', 200);
}

Future<List<RecurringPaymentItem>> fetchUpcomingPayments({
  int limit = 4,
  int offset = 0,
  String scope = 'near_term',
}) async {
  if (await useLocalPlanning() && await isGuestSession()) {
    return _localUpcomingPayments(limit: limit, offset: offset);
  }
  final query = Uri(
    queryParameters: {'limit': '$limit', 'offset': '$offset', 'scope': scope},
  ).query;
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/dashboard/upcoming-bills?$query',
  );
  final data = _unwrap(body);
  return _asList(data)
      .whereType<Map<String, dynamic>>()
      .map(RecurringPaymentItem.fromJson)
      .toList();
}

Future<UpcomingPaymentsSummary> fetchUpcomingPaymentsSummary({
  String scope = 'near_term',
}) async {
  if (await useLocalPlanning() && await isGuestSession()) {
    final items = await _localUpcomingPayments(limit: 100, offset: 0);
    final today = DateTime.now();
    final asOf =
        '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    var overdueCount = 0;
    var overdueAmount = 0.0;
    var dueTodayCount = 0;
    var dueTodayAmount = 0.0;
    var upcomingCount = 0;
    var upcomingAmount = 0.0;
    for (final item in items) {
      if (item.daysUntilDue < 0) {
        overdueCount += 1;
        overdueAmount += item.amount;
      } else if (item.daysUntilDue == 0) {
        dueTodayCount += 1;
        dueTodayAmount += item.amount;
      } else {
        upcomingCount += 1;
        upcomingAmount += item.amount;
      }
    }
    return UpcomingPaymentsSummary(
      asOfDate: asOf,
      totalCount: items.length,
      totalAmount: overdueAmount + dueTodayAmount + upcomingAmount,
      overdueCount: overdueCount,
      overdueAmount: overdueAmount,
      dueTodayCount: dueTodayCount,
      dueTodayAmount: dueTodayAmount,
      upcomingCount: upcomingCount,
      upcomingAmount: upcomingAmount,
    );
  }
  final query = Uri(queryParameters: {'scope': scope}).query;
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/dashboard/upcoming-bills/summary?$query',
  );
  final data = _unwrap(body);
  if (data is Map<String, dynamic>) {
    return UpcomingPaymentsSummary.fromJson(data);
  }
  throw const ApiException('Invalid upcoming payments summary', 200);
}

class RecurringSchedulePageResult {
  final List<RecurringScheduleItem> items;
  final int total;

  const RecurringSchedulePageResult({required this.items, required this.total});
}

Future<RecurringSchedulePageResult> fetchRecurringSchedules({
  int limit = 20,
  int offset = 0,
  String? kind,
  String? status,
}) async {
  if (await useLocalPlanning()) {
    return _localRecurringPage(
      limit: limit,
      offset: offset,
      kind: kind,
      status: status,
    );
  }
  final query = Uri(
    queryParameters: {
      'limit': '$limit',
      'offset': '$offset',
      if (kind != null && kind != 'all') 'kind': kind,
      if (status != null && status != 'all') 'status': status,
    },
  ).query;
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/recurring-schedules?$query',
  );
  final items = _asList(_unwrap(body))
      .whereType<Map<String, dynamic>>()
      .map(RecurringScheduleItem.fromJson)
      .toList();
  final pagination = body is Map<String, dynamic>
      ? body['pagination'] as Map<String, dynamic>?
      : null;
  final rawTotal = pagination?['total'];
  final total = rawTotal is num
      ? rawTotal.toInt()
      : int.tryParse('${rawTotal ?? ''}') ?? items.length;
  return RecurringSchedulePageResult(items: items, total: total);
}

Future<RecurringScheduleItem> updateRecurringSchedule(
  String id,
  Map<String, dynamic> values,
) async {
  if (await vaultReady()) {
    return RecurringScheduleItem.fromJson(
      await _decorateRecurring(
        await writePlanning('recurring', 'update', values, id: int.parse(id)),
      ),
    );
  }
  final body = await apiPatch(
    '${ApiConfig.apiBase}/api/v1/recurring-schedules/$id',
    values,
  );
  final data = _unwrap(body);
  if (data is Map<String, dynamic>) return RecurringScheduleItem.fromJson(data);
  throw const ApiException('Invalid recurring schedule response', 200);
}

Future<RecurringScheduleItem> runRecurringScheduleAction(
  String id,
  String action,
) async {
  if (await vaultReady()) {
    final current = await localPlanningRecord('recurring', int.parse(id));
    if (current == null) {
      throw const ApiException('Recurring schedule not found', 404);
    }
    return RecurringScheduleItem.fromJson(
      await _decorateRecurring(
        await writePlanning(
          'recurring',
          'update',
          _localScheduleAction(current, action),
          id: int.parse(id),
        ),
      ),
    );
  }
  final body = await apiPost(
    '${ApiConfig.apiBase}/api/v1/recurring-schedules/$id/$action',
    null,
  );
  final data = _unwrap(body);
  if (data is Map<String, dynamic>) return RecurringScheduleItem.fromJson(data);
  throw const ApiException('Invalid recurring schedule response', 200);
}

Future<void> deleteRecurringSchedule(String id) async {
  if (await vaultReady()) {
    await writePlanning('recurring', 'delete', const {}, id: int.parse(id));
    return;
  }
  await apiDelete('${ApiConfig.apiBase}/api/v1/recurring-schedules/$id');
}

String _budgetToneForProgress(double progress) {
  if (progress >= 100) return 'red';
  if (progress >= 80) return 'orange';
  if (progress >= 50) return 'blue';
  return 'green';
}

class BudgetPageResult {
  final List<BudgetRow> items;
  final int total;

  const BudgetPageResult({required this.items, required this.total});
}

Future<BudgetPageResult> fetchBudgetPage({
  PeriodSelection? period,
  int limit = 20,
  int offset = 0,
  String? search,
  String? categoryId,
  String? budgetPeriod,
  String? status,
}) async {
  final params = <String, String>{
    if (period != null) ...period.toQuery(),
    'limit': '$limit',
    'offset': '$offset',
    if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
    if (categoryId != null && categoryId.isNotEmpty) 'category_id': categoryId,
    if (budgetPeriod != null && budgetPeriod != 'all') 'period': budgetPeriod,
    if (status != null && status != 'all') 'status': status,
  };
  if (await useLocalPlanning()) {
    return _localBudgetPage(
      limit: limit,
      offset: offset,
      search: search,
      categoryId: categoryId,
      budgetPeriod: budgetPeriod,
      status: status,
    );
  }
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/budgets?${Uri(queryParameters: params).query}',
  );
  // The server owns budget settings; spending comes from this device's ledger.
  final ledger = await offlineStore.initialized ? await localLedger() : null;
  final today = DateTime.now();
  final items = _asList(_unwrap(body))
      .whereType<Map<String, dynamic>>()
      .map((json) => ledger?.budget(json, today) ?? json)
      .map(BudgetRow.fromJson)
      .toList();
  var total = items.length;
  if (body is Map<String, dynamic>) {
    final pagination = body['pagination'] ?? body['meta'];
    if (pagination is Map) {
      final value = pagination['total'] ?? pagination['count'];
      total = value is num ? value.toInt() : int.tryParse('$value') ?? total;
    }
  }
  return BudgetPageResult(items: items, total: total);
}

Future<List<BudgetRow>> fetchBudgets({required PeriodSelection period}) async {
  final result = await fetchBudgetPage(
    period: period,
    limit: 100,
    status: 'active',
  );
  return result.items;
}

Future<BudgetRow> createBudget({
  required String name,
  required double amount,
  required String categoryId,
  required String period,
  required String budgetType,
  required String startDate,
  String? endDate,
  List<int> alertThresholds = const [80, 100],
  String? notes,
  String status = 'active',
}) async {
  if (await offlineStore.initialized) {
    final row = await writePlanning('budgets', 'create', {
      'name': name,
      'amount': amount,
      'category_id': categoryId,
      'period': period,
      'budget_type': budgetType,
      'start_date': startDate,
      'end_date': endDate,
      'alert_thresholds': alertThresholds,
      'notes': notes,
      'status': status,
    });
    final ledger = await localLedger();
    return BudgetRow.fromJson(ledger.budget(row, DateTime.now()));
  }
  final body = await apiPost('${ApiConfig.apiBase}/api/v1/budgets', {
    'name': name,
    'amount': amount,
    'category_id': categoryId,
    'period': period,
    'budget_type': budgetType,
    'start_date': startDate,
    'end_date': endDate,
    'alert_thresholds': alertThresholds,
    'notes': notes,
    'status': status,
  });
  final data = _unwrap(body);
  if (data is Map<String, dynamic>) return BudgetRow.fromJson(data);
  throw ApiException('Invalid budget response', 200);
}

Future<BudgetRow> updateBudget({
  required String id,
  required String name,
  required double amount,
  required String categoryId,
  required String period,
  required String budgetType,
  required String startDate,
  String? endDate,
  List<int> alertThresholds = const [80, 100],
  String? notes,
  String status = 'active',
}) async {
  if (await offlineStore.initialized) {
    final row = await writePlanning('budgets', 'update', {
      'name': name,
      'amount': amount,
      'category_id': categoryId,
      'period': period,
      'budget_type': budgetType,
      'start_date': startDate,
      'end_date': endDate,
      'alert_thresholds': alertThresholds,
      'notes': notes,
      'status': status,
    }, id: int.parse(id));
    final ledger = await localLedger();
    return BudgetRow.fromJson(ledger.budget(row, DateTime.now()));
  }
  final body = await apiPatch('${ApiConfig.apiBase}/api/v1/budgets/$id', {
    'name': name,
    'amount': amount,
    'category_id': categoryId,
    'period': period,
    'budget_type': budgetType,
    'start_date': startDate,
    'end_date': endDate,
    'alert_thresholds': alertThresholds,
    'notes': notes,
    'status': status,
  });
  final data = _unwrap(body);
  if (data is Map<String, dynamic>) return BudgetRow.fromJson(data);
  throw ApiException('Invalid budget response', 200);
}

Future<void> deleteBudget(String id) async {
  if (await offlineStore.initialized) {
    await writePlanning('budgets', 'delete', const {}, id: int.parse(id));
    return;
  }
  await apiDelete('${ApiConfig.apiBase}/api/v1/budgets/$id');
}

/// Active goals only, sorted by priority then target date. Completed, paused
/// and cancelled goals are not plans the user is still working on.
Future<List<GoalRow>> fetchGoals() async {
  if (await useLocalPlanning()) {
    return _goalRowsFrom(
      (await localPlanningRows('goals'))
          .where(
            (row) => '${row['status'] ?? 'ACTIVE'}'.toUpperCase() == 'ACTIVE',
          )
          .toList(),
    );
  }
  if (await isGuestSession()) return const [];
  final body = await apiGet('${ApiConfig.apiBase}/api/v1/goals?status=ACTIVE');
  final data = _unwrap(body);
  final raw = data is List ? data : _asList(data);
  return _goalRowsFrom(raw.whereType<Map<String, dynamic>>().toList());
}

List<GoalRow> _goalRowsFrom(List<Map<String, dynamic>> raw) {
  final goals = <GoalRow>[];
  for (final g in raw) {
    final target = _num(g['target_amount'] ?? g['targetAmount']);
    final contributed = _num(g['contributed_amount'] ?? g['contributedAmount']);
    final achieved = _num(
      g['achieved_contribution'] ?? g['achievedContribution'],
    );
    final progress = achieved > 0
        ? achieved.clamp(0, 100).toDouble()
        : (target > 0
              ? (contributed / target * 100).clamp(0, 100).toDouble()
              : 0.0);
    goals.add(
      GoalRow(
        id: '${g['id'] ?? ''}',
        name: (g['name'] ?? '').toString(),
        target: target,
        contributed: contributed,
        progress: progress,
        requiredMonthlyContribution: _optNum(
          g,
          'requiredMonthlyContribution',
          'required_monthly_contribution',
        ),
        projectedCompletionDate:
            g['projected_completion_date']?.toString() ??
            g['projectedCompletionDate']?.toString(),
        isOnTrack: parseOptionalBool(g['is_on_track'] ?? g['isOnTrack']),
        projectionStatus:
            (g['projection_status'] ?? g['projectionStatus'] ?? 'NO_PACE')
                .toString(),
        targetDate: g['target_date']?.toString() ?? g['targetDate']?.toString(),
        priority: (g['priority'] ?? 'MEDIUM').toString(),
        status: (g['status'] ?? 'ACTIVE').toString(),
        icon: g['icon']?.toString(),
        colorValue: _parseColor(g['color']?.toString(), 0xFF6C5CE7),
      ),
    );
  }
  const order = {'HIGH': 0, 'MEDIUM': 1, 'LOW': 2};
  goals.sort((a, b) {
    final pa = order[a.priority] ?? 3;
    final pb = order[b.priority] ?? 3;
    if (pa != pb) return pa.compareTo(pb);
    return (a.targetDate ?? '').compareTo(b.targetDate ?? '');
  });
  return goals;
}

double? _optNum(Map<String, dynamic> json, String camel, String snake) {
  final raw = json[camel] ?? json[snake];
  if (raw == null) return null;
  final n = raw is num ? raw.toDouble() : double.tryParse('$raw');
  if (n == null || n.isNaN) return null;
  return n;
}

Future<HealthScore?> fetchHealthScore({required PeriodSelection period}) async {
  if (await isGuestSession()) return null;
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/financial-health-score?${_pq(period)}',
  );
  final data = _unwrap(body);
  if (data is! Map<String, dynamic> || data['drivers'] is! List) return null;
  return HealthScore(
    score: _optNum(data, 'score', 'score')?.clamp(0, 100).toDouble(),
    label: '${data['label'] ?? ''}',
    drivers: [
      for (final raw in data['drivers'] as List)
        if (raw is Map<String, dynamic>)
          HealthDriver(
            key: '${raw['key'] ?? ''}',
            name: '${raw['name'] ?? ''}',
            description: '${raw['description'] ?? ''}',
            points: _optNum(raw, 'points', 'points'),
            max: _optNum(raw, 'max', 'max') ?? 0,
            numerator: _optNum(raw, 'numerator', 'numerator'),
            denominator: _optNum(raw, 'denominator', 'denominator'),
            excluded: raw['excluded'] == true,
            excludedReason: raw['excluded_reason'] as String?,
          ),
    ],
  );
}

Future<BudgetPageResult> _localBudgetPage({
  required int limit,
  required int offset,
  String? search,
  String? categoryId,
  String? budgetPeriod,
  String? status,
}) async {
  final ledger = await localLedger();
  final today = DateTime.now();
  final query = search?.trim().toLowerCase() ?? '';
  final rows = (await offlineStore.rows('budgets')).where((row) {
    if (categoryId != null &&
        categoryId.isNotEmpty &&
        '${row['category_id']}' != categoryId) {
      return false;
    }
    if (budgetPeriod != null &&
        budgetPeriod != 'all' &&
        '${row['period']}' != budgetPeriod) {
      return false;
    }
    if (status != null && status != 'all' && '${row['status']}' != status) {
      return false;
    }
    if (query.isNotEmpty &&
        !'${row['name'] ?? ''}'.toLowerCase().contains(query)) {
      return false;
    }
    return true;
  }).toList();
  final items = rows
      .skip(offset)
      .take(limit)
      .map((row) => BudgetRow.fromJson(ledger.budget(row, today)))
      .toList();
  return BudgetPageResult(items: items, total: rows.length);
}

Future<RecurringSchedulePageResult> _localRecurringPage({
  required int limit,
  required int offset,
  String? kind,
  String? status,
}) async {
  final rows = <Map<String, dynamic>>[];
  for (final row in await localPlanningRows('recurring')) {
    final decorated = await _decorateRecurring(row);
    final type = '${decorated['type'] ?? 'expense'}'.toLowerCase();
    final rowStatus = '${decorated['status'] ?? 'ACTIVE'}'.toUpperCase();
    if (kind != null && kind != 'all' && type != kind.toLowerCase()) continue;
    if (status != null &&
        status != 'all' &&
        rowStatus != status.toUpperCase()) {
      continue;
    }
    rows.add(decorated);
  }
  final items = rows
      .skip(offset)
      .take(limit)
      .map(RecurringScheduleItem.fromJson)
      .toList();
  return RecurringSchedulePageResult(items: items, total: rows.length);
}

Future<Map<String, dynamic>> _decorateRecurring(
  Map<String, dynamic> row,
) async {
  final next = Map<String, dynamic>.from(row);
  final accountId = int.tryParse(
    '${next['sourceAccountId'] ?? next['source_account_id'] ?? ''}',
  );
  final categoryId = int.tryParse(
    '${next['categoryId'] ?? next['category_id'] ?? ''}',
  );
  if (accountId != null) {
    final account = await offlineStore.record('accounts', accountId);
    if (account != null) {
      next['sourceAccountName'] = account['name'];
      next['source_account_name'] = account['name'];
    }
  }
  if (categoryId != null) {
    final category = await offlineStore.record('categories', categoryId);
    if (category != null) {
      next['categoryName'] = category['name'];
      next['category_name'] = category['name'];
      next['categoryIcon'] = category['icon'];
    }
  }
  return next;
}

Map<String, dynamic> _localScheduleAction(
  Map<String, dynamic> current,
  String action,
) {
  final nextRun = '${current['nextRunDate'] ?? current['next_run_date'] ?? ''}';
  final frequency =
      int.tryParse(
        '${current['recurringFrequencyId'] ?? current['recurring_frequency_id'] ?? 3}',
      ) ??
      3;
  final interval =
      int.tryParse(
        '${current['intervalCount'] ?? current['interval_count'] ?? 1}',
      ) ??
      1;
  if (action == 'pause') {
    return {'status': 'PAUSED', '_schedule_action': 'pause'};
  }
  if (action == 'resume') {
    return {'status': 'ACTIVE', '_schedule_action': 'resume'};
  }
  if (action == 'skip') {
    final skipped = _nextRecurringDate(nextRun, frequency, interval);
    final end = '${current['endDate'] ?? current['end_date'] ?? ''}';
    return {
      'nextRunDate': skipped,
      'next_run_date': skipped,
      if (end.isNotEmpty && skipped.compareTo(end) > 0) 'status': 'COMPLETED',
      '_schedule_action': 'skip',
    };
  }
  throw ApiException('Unsupported schedule action', 400);
}

String _nextRecurringDate(String date, int frequencyId, int intervalCount) {
  final current = DateTime.tryParse(date);
  if (current == null) return date;
  final interval = intervalCount < 1 ? 1 : intervalCount;
  late final DateTime next;
  if (frequencyId == 1) {
    next = current.add(Duration(days: interval));
  } else if (frequencyId == 2) {
    next = current.add(Duration(days: 7 * interval));
  } else if (frequencyId == 4) {
    next = DateTime(current.year + interval, current.month, current.day);
  } else {
    final monthEnd = DateTime(current.year, current.month + 1, 0).day;
    final target = DateTime(current.year, current.month + interval, 1);
    final lastDay = DateTime(target.year, target.month + 1, 0).day;
    final day = current.day == monthEnd
        ? lastDay
        : current.day > lastDay
        ? lastDay
        : current.day;
    next = DateTime(target.year, target.month, day);
  }
  return '${next.year.toString().padLeft(4, '0')}-${next.month.toString().padLeft(2, '0')}-${next.day.toString().padLeft(2, '0')}';
}

Future<List<RecurringPaymentItem>> _localUpcomingPayments({
  required int limit,
  required int offset,
}) async {
  final today = DateTime.now();
  final items = <RecurringPaymentItem>[];
  for (final row in await localPlanningRows('recurring')) {
    final decorated = await _decorateRecurring(row);
    final schedule = RecurringScheduleItem.fromJson(decorated);
    if (schedule.status != 'ACTIVE' || schedule.nextRunDate.isEmpty) continue;
    final due = DateTime.tryParse(schedule.nextRunDate);
    final days = due == null
        ? 0
        : DateTime(
            due.year,
            due.month,
            due.day,
          ).difference(DateTime(today.year, today.month, today.day)).inDays;
    items.add(
      RecurringPaymentItem.fromJson({
        'id': schedule.id,
        'name': schedule.description ?? schedule.categoryName,
        'amount': schedule.amount,
        'dueDate': schedule.nextRunDate,
        'daysUntilDue': days,
        'category': schedule.categoryName,
        'categoryIcon': schedule.categoryIcon,
        'createMode': schedule.createMode,
        'sourceAccountId': schedule.sourceAccountId,
        'categoryId': schedule.categoryId,
        'paymentMethodId': schedule.paymentMethodId,
        'destinationId': schedule.destinationId,
        'destinationType': schedule.destinationType,
        'transactionType': schedule.type,
        'description': schedule.description,
        'note': schedule.note,
      }),
    );
  }
  items.sort((a, b) => a.dueDate.compareTo(b.dueDate));
  return items.skip(offset).take(limit).toList();
}

Future<TransactionDetail> _createLocalRecurringTransaction(
  Map<String, dynamic> body, {
  int? heldId,
}) async {
  final txn = await offlineStore.mutate(
    'transactions',
    'create',
    {...body, '_local_only_recurring': true},
    heldId: heldId,
    queue: false,
  );
  final startDate = '${body['start_date'] ?? ''}';
  await writePlanning('recurring', 'create', {
    'sourceAccountId': body['source_account_id'],
    'source_account_id': body['source_account_id'],
    'categoryId': body['category_id'],
    'category_id': body['category_id'],
    'type': body['type'],
    'amount': body['amount'],
    'paymentMethodId': body['payment_method_id'],
    'destinationId': body['destination_id'],
    'destinationType': body['destination_type'],
    'description': body['description'],
    'note': body['note'],
    'recurringFrequencyId': body['recurring_frequency_id'],
    'intervalCount': body['interval_count'],
    'startDate': startDate,
    'endDate': body['end_date'],
    'nextRunDate': startDate,
    'createMode': body['create_mode'] ?? 'AUTO_CREATE',
    'status': 'ACTIVE',
    '_upload_transaction': body,
    '_local_transaction_id': txn['id'],
  });
  return TransactionDetail.fromJson(txn);
}

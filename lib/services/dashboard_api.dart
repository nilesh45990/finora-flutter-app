import 'package:intl/intl.dart';

import '../constants/api.dart';
import '../state/period.dart';
import '../utils/coercion.dart';
import '../utils/number_parsers.dart';
import 'auth_api.dart';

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
  return _dateTime.format(date);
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

  const DashboardSummary({
    required this.totalBalance,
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

    return DashboardSummary(
      totalBalance: metric('totalBalance', 'total_balance'),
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

  const ExpenseOverview({
    required this.start,
    required this.end,
    required this.points,
  });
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

  const InsightFeedPage({
    required this.items,
    required this.total,
    required this.hasMore,
  });
}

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
  });

  factory TxnItem.fromJson(Map<String, dynamic> json) {
    final type = json['type']?.toString() ?? 'expense';
    final note = json['note']?.toString().trim() ?? '';
    final description = json['description']?.toString().trim() ?? '';
    final rawCategory = json['category'];
    final category =
        (json['category_name'] ??
                (rawCategory is Map ? rawCategory['name'] : rawCategory) ??
                '')
            .toString();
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

class BudgetRow {
  final String id;
  final String name;
  final String budgetType;
  final String categoryId;
  final String categoryName;
  final String period;
  final double used;
  final double limit;
  final double progress;
  final double remaining;
  final String startDate;
  final String? endDate;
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
    required this.limit,
    required this.progress,
    required this.remaining,
    this.startDate = '',
    this.endDate,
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
    final progress = limit > 0
        ? (used / limit * 100).clamp(0, 100).toDouble()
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
      limit: limit,
      progress: progress,
      remaining: _num(
        json['remaining_amount'] ?? json['remainingAmount'] ?? limit - used,
      ),
      startDate: (json['start_date'] ?? json['startDate'] ?? '').toString(),
      endDate: (json['end_date'] ?? json['endDate'])?.toString(),
      alertThresholds: thresholds,
      notes: (json['notes'] ?? '').toString(),
      status: (json['status'] ?? 'active').toString(),
      icon: categoryName.isNotEmpty
          ? categoryName.substring(0, 1).toUpperCase()
          : (name.isNotEmpty ? name.substring(0, 1).toUpperCase() : '•'),
      tone: _budgetToneForProgress(progress),
    );
  }
}

class GoalRow {
  final String id;
  final String name;
  final double target;
  final double contributed;
  final double progress;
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
    this.targetDate,
    required this.priority,
    required this.status,
    this.icon,
    this.colorValue,
  });
}

class HealthScore {
  final double? value; // 0..100
  final double? savingsRate;
  final double? budgetDiscipline;
  final double? goalProgress;
  final double? spendingStability;
  final double? financialHabits;

  const HealthScore({
    this.value,
    this.savingsRate,
    this.budgetDiscipline,
    this.goalProgress,
    this.spendingStability,
    this.financialHabits,
  });
}

// ---------------------------------------------------------------------------
// Fetchers (endpoint paths mirror finora-web api modules)
// ---------------------------------------------------------------------------

Future<({List<TxnItem> items, int total})> fetchRecentTransactions({
  required PeriodSelection period,
}) async {
  return _fetchTransactions(period, limit: 5, offset: 0);
}

Future<({List<TxnItem> items, int total})> fetchTransactions({
  required PeriodSelection period,
  required int limit,
  required int offset,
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
    type: type,
    category: category,
    account: account,
    fromAccount: fromAccount,
    destinationType: destinationType,
    destination: destination,
    search: search,
  );
}

Future<List<TxnItem>> fetchAccountTransactions({
  required int relatedAccountId,
  int pageSize = 100,
}) async {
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

Future<({List<TxnItem> items, int total})> _fetchTransactions(
  PeriodSelection period, {
  required int limit,
  required int offset,
  String? type,
  String? category,
  String? account,
  String? fromAccount,
  String? destinationType,
  String? destination,
  String? search,
}) async {
  final params = <String, String>{
    ...period.toQuery(),
    'offset': offset.toString(),
    'limit': limit.toString(),
    if (type != null && type != 'all') 'type': type,
    if (category != null && category.isNotEmpty) 'category': category,
    if (account != null && account.isNotEmpty) 'from_account_id': account,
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
  final items = _asList(_unwrap(body));
  int total = items.length;
  if (body is Map<String, dynamic>) {
    final meta = body['meta'] ?? body['pagination'];
    if (meta is Map<String, dynamic>) {
      final t = meta['total'] ?? meta['total_count'] ?? meta['count'];
      if (t is num) {
        total = t.toInt();
      } else if (t is String) {
        total = int.tryParse(t) ?? total;
      }
    } else if (body['total'] is num) {
      total = (body['total'] as num).toInt();
    }
  }
  return (
    items: items
        .whereType<Map<String, dynamic>>()
        .map(TxnItem.fromJson)
        .toList(),
    total: total,
  );
}

/// GET /api/v1/transactions/:id — full transaction detail.
Future<TransactionDetail> fetchTransaction(String id) async {
  final body = await apiGet('${ApiConfig.apiBase}/api/v1/transactions/$id');
  final data = _unwrap(body);
  if (data is Map<String, dynamic>) return TransactionDetail.fromJson(data);
  throw ApiException('Invalid transaction response', 200);
}

/// PATCH /api/v1/transactions/:id — update a transaction.
/// Fields mirror the web's `UpdateTransactionRequest` (all optional).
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
  if (date != null) body['date'] = date;
  if (editScope != null) body['edit_scope'] = editScope;
  final resp = await apiPatch(
    '${ApiConfig.apiBase}/api/v1/transactions/$id',
    body,
  );
  invalidateApiGetCache('${ApiConfig.apiBase}/api/v1/accounts');
  final data = _unwrap(resp);
  if (data is Map<String, dynamic>) return TransactionDetail.fromJson(data);
  throw ApiException('Invalid update response', 200);
}

/// DELETE /api/v1/transactions/:id — soft-delete a transaction.
Future<void> deleteTransaction(String id, {String? reason}) async {
  final body = <String, dynamic>{};
  if (reason != null && reason.isNotEmpty) body['reason'] = reason;
  await apiDelete(
    '${ApiConfig.apiBase}/api/v1/transactions/$id',
    jsonBody: body.isNotEmpty ? body : null,
  );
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
  const CategoryOption({
    required this.id,
    required this.name,
    required this.type,
    this.icon,
    this.parentCategoryId,
    this.parentName,
    this.isSelectable = true,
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
  const AccountOption({
    required this.id,
    required this.name,
    required this.type,
    required this.balance,
    this.creditLimit,
    this.availableCredit,
    required this.isDefault,
    this.icon,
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
  );

  bool get isSelectable => true;
}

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
  final body = await apiGetCached('${ApiConfig.apiBase}/api/v1/accounts');
  final data = _unwrap(body);
  final list = data is List ? data : _asList(data);
  return list
      .whereType<Map<String, dynamic>>()
      .map(AccountOption.fromJson)
      .toList();
}

Future<List<GoalOption>> fetchGoalOptions() async {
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
Future<TransactionDetail> createTransactionApi({
  required double amount,
  required String type,
  required String note,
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
}) async {
  final body = <String, dynamic>{
    'amount': amount,
    'type': type,
    'note': note,
    'date': date,
  };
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
  final resp = await apiPost('${ApiConfig.apiBase}/api/v1/transactions', body);
  invalidateApiGetCache('${ApiConfig.apiBase}/api/v1/accounts');
  final data = _unwrap(resp);
  if (data is Map<String, dynamic>) return TransactionDetail.fromJson(data);
  throw ApiException('Invalid create response', 201);
}

Future<DashboardSummary> fetchSummary({required PeriodSelection period}) async {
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
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/dashboard/expense-overview?${_pq(period)}$extra',
  );
  final data = _unwrap(body);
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
  );
}

Future<CategoryData> fetchExpenseCategories({
  required PeriodSelection period,
}) async {
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/dashboard/expense-category?${_pq(period)}',
  );
  final data = _unwrap(body);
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
  final top = normalized.take(5).toList();
  return CategoryData(total: total, items: top);
}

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

Future<List<RecurringPaymentItem>> fetchUpcomingPayments({
  int limit = 4,
}) async {
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/dashboard/upcoming-bills?limit=$limit',
  );
  final data = _unwrap(body);
  return _asList(data)
      .whereType<Map<String, dynamic>>()
      .map(RecurringPaymentItem.fromJson)
      .toList();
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
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/budgets?${Uri(queryParameters: params).query}',
  );
  final items = _asList(_unwrap(body))
      .whereType<Map<String, dynamic>>()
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
    limit: 4,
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
  await apiDelete('${ApiConfig.apiBase}/api/v1/budgets/$id');
}

Future<List<GoalRow>> fetchGoals() async {
  final body = await apiGet('${ApiConfig.apiBase}/api/v1/goals');
  final data = _unwrap(body);
  final raw = data is List ? data : _asList(data);
  final goals = <GoalRow>[];
  for (final g in raw) {
    if (g is! Map<String, dynamic>) continue;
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
  return goals.take(3).toList();
}

double? _optNum(Map<String, dynamic> json, String camel, String snake) {
  final raw = json[camel] ?? json[snake];
  if (raw == null) return null;
  final n = raw is num ? raw.toDouble() : double.tryParse('$raw');
  if (n == null || n.isNaN) return null;
  return n;
}

Future<HealthScore?> fetchHealthScore({required PeriodSelection period}) async {
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/financial-health-score?${_pq(period)}',
  );
  final data = _unwrap(body);
  Map<String, dynamic>? row;
  if (data is List) {
    for (final e in data) {
      if (e is Map<String, dynamic>) {
        row = e;
        break;
      }
    }
  } else if (data is Map<String, dynamic>) {
    row = data;
  }
  if (row == null) return null;
  double? clamp100(double? v) => v?.clamp(0, 100).toDouble();
  double? clampMax(double? v, double max) => v?.clamp(0, max).toDouble();
  return HealthScore(
    value: clamp100(
      _optNum(row, 'finalFinancialHealthScore', 'final_financial_health_score'),
    ),
    savingsRate: clampMax(
      _optNum(row, 'savingsRateComponent', 'savings_rate_component'),
      30,
    ),
    budgetDiscipline: clampMax(
      _optNum(row, 'budgetDisciplineComponent', 'budget_discipline_component'),
      25,
    ),
    goalProgress: clampMax(
      _optNum(row, 'goalProgressComponent', 'goal_progress_component'),
      20,
    ),
    spendingStability: clampMax(
      _optNum(
        row,
        'spendingStabilityComponent',
        'spending_stability_component',
      ),
      15,
    ),
    financialHabits: clampMax(
      _optNum(row, 'financialHabitsComponent', 'financial_habits_component'),
      10,
    ),
  );
}

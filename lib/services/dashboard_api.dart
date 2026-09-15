import 'package:intl/intl.dart';

import '../constants/api.dart';
import '../state/period.dart';
import 'auth_api.dart';

/// Port of finora-web/src/api/dashboard.ts (+ transactions/budgets/goals
/// shapes used by Dashboard.tsx). All responses are unwrapped from `{data}`
/// and coerced defensively, mirroring the web client.

/// Query string for the global period (mirrors `periodParams` in web).
String _pq(PeriodSelection period) => Uri(
      queryParameters: {...period.toQuery()},
    ).query;

double _num(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim()) ?? 0;
  return 0;
}

dynamic _unwrap(dynamic body) {
  if (body is Map<String, dynamic> && body['data'] != null) {
    return body['data'];
  }
  return body;
}

List<dynamic> _asList(dynamic value) {
  if (value is List) return value;
  if (value is Map<String, dynamic>) {
    for (final key in ['items', 'categories', 'results']) {
      if (value[key] is List) return value[key] as List;
    }
  }
  return const [];
}

// ---------------------------------------------------------------------------
// Formatting (mirrors formatters in Dashboard.tsx)
// ---------------------------------------------------------------------------

final NumberFormat _inr =
    NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);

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
  if (daysUntilDue <= 0) return 'Due today';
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
  final double changePercent;

  const DashboardMetric({
    required this.value,
    required this.previousValue,
    required this.changePercent,
  });

  factory DashboardMetric.fromJson(Map<String, dynamic> json) {
    return DashboardMetric(
      value: _num(json['value']),
      previousValue: _num(json['previousValue'] ?? json['previous_value']),
      changePercent: _num(json['changePercent'] ?? json['change_percent']),
    );
  }
}

class DashboardSummary {
  final DashboardMetric totalBalance;
  final DashboardMetric totalIncome;
  final DashboardMetric totalExpenses;
  final DashboardMetric totalSavings;
  final DashboardMetric savingsRate;

  const DashboardSummary({
    required this.totalBalance,
    required this.totalIncome,
    required this.totalExpenses,
    required this.totalSavings,
    required this.savingsRate,
  });

  factory DashboardSummary.fromJson(Map<String, dynamic> json) {
    DashboardMetric metric(String camel, String snake) {
      final raw = json[camel] ?? json[snake];
      if (raw is Map<String, dynamic>) return DashboardMetric.fromJson(raw);
      return const DashboardMetric(value: 0, previousValue: 0, changePercent: 0);
    }

    return DashboardSummary(
      totalBalance: metric('totalBalance', 'total_balance'),
      totalIncome: metric('totalIncome', 'total_income'),
      totalExpenses: metric('totalExpenses', 'total_expenses'),
      totalSavings: metric('totalSavings', 'total_savings'),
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

  const CategoryItem({
    required this.id,
    required this.name,
    required this.amount,
    required this.percentage,
    required this.colorValue,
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
  final String tone; // red | green | blue
  final String title;
  final String message;
  final String? action;

  const InsightItem({
    required this.tone,
    required this.title,
    required this.message,
    this.action,
  });

  factory InsightItem.fromJson(Map<String, dynamic> json) {
    final rawTone = json['tone']?.toString() ?? '';
    final tone = (rawTone == 'critical' || rawTone == 'warning')
        ? 'red'
        : rawTone == 'positive'
            ? 'green'
            : 'blue';
    return InsightItem(
      tone: tone,
      title: json['title']?.toString() ?? '',
      message: json['explanation']?.toString() ?? json['message']?.toString() ?? '',
      action: json['action']?.toString(),
    );
  }
}

class TxnItem {
  final String id;
  final String type; // income | expense | transfer
  final double amount;
  final String title;
  final String date;

  const TxnItem({
    required this.id,
    required this.type,
    required this.amount,
    required this.title,
    required this.date,
  });

  factory TxnItem.fromJson(Map<String, dynamic> json) {
    final type = json['type']?.toString() ?? 'expense';
    final note = json['note']?.toString() ?? '';
    final category = json['category']?.toString() ?? '';
    final label = type == 'income'
        ? 'Income'
        : type == 'expense'
            ? 'Expense'
            : 'Transfer';
    final rawDate = json['date'];
    String dateStr = rawDate?.toString() ?? '';
    if (dateStr.isNotEmpty) {
      final ts = int.tryParse(dateStr);
      if (ts != null) dateStr = DateTime.fromMillisecondsSinceEpoch(ts).toIso8601String();
    }
    return TxnItem(
      id: '${json['id'] ?? ''}',
      type: type,
      amount: _num(json['amount']),
      title: note.isNotEmpty ? note : (category.isNotEmpty ? category : label),
      date: dateStr,
    );
  }
}

class BillItem {
  final String id;
  final String name;
  final double amount;
  final String dueDate;
  final int daysUntilDue;
  final String category;
  final String? categoryIcon;

  const BillItem({
    required this.id,
    required this.name,
    required this.amount,
    required this.dueDate,
    required this.daysUntilDue,
    required this.category,
    this.categoryIcon,
  });

  factory BillItem.fromJson(Map<String, dynamic> json) {
    final days = json['daysUntilDue'] ?? json['days_until_due'] ?? 0;
    return BillItem(
      id: '${json['id'] ?? ''}',
      name: json['name']?.toString() ?? '',
      amount: _num(json['amount']),
      dueDate: json['dueDate']?.toString() ?? json['due_date']?.toString() ?? '',
      daysUntilDue: days is num ? days.toInt() : int.tryParse('$days') ?? 0,
      category: json['category']?.toString() ?? '',
      categoryIcon: json['categoryIcon']?.toString() ??
          json['category_icon']?.toString(),
    );
  }
}

class BudgetRow {
  final String id;
  final String name;
  final double used;
  final double limit;
  final double progress;
  final double remaining;
  final String icon;
  final String tone; // green | red | blue | orange

  const BudgetRow({
    required this.id,
    required this.name,
    required this.used,
    required this.limit,
    required this.progress,
    required this.remaining,
    required this.icon,
    required this.tone,
  });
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
}) async {
  return _fetchTransactions(period, limit: limit, offset: offset);
}

Future<({List<TxnItem> items, int total})> _fetchTransactions(
  PeriodSelection period, {
  required int limit,
  required int offset,
}) async {
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/transactions?${_pq(period)}&offset=$offset&limit=$limit',
  );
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
    items: items.whereType<Map<String, dynamic>>().map(TxnItem.fromJson).toList(),
    total: total,
  );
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

Future<CategoryData> fetchExpenseCategories({required PeriodSelection period}) async {
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/dashboard/expense-category?${_pq(period)}',
  );
  final data = _unwrap(body);
  final map = data is Map<String, dynamic> ? data : <String, dynamic>{};
  final raw = _asList(data is List ? data : (map['items'] ?? map['categories'] ?? data));
  final normalized = <CategoryItem>[];
  for (var i = 0; i < raw.length; i++) {
    final item = raw[i];
    if (item is! Map<String, dynamic>) continue;
    final name = (item['name'] ?? item['label'] ?? item['category'] ?? 'Category ${i + 1}').toString();
    if (name.trim().isEmpty) continue;
    final amount = _num(item['amount'] ?? item['total'] ?? item['value']);
    final pct = _num(item['percentage'] ?? item['percent'] ?? item['share']);
    normalized.add(CategoryItem(
      id: (item['id'] ?? name).toString(),
      name: name,
      amount: amount,
      percentage: pct,
      colorValue: _parseColor(
        item['color']?.toString(),
        defaultCategoryColors[i % defaultCategoryColors.length],
      ),
    ));
  }
  normalized.sort((a, b) => b.amount.compareTo(a.amount));
  final total = _num(map['total'] ?? map['amount']) > 0
      ? _num(map['total'] ?? map['amount'])
      : normalized.fold<double>(0, (sum, e) => sum + e.amount);
  final top = normalized.take(5).toList();
  final fixed = top
      .map((e) => CategoryItem(
            id: e.id,
            name: e.name,
            amount: e.amount,
            percentage: e.percentage > 0
                ? e.percentage
                : (total > 0 ? (e.amount / total) * 100 : 0),
            colorValue: e.colorValue,
          ))
      .toList();
  return CategoryData(total: total, items: fixed);
}

Future<List<InsightItem>> fetchInsights({required PeriodSelection period}) async {
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/insights?${_pq(period)}&limit=3&offset=0',
  );
  final data = _unwrap(body);
  final items = data is Map<String, dynamic> ? _asList(data['items']) : _asList(data);
  return items.whereType<Map<String, dynamic>>().map(InsightItem.fromJson).toList();
}

Future<List<BillItem>> fetchUpcomingBills() async {
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/dashboard/upcoming-bills?limit=4',
  );
  final data = _unwrap(body);
  return _asList(data).whereType<Map<String, dynamic>>().map(BillItem.fromJson).toList();
}

const List<String> _budgetTones = ['green', 'red', 'blue', 'orange'];

Future<List<BudgetRow>> fetchBudgets({required PeriodSelection period}) async {
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/budgets?${_pq(period)}&limit=4&status=active',
  );
  final raw = _asList(_unwrap(body)).take(4).toList();
  final rows = <BudgetRow>[];
  for (var i = 0; i < raw.length; i++) {
    final b = raw[i];
    if (b is! Map<String, dynamic>) continue;
    final used = _num(b['spent_amount'] ?? b['spent'] ?? b['used']);
    final limit = _num(b['amount'] ?? b['limit']);
    final progress = limit > 0 ? (used / limit * 100).clamp(0, 100).toDouble() : 0.0;
    final name = (b['name'] ?? b['category_name'] ?? 'Budget ${i + 1}').toString();
    String icon = '•';
    final cat = b['category'];
    if (cat is Map && cat['name']?.toString().isNotEmpty == true) {
      icon = cat['name'].toString()[0];
    } else if (name.isNotEmpty) {
      icon = name[0];
    }
    rows.add(BudgetRow(
      id: '${b['id'] ?? i}',
      name: name,
      used: used,
      limit: limit,
      progress: progress,
      remaining: _num(b['remaining_amount'] ?? (limit - used).clamp(0, double.infinity)),
      icon: icon,
      tone: _budgetTones[i % _budgetTones.length],
    ));
  }
  return rows;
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
    final achieved = _num(g['achieved_contribution'] ?? g['achievedContribution']);
    final progress = achieved > 0
        ? achieved.clamp(0, 100).toDouble()
        : (target > 0 ? (contributed / target * 100).clamp(0, 100).toDouble() : 0.0);
    goals.add(GoalRow(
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
    ));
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
  double? clampMax(double? v, double max) =>
      v?.clamp(0, max).toDouble();
  return HealthScore(
    value: clamp100(_optNum(row, 'finalFinancialHealthScore', 'final_financial_health_score')),
    savingsRate: clampMax(_optNum(row, 'savingsRateComponent', 'savings_rate_component'), 30),
    budgetDiscipline:
        clampMax(_optNum(row, 'budgetDisciplineComponent', 'budget_discipline_component'), 25),
    goalProgress: clampMax(_optNum(row, 'goalProgressComponent', 'goal_progress_component'), 20),
    spendingStability:
        clampMax(_optNum(row, 'spendingStabilityComponent', 'spending_stability_component'), 15),
    financialHabits:
        clampMax(_optNum(row, 'financialHabitsComponent', 'financial_habits_component'), 10),
  );
}

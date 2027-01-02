import 'dart:math' as math;

import '../state/period.dart';
import '../utils/coercion.dart';
import '../utils/number_parsers.dart';
import 'offline_store.dart';

const _liquidAccountTypes = {'bank', 'cash', 'wallet'};
const _creditCardType = 'credit_card';
const _accountDestination = 'ACCOUNT';
const _goalDestination = 'GOAL';
const _liabilityDestination = 'LIABILITY';
const _uncategorized = 'Uncategorized';
const _uncategorizedId = 0;
const _paceTolerancePoints = 1;
const _maxDailyBucketDays = 31;
const _maxWeeklyBucketDays = 180;
const _overviewMonthsBack = {'last_3_months': 2, 'last_6_months': 5};

/// Inclusive period bounds and the comparison period used by server reports.
class LocalPeriod {
  final DateTime start;
  final DateTime end;
  final DateTime previousStart;
  final DateTime previousEnd;

  const LocalPeriod._(
    this.start,
    this.end,
    this.previousStart,
    this.previousEnd,
  );

  factory LocalPeriod.of(PeriodSelection period) {
    if (period.mode == PeriodMode.month) {
      final start = _parseDay('${period.month}-01');
      return LocalPeriod._(
        start,
        DateTime.utc(start.year, start.month + 1, 0),
        DateTime.utc(start.year, start.month - 1),
        _addDays(start, -1),
      );
    }
    final start = _parseDay(period.fromDate);
    final end = _parseDay(period.toDate);
    return LocalPeriod._(
      start,
      end,
      _addDays(start, -_inclusiveDays(start, end)),
      _addDays(start, -1),
    );
  }
}

// Calendar days use UTC so daylight saving cannot shorten or lengthen them.
DateTime _parseDay(String value) {
  final date = DateTime.parse(value.substring(0, 10));
  return DateTime.utc(date.year, date.month, date.day);
}

DateTime _addDays(DateTime day, int count) =>
    DateTime.utc(day.year, day.month, day.day + count);

int _inclusiveDays(DateTime start, DateTime end) =>
    end.difference(start).inDays + 1;

DateTime _earlier(DateTime a, DateTime b) => a.isBefore(b) ? a : b;

DateTime _monthDay(int year, int month, int day) => DateTime.utc(
  year,
  month,
  math.min(day, DateTime.utc(year, month + 1, 0).day),
);

double _round(double value) => (value * 100).roundToDouble() / 100;

/// Whether an account already existed at the end of [day] on this device.
bool accountExistedBy(Json account, DateTime day) =>
    parseDouble(account['created_at']) <
    DateTime(day.year, day.month, day.day + 1).millisecondsSinceEpoch;

class _Posting {
  final String day;
  final String type;
  final double amount;
  final int source;
  final String? sourceType;
  final String? destinationType;
  final int? destination;
  final String? destinationAccountType;
  final int categoryId;
  final String? categoryName;
  final bool excludedFromBudget;

  const _Posting({
    required this.day,
    required this.type,
    required this.amount,
    required this.source,
    required this.sourceType,
    required this.destinationType,
    required this.destination,
    required this.destinationAccountType,
    required this.categoryId,
    required this.categoryName,
    required this.excludedFromBudget,
  });

  bool get toLiability => destinationType == _liabilityDestination;
  // Loan and EMI payments reduce debt, so they are not spending.
  bool get isSpending => type == 'expense' && !toLiability;
  bool get fromLiquid => _liquidAccountTypes.contains(sourceType);
  bool get isInternal =>
      type == 'transfer' &&
      _liquidAccountTypes.contains(destinationAccountType);
  bool get isOutflow =>
      fromLiquid && (type == 'expense' || (type == 'transfer' && !isInternal));
  bool get isDebtPayment =>
      fromLiquid &&
      ((toLiability && type != 'income') ||
          (type == 'transfer' && destinationAccountType == _creditCardType));
}

class _Totals {
  double income = 0;
  double expense = 0;
  double outflow = 0;
  double cashSpending = 0;
  double creditSpending = 0;
  double debtPayments = 0;
  double internalTransfers = 0;

  double get savings => income - expense;
  double get netCashFlow => income - outflow;
  double get otherOutflow =>
      math.max(0, _round(outflow - cashSpending - debtPayments));
  double get savingsRate => income > 0 ? savings / income * 100 : 0;
  double get cashRetention => income > 0 ? netCashFlow / income * 100 : 0;
}

/// Calculates reports from the device's accounts, categories and transactions.
/// The rules mirror the server's daily rollups, so both show the same figures.
class LocalLedger {
  final List<Json> accounts;
  final Map<int, Json> _categories;
  final List<_Posting> _postings;

  LocalLedger._(this.accounts, this._categories, this._postings);

  factory LocalLedger(
    List<Json> accounts,
    List<Json> categories,
    List<Json> transactions,
  ) {
    final accountTypes = {
      for (final account in accounts)
        parseInt(account['id']): '${account['type']}',
    };
    final postings = <_Posting>[];
    for (final row in transactions) {
      final type = '${row['type']}';
      final destinationType = row['destination_type']?.toString();
      // Goal contributions track progress and do not move money.
      if (type == 'transfer' && destinationType == _goalDestination) continue;
      final source = parseInt(row['source_account_id']);
      final destination = parseOptionalInt(row['destination_id']);
      postings.add(
        _Posting(
          day: _transactionDay(row),
          type: type,
          amount: parseDouble(row['amount']),
          source: source,
          sourceType: accountTypes[source],
          destinationType: destinationType,
          destination: destination,
          destinationAccountType: destinationType == _accountDestination
              ? accountTypes[destination]
              : null,
          categoryId: parseInt(row['category_id'], fallback: _uncategorizedId),
          categoryName: row['category']?.toString(),
          excludedFromBudget:
              parseOptionalBool(row['exclude_from_budget']) == true,
        ),
      );
    }
    return LocalLedger._(accounts, {
      for (final category in categories) parseInt(category['id']): category,
    }, postings);
  }

  static String _transactionDay(Json row) {
    final saved = row['local_transaction_date']?.toString() ?? '';
    return saved.length >= 10
        ? saved.substring(0, 10)
        : formatDateOnly(
            DateTime.fromMillisecondsSinceEpoch(parseInt(row['date'])),
          );
  }

  Iterable<_Posting> _between(DateTime start, DateTime end) {
    final from = formatDateOnly(start);
    final to = formatDateOnly(end);
    return _postings.where(
      (posting) =>
          posting.day.compareTo(from) >= 0 && posting.day.compareTo(to) <= 0,
    );
  }

  _Totals _totals(DateTime start, DateTime end) {
    final totals = _Totals();
    for (final posting in _between(start, end)) {
      final amount = posting.amount;
      if (posting.type == 'income') totals.income += amount;
      if (posting.isSpending) {
        totals.expense += amount;
        if (posting.fromLiquid) totals.cashSpending += amount;
        if (posting.sourceType == _creditCardType) {
          totals.creditSpending += amount;
        }
      }
      if (posting.isOutflow) totals.outflow += amount;
      if (posting.isDebtPayment) totals.debtPayments += amount;
      if (posting.isInternal) totals.internalTransfers += amount;
    }
    return totals;
  }

  Map<int, double> _balancesAt(DateTime day) {
    final cutoff = formatDateOnly(day);
    final balances = {
      for (final account in accounts)
        parseInt(account['id']): parseDouble(account['balance']),
    };
    void add(int? id, double amount) {
      final balance = balances[id];
      if (id != null && balance != null) balances[id] = balance + amount;
    }

    for (final posting in _postings) {
      if (posting.day.compareTo(cutoff) > 0) continue;
      add(
        posting.source,
        posting.type == 'income' ? posting.amount : -posting.amount,
      );
      if (posting.type == 'transfer' &&
          posting.destinationType == _accountDestination) {
        add(posting.destination, posting.amount);
      }
    }
    return balances;
  }

  double _liquidBalance(DateTime day, {DateTime? accountsBy}) {
    final balances = _balancesAt(day);
    var total = 0.0;
    for (final account in accounts) {
      if (_liquidAccountTypes.contains(account['type']) &&
          accountExistedBy(account, accountsBy ?? day)) {
        total += balances[parseInt(account['id'])] ?? 0;
      }
    }
    return _round(total);
  }

  double _cardDebt(DateTime day) {
    final balances = _balancesAt(day);
    var total = 0.0;
    for (final account in accounts) {
      if (account['type'] == _creditCardType &&
          accountExistedBy(account, day)) {
        total += math.max(0, -(balances[parseInt(account['id'])] ?? 0));
      }
    }
    return _round(total);
  }

  Json summary(PeriodSelection selection, {Json? safeToSpend}) {
    final period = LocalPeriod.of(selection);
    final current = _totals(period.start, period.end);
    final previous = _totals(period.previousStart, period.previousEnd);
    Json metric(double value, double before) => {
      'value': value,
      'previousValue': before,
      'changePercent': before == 0
          ? (value == 0 ? 0.0 : null)
          : (value - before) / before.abs() * 100,
    };

    Json total(double Function(_Totals totals) read) =>
        metric(_round(read(current)), _round(read(previous)));
    Json rate(double Function(_Totals totals) read) =>
        metric(read(current), read(previous));
    return {
      'totalBalance': metric(
        _liquidBalance(period.end),
        _liquidBalance(period.previousEnd),
      ),
      'openingBalance': _liquidBalance(
        period.previousEnd,
        accountsBy: period.end,
      ),
      'totalIncome': total((totals) => totals.income),
      'totalExpenses': total((totals) => totals.expense),
      'accountOutflow': total((totals) => totals.outflow),
      'cashSpending': total((totals) => totals.cashSpending),
      'creditSpending': total((totals) => totals.creditSpending),
      'debtPayments': total((totals) => totals.debtPayments),
      'otherOutflow': total((totals) => totals.otherOutflow),
      'internalTransfers': total((totals) => totals.internalTransfers),
      'netCashFlow': total((totals) => totals.netCashFlow),
      'cashRetentionRate': rate((totals) => totals.cashRetention),
      'totalSavings': total((totals) => totals.savings),
      'totalLiabilities': metric(
        _cardDebt(period.end),
        _cardDebt(period.previousEnd),
      ),
      'savingsRate': rate((totals) => totals.savingsRate),
      'safeToSpend': safeToSpend,
    };
  }

  Json expenseOverview(PeriodSelection selection, String overviewPeriod) {
    final period = LocalPeriod.of(selection);
    final custom = selection.mode == PeriodMode.range;
    final monthsBack = _overviewMonthsBack[overviewPeriod];
    final start = custom
        ? period.start
        : overviewPeriod == 'this_year'
        ? DateTime.utc(period.start.year)
        : DateTime.utc(
            period.start.year,
            period.start.month - (monthsBack ?? 0),
          );
    final days = _inclusiveDays(start, period.end);
    final bucket = custom
        ? days <= _maxDailyBucketDays
              ? 'day'
              : days <= _maxWeeklyBucketDays
              ? 'week'
              : 'month'
        : overviewPeriod == 'this_month'
        ? 'week'
        : 'month';

    final income = <String, double>{};
    final expense = <String, double>{};
    for (final posting in _between(start, period.end)) {
      final totals = posting.type == 'income'
          ? income
          : posting.isSpending
          ? expense
          : null;
      totals?.update(
        posting.day,
        (total) => total + posting.amount,
        ifAbsent: () => posting.amount,
      );
    }
    var incomeTotal = 0.0;
    var expenseTotal = 0.0;
    final points = <Json>[];
    for (var index = 0; index < days; index++) {
      final date = _addDays(start, index);
      final day = formatDateOnly(date);
      incomeTotal += income[day] ?? 0;
      expenseTotal += expense[day] ?? 0;
      final isLast = index == days - 1;
      final included = switch (bucket) {
        'day' => true,
        'week' => index % DateTime.daysPerWeek == 0 || isLast,
        _ => isLast || _addDays(date, 1).day == 1,
      };
      if (!included) continue;
      points.add({
        'date': day,
        'income': _round(incomeTotal),
        'expenses': _round(expenseTotal),
      });
    }
    return {
      'bucket': bucket,
      'range': {
        'start': formatDateOnly(start),
        'end': formatDateOnly(period.end),
      },
      'points': points,
    };
  }

  /// Spending grouped under each parent category, largest first.
  List<Json> expenseCategories(PeriodSelection selection) {
    final period = LocalPeriod.of(selection);
    final amounts = <int, double>{};
    final names = <int, String?>{};
    for (final posting in _between(period.start, period.end)) {
      if (!posting.isSpending) continue;
      final parentId = parseOptionalInt(
        _categories[posting.categoryId]?['parent_category_id'],
      );
      final id = _categories.containsKey(parentId)
          ? parentId!
          : posting.categoryId;
      amounts[id] = (amounts[id] ?? 0) + posting.amount;
      // Deleted categories are not in the snapshot; use the transaction's copy.
      names[id] ??=
          _categories[id]?['name']?.toString() ?? posting.categoryName;
    }
    final total = amounts.values.fold<double>(0, (sum, value) => sum + value);
    final rows = [
      for (final MapEntry(key: id, value: amount) in amounts.entries)
        if (amount > 0)
          <String, dynamic>{
            'category': id == _uncategorizedId
                ? _uncategorized
                : names[id] ?? _uncategorized,
            'icon': _categories[id]?['icon'],
            'color_code': _categories[id]?['color_code'],
            'expense': _round(amount),
            'percentage': _round(amount * 100 / total),
          },
    ];
    rows.sort(
      (a, b) => (b['expense'] as double).compareTo(a['expense'] as double),
    );
    return rows;
  }

  ({double counted, double excluded}) _budgetUse(
    Json budget,
    DateTime start,
    DateTime end,
  ) {
    final budgetCategory = parseInt(budget['category_id']);
    final type = '${budget['budget_type'] ?? 'expense'}';
    var counted = 0.0;
    var excluded = 0.0;
    for (final posting in _between(start, end)) {
      final matches =
          posting.categoryId == budgetCategory ||
          parseOptionalInt(
                _categories[posting.categoryId]?['parent_category_id'],
              ) ==
              budgetCategory;
      if (!matches) continue;
      if (type != 'expense') {
        if (posting.type == type) counted += posting.amount;
      } else if (posting.isSpending) {
        if (posting.excludedFromBudget) {
          excluded += posting.amount;
        } else {
          counted += posting.amount;
        }
      }
    }
    return (counted: _round(counted), excluded: _round(excluded));
  }

  /// Applies this device's transactions to a saved budget for its live cycle.
  Json budget(Json budget, DateTime today) {
    final day = _parseDay(formatDateOnly(today));
    final cycle = _budgetCycle(budget, day);
    final asOf = _earlier(day, cycle.end);
    final use = _budgetUse(budget, cycle.start, asOf);
    final amount = parseDouble(budget['amount']);
    final elapsed = math.max(0, _inclusiveDays(cycle.start, asOf));
    final days = math.max(0, _inclusiveDays(cycle.start, cycle.end));
    final daysRemaining = math.max(0, days - elapsed);
    final remaining = _round(amount - use.counted);
    final elapsedShare = days > 0 ? elapsed / days : 0.0;
    final utilization = amount > 0 ? use.counted / amount * 100 : 0.0;
    final projected = elapsed > 0 ? use.counted / elapsed * days : 0.0;
    final pace = utilization - elapsedShare * 100;
    return {
      ...budget,
      'spent_amount': use.counted,
      'excluded_amount': use.excluded,
      'actual_amount': _round(use.counted + use.excluded),
      'remaining_amount': remaining,
      'over_by': math.max(0.0, -remaining),
      'cycle_start': formatDateOnly(cycle.start),
      'cycle_end': formatDateOnly(cycle.end),
      'as_of_date': formatDateOnly(asOf),
      'elapsed_days': elapsed,
      'total_days': days,
      'days_remaining': daysRemaining,
      'utilization_percentage': _round(utilization),
      'elapsed_percentage': _round(elapsedShare * 100),
      'daily_allowance': daysRemaining > 0
          ? _round(math.max(0.0, remaining) / daysRemaining)
          : 0.0,
      'expected_spend_to_date': _round(amount * elapsedShare),
      'pace_variance': _round(use.counted - amount * elapsedShare),
      'projected_spend': _round(projected),
      'projected_variance': _round(projected - amount),
      'pace_status': pace > _paceTolerancePoints
          ? 'OVER_PACE'
          : pace < -_paceTolerancePoints
          ? 'UNDER_PACE'
          : 'ON_PACE',
    };
  }

  /// Updates a saved estimate with the balance and budgets on this device.
  /// Recurring bills and the next income date still come from the server copy.
  Json? safeToSpend(Json? saved, List<Json>? budgets, DateTime today) {
    final horizonText = saved?['horizonDate']?.toString() ?? '';
    if (saved == null || horizonText.length < 10) return null;
    final day = _parseDay(formatDateOnly(today));
    final horizon = _parseDay(horizonText);
    // Once the horizon has passed, the saved bills no longer describe it.
    if (horizon.isBefore(day)) return null;
    final available = _liquidBalance(day);
    final commitments = parseDouble(saved['upcomingCommitments']);
    final reserve = budgets == null
        ? parseDouble(saved['budgetReserve'])
        : _round(
            budgets.fold<double>(
              0,
              (total, budget) => total + _budgetReserve(budget, day, horizon),
            ),
          );
    final amount = _round(available - commitments - reserve);
    return {
      ...saved,
      'amount': math.max(0.0, amount),
      'shortfall': math.max(0.0, -amount),
      'availableBalance': available,
      'budgetReserve': reserve,
      'asOfDate': formatDateOnly(day),
      'daysCovered': _inclusiveDays(day, horizon),
    };
  }

  double _budgetReserve(Json budget, DateTime today, DateTime horizon) {
    final end = _budgetEnd(budget);
    if (budget['budget_type'] != 'expense' ||
        budget['status'] != 'active' ||
        _parseDay('${budget['start_date']}').isAfter(today) ||
        (end != null && end.isBefore(today))) {
      return 0;
    }
    final cycle = _budgetCycle(budget, today);
    final remaining =
        parseDouble(budget['amount']) -
        _budgetUse(budget, cycle.start, today).counted;
    final reserveDays = _inclusiveDays(today, _earlier(cycle.end, horizon));
    if (remaining <= 0 || reserveDays <= 0) return 0;
    final remainingDays = math.max(1, _inclusiveDays(today, cycle.end));
    return math.min(remaining, remaining / remainingDays * reserveDays);
  }
}

DateTime? _budgetEnd(Json budget) {
  final end = budget['end_date']?.toString() ?? '';
  return end.isEmpty ? null : _parseDay(end);
}

/// Mirrors the server's budget_cycle_start and budget_cycle_end functions.
({DateTime start, DateTime end}) _budgetCycle(Json budget, DateTime day) {
  final start = _parseDay('${budget['start_date']}');
  final limit = _budgetEnd(budget);
  final reference = _earlier(day.isBefore(start) ? start : day, limit ?? day);

  ({DateTime start, DateTime end}) repeating(int monthStep) {
    DateTime occurrence(int months) =>
        _monthDay(start.year, start.month + months, start.day);
    final elapsedMonths =
        (reference.year - start.year) * DateTime.monthsPerYear +
        (monthStep == 1 ? reference.month - start.month : 0);
    var cycleStart = occurrence(elapsedMonths);
    var cycleMonths = elapsedMonths;
    if (cycleStart.isAfter(reference)) {
      cycleMonths -= monthStep;
      cycleStart = occurrence(cycleMonths);
    }
    if (cycleStart.isBefore(start)) {
      cycleStart = start;
      cycleMonths = 0;
    }
    return (
      start: cycleStart,
      end: _addDays(occurrence(cycleMonths + monthStep), -1),
    );
  }

  final cycle = switch ('${budget['period']}') {
    'weekly' => () {
      final weeks = reference.difference(start).inDays ~/ DateTime.daysPerWeek;
      final cycleStart = _addDays(start, weeks * DateTime.daysPerWeek);
      return (
        start: cycleStart,
        end: _addDays(cycleStart, DateTime.daysPerWeek - 1),
      );
    }(),
    'monthly' => repeating(1),
    'yearly' => repeating(DateTime.monthsPerYear),
    _ => (start: start, end: limit ?? day),
  };
  return (
    start: cycle.start,
    end: limit == null ? cycle.end : _earlier(cycle.end, limit),
  );
}

({String? owner, int revision, Future<LocalLedger> ledger})? _loaded;

/// Loads the ledger once per local change and shares it between reports.
Future<LocalLedger> localLedger() {
  final owner = offlineStore.owner;
  final revision = offlineStore.revision.value;
  final loaded = _loaded;
  if (loaded != null && loaded.owner == owner && loaded.revision == revision) {
    return loaded.ledger;
  }
  final ledger = () async {
    return LocalLedger(
      await offlineStore.rows('accounts'),
      await offlineStore.rows('categories'),
      await offlineStore.rows('transactions'),
    );
  }();
  _loaded = (owner: owner, revision: revision, ledger: ledger);
  return ledger;
}

/// Saved-copy keys for the server inputs of the safe-to-spend estimate.
String currentSummaryPath() => 'dashboard/summary?month=${currentMonthToken()}';
String currentBudgetsPath() =>
    'budgets?limit=100&month=${currentMonthToken()}&offset=0&status=active';

Future<Json> localDashboardSummary(PeriodSelection period) async {
  final ledger = await localLedger();
  final savedSummary = coerceRecord(
    await offlineStore.savedResponse(currentSummaryPath()),
  );
  final savedBudgets = await offlineStore.initialized
      ? await offlineStore.rows('budgets')
      : await offlineStore.savedResponse(currentBudgetsPath());
  return ledger.summary(
    period,
    safeToSpend: ledger.safeToSpend(
      coerceRecord(savedSummary?['safeToSpend']),
      savedBudgets == null
          ? null
          : coerceList(savedBudgets).whereType<Json>().toList(),
      DateTime.now(),
    ),
  );
}

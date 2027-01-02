import '../constants/api.dart';
import '../offline/local_reports.dart';
import '../offline/offline_store.dart';
import '../state/period.dart';
import '../utils/coercion.dart';
import '../utils/number_parsers.dart';
import 'auth_api.dart';

const List<String> accountTypes = [
  'bank',
  'cash',
  'wallet',
  'credit_card',
  'investment',
];

class AccountPeriodRange {
  final String from;
  final String to;

  const AccountPeriodRange({required this.from, required this.to});

  factory AccountPeriodRange.fromJson(dynamic value) {
    final json = value is Map<String, dynamic>
        ? value
        : const <String, dynamic>{};
    return AccountPeriodRange(
      from: json['from']?.toString() ?? '',
      to: json['to']?.toString() ?? '',
    );
  }
}

class AccountsPeriod {
  final AccountPeriodRange current;
  final AccountPeriodRange previous;

  const AccountsPeriod({required this.current, required this.previous});
}

class AccountSummaryRow {
  final String id;
  final String name;
  final String type;
  final String? colorCode;
  final String? icon;
  final bool isDefault;
  final int? defaultPaymentMethodId;
  final String? accountNumberLastFour;
  final double? creditLimit;
  final double? lastStatementBalance;
  final int? dueDay;
  final int? linkedBankAccountId;
  final double? availableCredit;
  final double currentBalance;
  final double currentIncome;
  final double currentExpense;
  final double previousBalance;
  final double previousIncome;
  final double previousExpense;
  final double balanceDifference;
  final double? balanceChangePercent;
  final String balanceDirection;
  final double incomeDifference;
  final double? incomeChangePercent;
  final String incomeDirection;
  final double expenseDifference;
  final double? expenseChangePercent;
  final String expenseDirection;
  final String updatedAtHumanized;

  const AccountSummaryRow({
    required this.id,
    required this.name,
    required this.type,
    this.colorCode,
    this.icon,
    required this.isDefault,
    this.defaultPaymentMethodId,
    this.accountNumberLastFour,
    this.creditLimit,
    this.lastStatementBalance,
    this.dueDay,
    this.linkedBankAccountId,
    this.availableCredit,
    required this.currentBalance,
    required this.currentIncome,
    required this.currentExpense,
    required this.previousBalance,
    required this.previousIncome,
    required this.previousExpense,
    required this.balanceDifference,
    this.balanceChangePercent,
    required this.balanceDirection,
    required this.incomeDifference,
    this.incomeChangePercent,
    required this.incomeDirection,
    required this.expenseDifference,
    this.expenseChangePercent,
    required this.expenseDirection,
    required this.updatedAtHumanized,
  });

  factory AccountSummaryRow.fromJson(Map<String, dynamic> json) {
    String direction(dynamic value) =>
        value == 'up' || value == 'down' ? value.toString() : 'flat';
    double? percent(dynamic value) => value == null ? null : parseDouble(value);

    return AccountSummaryRow(
      id: '${json['id'] ?? ''}',
      name: json['name']?.toString() ?? '',
      type: json['type']?.toString() ?? '',
      colorCode: json['color_code']?.toString(),
      icon: json['icon']?.toString(),
      isDefault: json['is_default'] == true || json['is_default'] == 1,
      defaultPaymentMethodId: json['default_payment_method_id']?.toInt(),
      accountNumberLastFour: json['account_number_last_four']?.toString(),
      creditLimit: json['credit_limit'] == null
          ? null
          : parseDouble(json['credit_limit']),
      lastStatementBalance: json['last_statement_balance'] == null
          ? null
          : parseDouble(json['last_statement_balance']),
      dueDay: parseOptionalInt(json['due_day']),
      linkedBankAccountId: json['linked_bank_account_id']?.toInt(),
      availableCredit: json['available_credit'] == null
          ? null
          : parseDouble(json['available_credit']),
      currentBalance: parseDouble(json['current_period_balance']),
      currentIncome: parseDouble(json['current_period_income']),
      currentExpense: parseDouble(json['current_period_expense']),
      previousBalance: parseDouble(json['previous_period_balance']),
      previousIncome: parseDouble(json['previous_period_income']),
      previousExpense: parseDouble(json['previous_period_expense']),
      balanceDifference: parseDouble(json['balance_difference']),
      balanceChangePercent: percent(json['balance_change_percent']),
      balanceDirection: direction(json['balance_change_direction']),
      incomeDifference: parseDouble(json['income_difference']),
      incomeChangePercent: percent(json['income_change_percent']),
      incomeDirection: direction(json['income_change_direction']),
      expenseDifference: parseDouble(json['expense_difference']),
      expenseChangePercent: percent(json['expense_change_percent']),
      expenseDirection: direction(json['expense_change_direction']),
      updatedAtHumanized: json['updated_at_humanized']?.toString() ?? '',
    );
  }

  bool get isVisible => true;

  bool get canEdit => true;
}

class AccountsSummary {
  final AccountsPeriod period;
  final List<AccountSummaryRow> rows;

  const AccountsSummary({required this.period, required this.rows});
}

class AccountDetail {
  final String id;
  final String name;
  final String type;
  final double? balance;
  final String? colorCode;
  final String? icon;
  final bool isDefault;
  final int? defaultPaymentMethodId;
  final String? accountNumberLastFour;
  final double? creditLimit;
  final double? lastStatementBalance;
  final int? statementBillingDay;
  final int? dueDay;
  final bool? manualPayment;
  final int? linkedBankAccountId;

  const AccountDetail({
    required this.id,
    required this.name,
    required this.type,
    this.balance,
    this.colorCode,
    this.icon,
    required this.isDefault,
    this.defaultPaymentMethodId,
    this.accountNumberLastFour,
    this.creditLimit,
    this.lastStatementBalance,
    this.statementBillingDay,
    this.dueDay,
    this.manualPayment,
    this.linkedBankAccountId,
  });

  factory AccountDetail.fromJson(Map<String, dynamic> json) => AccountDetail(
    id: '${json['id'] ?? json['source_account_id'] ?? ''}',
    name: (json['name'] ?? json['account_name'] ?? '').toString().trim(),
    type: (json['type'] ?? json['account_type'] ?? 'bank').toString(),
    balance: json['balance'] == null ? null : parseDouble(json['balance']),
    colorCode: json['color_code']?.toString(),
    icon: json['icon']?.toString(),
    isDefault: json['is_default'] == true || json['is_default'] == 1,
    defaultPaymentMethodId: json['default_payment_method_id']?.toInt(),
    accountNumberLastFour: json['account_number_last_four']?.toString(),
    creditLimit: json['credit_limit'] == null
        ? null
        : parseDouble(json['credit_limit']),
    lastStatementBalance: json['last_statement_balance'] == null
        ? null
        : parseDouble(json['last_statement_balance']),
    statementBillingDay: parseOptionalInt(json['statement_billing_day']),
    dueDay: parseOptionalInt(json['due_day']),
    manualPayment: parseOptionalBool(json['manual_payment']),
    linkedBankAccountId: json['linked_bank_account_id']?.toInt(),
  );
}

Future<AccountsSummary> fetchAccountsSummary(PeriodSelection period) async {
  if (await offlineStore.initialized) return _localAccountsSummary(period);
  final query = Uri(queryParameters: period.toQuery()).query;
  final payload = await apiGet(
    '${ApiConfig.apiBase}/api/v1/accounts/summary${query.isEmpty ? '' : '?$query'}',
  );
  final response = payload is Map<String, dynamic>
      ? payload
      : <String, dynamic>{};
  final data = response['data'] is List
      ? response['data'] as List
      : payload is List
      ? payload
      : const [];
  final periodJson = response['period'] is Map<String, dynamic>
      ? response['period'] as Map<String, dynamic>
      : const <String, dynamic>{};
  final rows = data
      .whereType<Map<String, dynamic>>()
      .map(AccountSummaryRow.fromJson)
      .where(
        (row) =>
            row.id.isNotEmpty &&
            row.name.isNotEmpty &&
            accountTypes.contains(row.type),
      )
      .toList();
  return AccountsSummary(
    period: AccountsPeriod(
      current: AccountPeriodRange.fromJson(periodJson['current']),
      previous: AccountPeriodRange.fromJson(periodJson['previous']),
    ),
    rows: rows,
  );
}

Future<List<AccountDetail>> fetchAccountsForRecovery() async {
  if (await offlineStore.initialized) {
    return (await offlineStore.rows('accounts'))
        .map(AccountDetail.fromJson)
        .toList();
  }
  final payload = await apiGet('${ApiConfig.apiBase}/api/v1/accounts');
  final data = payload is Map<String, dynamic>
      ? payload['data'] ?? payload['accounts']
      : payload;
  return (data is List ? data : const [])
      .whereType<Map<String, dynamic>>()
      .map(AccountDetail.fromJson)
      .where((account) => (int.tryParse(account.id) ?? 0) > 0)
      .toList();
}

Future<AccountDetail> fetchAccount(String id) async {
  if (await offlineStore.initialized) {
    final row = await offlineStore.record('accounts', int.parse(id));
    if (row == null) throw const ApiException('Account not found', 404);
    return AccountDetail.fromJson(row);
  }
  final record = coerceRecord(
    await apiGet('${ApiConfig.apiBase}/api/v1/accounts/$id'),
  );
  if (record == null) throw const ApiException('Account not found', 404);
  return AccountDetail.fromJson(record);
}

Future<AccountDetail> createAccount(Map<String, dynamic> values) async {
  if (await offlineStore.initialized) {
    return AccountDetail.fromJson(
      await offlineStore.mutate('accounts', 'create', values),
    );
  }
  final record = coerceRecord(
    await apiPost('${ApiConfig.apiBase}/api/v1/accounts', values),
  );
  if (record == null) throw const ApiException('Account creation failed', 500);
  invalidateApiGetCache('${ApiConfig.apiBase}/api/v1/accounts');
  return AccountDetail.fromJson(record);
}

Future<AccountDetail> updateAccount(
  String id,
  Map<String, dynamic> values,
) async {
  if (await offlineStore.initialized) {
    return AccountDetail.fromJson(
      await offlineStore.mutate(
        'accounts',
        'update',
        values,
        id: int.parse(id),
      ),
    );
  }
  final record = coerceRecord(
    await apiPatch('${ApiConfig.apiBase}/api/v1/accounts/$id', values),
  );
  if (record == null) throw const ApiException('Account update failed', 500);
  invalidateApiGetCache('${ApiConfig.apiBase}/api/v1/accounts');
  return AccountDetail.fromJson(record);
}

// Match the server's period comparisons using the complete local transaction set.
Future<AccountsSummary> _localAccountsSummary(PeriodSelection period) async {
  final start = period.mode == PeriodMode.month
      ? DateTime.parse('${period.month}-01')
      : DateTime.parse(period.fromDate);
  final end = period.mode == PeriodMode.month
      ? DateTime(start.year, start.month + 1, 1)
      : DateTime.parse(period.toDate).add(const Duration(days: 1));
  final previousStart = period.mode == PeriodMode.month
      ? DateTime(start.year, start.month - 1, 1)
      : start.subtract(end.difference(start));
  final accounts = await offlineStore.rows('accounts');
  final transactions = await offlineStore.rows('transactions');
  final result = <AccountSummaryRow>[];
  for (final account in accounts) {
    final id = '${account['id']}';
    double currentIn = 0, currentOut = 0, previousIn = 0, previousOut = 0;
    double afterCurrent = 0, afterPrevious = 0;
    for (final transaction in transactions) {
      if (transaction['type'] == 'transfer' &&
          transaction['destination_type'] == 'GOAL') {
        continue;
      }
      final date =
          DateTime.tryParse('${transaction['local_transaction_date'] ?? ''}') ??
          DateTime.fromMillisecondsSinceEpoch(
            (transaction['date'] as num?)?.toInt() ?? 0,
          );
      final amount = parseDouble(transaction['amount']);
      final source = '${transaction['source_account_id']}' == id;
      final destination =
          transaction['type'] == 'transfer' &&
          transaction['destination_type'] == 'ACCOUNT' &&
          '${transaction['destination_id']}' == id;
      if (!source && !destination) continue;
      final incoming =
          destination || (source && transaction['type'] == 'income');
      final delta = incoming ? amount : -amount;
      if (!date.isBefore(end)) afterCurrent += delta;
      if (!date.isBefore(start)) afterPrevious += delta;
      if (!date.isBefore(start) && date.isBefore(end)) {
        if (incoming) {
          currentIn += amount;
        } else {
          currentOut += amount;
        }
      } else if (!date.isBefore(previousStart) && date.isBefore(start)) {
        if (incoming) {
          previousIn += amount;
        } else {
          previousOut += amount;
        }
      }
    }
    final balance = parseDouble(account['current_balance']);
    // Like the server, an account has no balance before it was added.
    final currentBalance =
        accountExistedBy(account, end.subtract(const Duration(days: 1)))
        ? balance - afterCurrent
        : 0.0;
    final previousBalance =
        accountExistedBy(account, start.subtract(const Duration(days: 1)))
        ? balance - afterPrevious
        : 0.0;
    double? percent(double now, double before) =>
        before == 0 ? null : (now - before) / before * 100;
    String direction(double value) => value > 0
        ? 'up'
        : value < 0
        ? 'down'
        : 'flat';
    result.add(
      AccountSummaryRow.fromJson({
        ...account,
        'current_period_balance': currentBalance,
        'previous_period_balance': previousBalance,
        'current_period_income': currentIn,
        'current_period_expense': currentOut,
        'previous_period_income': previousIn,
        'previous_period_expense': previousOut,
        'balance_difference': currentBalance - previousBalance,
        'balance_change_percent': percent(currentBalance, previousBalance),
        'balance_change_direction': direction(currentBalance - previousBalance),
        'income_difference': currentIn - previousIn,
        'income_change_percent': percent(currentIn, previousIn),
        'income_change_direction': direction(currentIn - previousIn),
        'expense_difference': currentOut - previousOut,
        'expense_change_percent': percent(currentOut, previousOut),
        'expense_change_direction': direction(currentOut - previousOut),
        'updated_at_humanized': 'On this device',
      }),
    );
  }
  String day(DateTime date) => formatDateOnly(date);
  return AccountsSummary(
    rows: result,
    period: AccountsPeriod(
      current: AccountPeriodRange(
        from: day(start),
        to: day(end.subtract(const Duration(days: 1))),
      ),
      previous: AccountPeriodRange(
        from: day(previousStart),
        to: day(start.subtract(const Duration(days: 1))),
      ),
    ),
  );
}

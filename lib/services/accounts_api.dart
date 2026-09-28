import '../constants/api.dart';
import '../state/period.dart';
import 'auth_api.dart';

const List<String> accountTypes = [
  'bank',
  'cash',
  'wallet',
  'credit_card',
  'investment',
];

double _number(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse('${value ?? ''}'.trim()) ?? 0;
}

bool? _optionalBool(dynamic value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  final normalized = value?.toString().trim().toLowerCase();
  if (normalized == 'true' || normalized == '1') return true;
  if (normalized == 'false' || normalized == '0') return false;
  return null;
}

int? _optionalInt(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}'.trim());
}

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
  final bool? isSystem;
  final bool? isGlobal;
  final bool? isManual;
  final bool? editable;
  final String? sourceType;
  final String? source;
  final String? colorCode;
  final String? icon;
  final bool isDefault;
  final int? defaultPaymentMethodId;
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
    this.isSystem,
    this.isGlobal,
    this.isManual,
    this.editable,
    this.sourceType,
    this.source,
    this.colorCode,
    this.icon,
    required this.isDefault,
    this.defaultPaymentMethodId,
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
    double? percent(dynamic value) => value == null ? null : _number(value);

    return AccountSummaryRow(
      id: '${json['id'] ?? ''}',
      name: json['name']?.toString() ?? '',
      type: json['type']?.toString() ?? '',
      isSystem: _optionalBool(json['is_system']),
      isGlobal: _optionalBool(json['is_global']),
      isManual: _optionalBool(json['is_manual']),
      editable: _optionalBool(json['editable']),
      sourceType: json['source_type']?.toString(),
      source: json['source']?.toString(),
      colorCode: json['color_code']?.toString(),
      icon: json['icon']?.toString(),
      isDefault: json['is_default'] == true || json['is_default'] == 1,
      defaultPaymentMethodId: json['default_payment_method_id']?.toInt(),
      creditLimit: json['credit_limit'] == null
          ? null
          : _number(json['credit_limit']),
      lastStatementBalance: json['last_statement_balance'] == null
          ? null
          : _number(json['last_statement_balance']),
      dueDay: _optionalInt(json['due_day']),
      linkedBankAccountId: json['linked_bank_account_id']?.toInt(),
      availableCredit: json['available_credit'] == null
          ? null
          : _number(json['available_credit']),
      currentBalance: _number(json['current_period_balance']),
      currentIncome: _number(json['current_period_income']),
      currentExpense: _number(json['current_period_expense']),
      previousBalance: _number(json['previous_period_balance']),
      previousIncome: _number(json['previous_period_income']),
      previousExpense: _number(json['previous_period_expense']),
      balanceDifference: _number(json['balance_difference']),
      balanceChangePercent: percent(json['balance_change_percent']),
      balanceDirection: direction(json['balance_change_direction']),
      incomeDifference: _number(json['income_difference']),
      incomeChangePercent: percent(json['income_change_percent']),
      incomeDirection: direction(json['income_change_direction']),
      expenseDifference: _number(json['expense_difference']),
      expenseChangePercent: percent(json['expense_change_percent']),
      expenseDirection: direction(json['expense_change_direction']),
      updatedAtHumanized: json['updated_at_humanized']?.toString() ?? '',
    );
  }

  bool get isVisible {
    if (type == 'cash') return true;
    if (isSystem == true || isGlobal == true) return false;
    final normalized = (sourceType ?? source ?? '').trim().toLowerCase();
    if (const ['system', 'global'].contains(normalized)) return false;
    if (isSystem == false || isGlobal == false) return true;
    if (editable != null) return editable!;
    if (isManual != null) return isManual!;
    return normalized.isEmpty ||
        const ['manual', 'user', 'custom'].contains(normalized);
  }

  bool get canEdit {
    if (isSystem == true || isGlobal == true) return false;
    final normalized = (sourceType ?? source ?? '').trim().toLowerCase();
    if (const ['system', 'global'].contains(normalized)) return false;
    if (!isVisible) return false;
    if (editable != null) return editable!;
    if (isManual != null) return isManual!;
    return normalized.isEmpty ||
        const ['manual', 'user', 'custom'].contains(normalized);
  }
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
    balance: json['balance'] == null ? null : _number(json['balance']),
    colorCode: json['color_code']?.toString(),
    icon: json['icon']?.toString(),
    isDefault: json['is_default'] == true || json['is_default'] == 1,
    defaultPaymentMethodId: json['default_payment_method_id']?.toInt(),
    creditLimit: json['credit_limit'] == null
        ? null
        : _number(json['credit_limit']),
    lastStatementBalance: json['last_statement_balance'] == null
        ? null
        : _number(json['last_statement_balance']),
    statementBillingDay: _optionalInt(json['statement_billing_day']),
    dueDay: _optionalInt(json['due_day']),
    manualPayment: _optionalBool(json['manual_payment']),
    linkedBankAccountId: json['linked_bank_account_id']?.toInt(),
  );
}

Map<String, dynamic>? _record(dynamic payload) {
  final raw = payload is Map<String, dynamic> && payload['data'] != null
      ? payload['data']
      : payload;
  return raw is Map<String, dynamic> ? raw : null;
}

Future<AccountsSummary> fetchAccountsSummary(PeriodSelection period) async {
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

Future<AccountDetail> fetchAccount(String id) async {
  final record = _record(
    await apiGet('${ApiConfig.apiBase}/api/v1/accounts/$id'),
  );
  if (record == null) throw const ApiException('Account not found', 404);
  return AccountDetail.fromJson(record);
}

Future<AccountDetail> createAccount(Map<String, dynamic> values) async {
  final record = _record(
    await apiPost('${ApiConfig.apiBase}/api/v1/accounts', values),
  );
  if (record == null) throw const ApiException('Account creation failed', 500);
  return AccountDetail.fromJson(record);
}

Future<AccountDetail> updateAccount(
  String id,
  Map<String, dynamic> values,
) async {
  final record = _record(
    await apiPatch('${ApiConfig.apiBase}/api/v1/accounts/$id', values),
  );
  if (record == null) throw const ApiException('Account update failed', 500);
  return AccountDetail.fromJson(record);
}

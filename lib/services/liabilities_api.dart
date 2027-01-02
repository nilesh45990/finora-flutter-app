import '../constants/api.dart';
import '../offline/offline_store.dart';
import '../offline/planning_sync.dart';
import '../utils/coercion.dart';
import '../utils/number_parsers.dart';
import 'auth_api.dart';

double _number(dynamic value, [double fallback = 0]) =>
    parseDouble(value, fallback: fallback);

double? _optionalNumber(dynamic value) => parseOptionalDouble(value);
int? _optionalInt(dynamic value) => parseOptionalInt(value);

dynamic _unwrap(dynamic payload) => unwrapApiData(payload);

class Liability {
  final int id;
  final String name;
  final String liabilityType;
  final String repaymentModel;
  final String paymentFrequency;
  final double? originalAmount;
  final double currentBalance;
  final String currencyCode;
  final double? interestRate;
  final double? minimumPayment;
  final double? regularPaymentAmount;
  final double currentInstallmentDue;
  final int? dueDay;
  final String? nextDueDate;
  final String? lenderName;
  final String? accountNumberLastFour;
  final String? startDate;
  final String? expectedEndDate;
  final double? creditLimit;
  final String status;
  final int? linkedAccountId;
  final String? linkedAccountName;
  final int? sourceTransactionId;
  final int? tenureMonths;
  final int installmentsPaid;
  final int? recurringTemplateId;
  final String? notes;
  final bool isAccountProjection;
  final double interestPaidThisMonth;
  final int? lastPaymentDate;

  const Liability({
    required this.id,
    required this.name,
    required this.liabilityType,
    required this.repaymentModel,
    required this.paymentFrequency,
    required this.originalAmount,
    required this.currentBalance,
    required this.currencyCode,
    required this.interestRate,
    required this.minimumPayment,
    required this.regularPaymentAmount,
    required this.currentInstallmentDue,
    required this.dueDay,
    required this.nextDueDate,
    required this.lenderName,
    required this.accountNumberLastFour,
    required this.startDate,
    required this.expectedEndDate,
    required this.creditLimit,
    required this.status,
    required this.linkedAccountId,
    required this.linkedAccountName,
    required this.sourceTransactionId,
    required this.tenureMonths,
    required this.installmentsPaid,
    required this.recurringTemplateId,
    required this.notes,
    required this.isAccountProjection,
    required this.interestPaidThisMonth,
    required this.lastPaymentDate,
  });

  factory Liability.fromJson(Map<String, dynamic> json) => Liability(
    id: _optionalInt(json['id']) ?? 0,
    name: json['name']?.toString() ?? '',
    liabilityType: json['liability_type']?.toString() ?? 'OTHER_LIABILITY',
    repaymentModel: json['repayment_model']?.toString() ?? 'BALANCE_ONLY',
    paymentFrequency: json['payment_frequency']?.toString() ?? 'FLEXIBLE',
    originalAmount: _optionalNumber(json['original_amount']),
    currentBalance: _number(json['current_balance']),
    currencyCode: json['currency_code']?.toString() ?? 'INR',
    interestRate: _optionalNumber(json['interest_rate']),
    minimumPayment: _optionalNumber(json['minimum_payment']),
    regularPaymentAmount: _optionalNumber(json['regular_payment_amount']),
    currentInstallmentDue: json['current_installment_due'] == null
        ? _number(json['regular_payment_amount'])
        : _number(json['current_installment_due']),
    dueDay: _optionalInt(json['due_day']),
    nextDueDate: json['next_due_date']?.toString(),
    lenderName: json['lender_name']?.toString(),
    accountNumberLastFour: json['account_number_last_four']?.toString(),
    startDate: json['start_date']?.toString(),
    expectedEndDate: json['expected_end_date']?.toString(),
    creditLimit: _optionalNumber(json['credit_limit']),
    status: json['status']?.toString() ?? 'ACTIVE',
    linkedAccountId: _optionalInt(json['linked_account_id']),
    linkedAccountName: json['linked_account_name']?.toString(),
    sourceTransactionId: _optionalInt(json['source_transaction_id']),
    tenureMonths: _optionalInt(json['tenure_months']),
    installmentsPaid: _optionalInt(json['installments_paid']) ?? 0,
    recurringTemplateId: _optionalInt(json['recurring_template_id']),
    notes: json['notes']?.toString(),
    isAccountProjection: json['is_account_projection'] == true,
    interestPaidThisMonth: _number(json['interest_paid_this_month']),
    lastPaymentDate: _optionalInt(json['last_payment_date']),
  );
}

class LiabilityStats {
  final double totalOutstanding;
  final int activeCount;
  final double dueThisMonth;
  final double monthlyCommitted;
  final double interestPaidThisMonth;

  const LiabilityStats({
    required this.totalOutstanding,
    required this.activeCount,
    required this.dueThisMonth,
    required this.monthlyCommitted,
    required this.interestPaidThisMonth,
  });

  factory LiabilityStats.fromJson(Map<String, dynamic> json) => LiabilityStats(
    totalOutstanding: _number(json['total_outstanding']),
    activeCount: _optionalInt(json['active_count']) ?? 0,
    dueThisMonth: _number(json['due_this_month']),
    monthlyCommitted: _number(json['monthly_committed']),
    interestPaidThisMonth: _number(json['interest_paid_this_month']),
  );
}

class LiabilityPayment {
  final int id;
  final double paymentAmount;
  final double principalAmount;
  final double interestAmount;
  final double feeAmount;
  final double balanceAfter;
  final int paymentDate;

  const LiabilityPayment({
    required this.id,
    required this.paymentAmount,
    required this.principalAmount,
    required this.interestAmount,
    required this.feeAmount,
    required this.balanceAfter,
    required this.paymentDate,
  });

  factory LiabilityPayment.fromJson(Map<String, dynamic> json) =>
      LiabilityPayment(
        id: _optionalInt(json['id']) ?? 0,
        paymentAmount: _number(json['payment_amount']),
        principalAmount: _number(json['principal_amount']),
        interestAmount: _number(json['interest_amount']),
        feeAmount: _number(json['fee_amount']),
        balanceAfter: _number(json['balance_after']),
        paymentDate: _optionalInt(json['payment_date']) ?? 0,
      );
}

class LiabilityAdjustment {
  final int id;
  final double amountDelta;
  final double balanceBefore;
  final double balanceAfter;
  final String reason;
  final String createdAt;

  const LiabilityAdjustment({
    required this.id,
    required this.amountDelta,
    required this.balanceBefore,
    required this.balanceAfter,
    required this.reason,
    required this.createdAt,
  });

  factory LiabilityAdjustment.fromJson(Map<String, dynamic> json) =>
      LiabilityAdjustment(
        id: _optionalInt(json['id']) ?? 0,
        amountDelta: _number(json['amount_delta']),
        balanceBefore: _number(json['balance_before']),
        balanceAfter: _number(json['balance_after']),
        reason: json['reason']?.toString() ?? '',
        createdAt: json['created_at']?.toString() ?? '',
      );
}

class LiabilityDetails {
  final Liability liability;
  final List<LiabilityPayment> payments;
  final List<LiabilityAdjustment> adjustments;
  final double principalTotal;
  final double interestTotal;
  final double feeTotal;

  const LiabilityDetails({
    required this.liability,
    required this.payments,
    required this.adjustments,
    required this.principalTotal,
    required this.interestTotal,
    required this.feeTotal,
  });

  factory LiabilityDetails.fromJson(Map<String, dynamic> json) {
    final totals = json['totals'] is Map<String, dynamic>
        ? json['totals'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return LiabilityDetails(
      liability: Liability.fromJson(
        json['liability'] is Map<String, dynamic>
            ? json['liability'] as Map<String, dynamic>
            : const <String, dynamic>{},
      ),
      payments: (json['payments'] is List ? json['payments'] as List : const [])
          .whereType<Map<String, dynamic>>()
          .map(LiabilityPayment.fromJson)
          .toList(),
      adjustments:
          (json['adjustments'] is List ? json['adjustments'] as List : const [])
              .whereType<Map<String, dynamic>>()
              .map(LiabilityAdjustment.fromJson)
              .toList(),
      principalTotal: _number(totals['principal_amount']),
      interestTotal: _number(totals['interest_amount']),
      feeTotal: _number(totals['fee_amount']),
    );
  }
}

Future<List<Liability>> getLiabilities() async {
  if (await useLocalPlanning()) {
    return (await localPlanningRows('liabilities'))
        .map(Liability.fromJson)
        .where((item) => item.id > 0)
        .toList();
  }
  final data = _unwrap(await apiGet('${ApiConfig.apiBase}/api/v1/liabilities'));
  final rows = data is List ? data : const [];
  return rows
      .whereType<Map<String, dynamic>>()
      .map(Liability.fromJson)
      .where((item) => item.id > 0)
      .toList();
}

Future<LiabilityStats> getLiabilityStats() async {
  if (await useLocalPlanning()) {
    return _localLiabilityStats(await localPlanningRows('liabilities'));
  }
  final data = _unwrap(
    await apiGet('${ApiConfig.apiBase}/api/v1/liabilities/stats'),
  );
  if (data is! Map<String, dynamic>) {
    throw const ApiException('Liability stats could not be loaded', 500);
  }
  return LiabilityStats.fromJson(data);
}

Future<Liability> createLiability(Map<String, dynamic> values) async {
  if (await vaultReady()) {
    final original = _optionalNumber(values['original_amount']) ?? 0;
    return Liability.fromJson(
      await writePlanning('liabilities', 'create', {
        ...values,
        'current_balance': values['current_balance'] ?? original,
        'currency_code': values['currency_code'] ?? 'INR',
        'status': values['status'] ?? 'ACTIVE',
        'repayment_model': values['repayment_model'] ?? 'BALANCE_ONLY',
        'current_installment_due':
            values['current_installment_due'] ??
            values['regular_payment_amount'] ??
            0,
      }),
    );
  }
  final data = _unwrap(
    await apiPost('${ApiConfig.apiBase}/api/v1/liabilities', values),
  );
  if (data is! Map<String, dynamic>) {
    throw const ApiException('Liability creation failed', 500);
  }
  return Liability.fromJson(data);
}

Future<Liability> updateLiability(int id, Map<String, dynamic> values) async {
  if (await vaultReady()) {
    return Liability.fromJson(
      await writePlanning('liabilities', 'update', values, id: id),
    );
  }
  final data = _unwrap(
    await apiPatch('${ApiConfig.apiBase}/api/v1/liabilities/$id', values),
  );
  if (data is! Map<String, dynamic>) {
    throw const ApiException('Liability update failed', 500);
  }
  return Liability.fromJson(data);
}

Future<LiabilityDetails> getLiability(int id) async {
  if (await vaultReady()) {
    final local = await localPlanningRecord('liabilities', id);
    if (local != null) {
      final localDetails = await _localLiabilityDetails(id, local);
      if (!await isGuestSession() &&
          local['sync_status'] != 'pending' &&
          !await _hasPendingLiabilityPayment(id)) {
        try {
          final data = _unwrap(
            await apiGet('${ApiConfig.apiBase}/api/v1/liabilities/$id'),
          );
          if (data is Map<String, dynamic>) {
            return LiabilityDetails.fromJson(data);
          }
        } catch (_) {
          // Keep the saved liability when payment history cannot be downloaded.
        }
      }
      return localDetails;
    }
  }
  final data = _unwrap(
    await apiGet('${ApiConfig.apiBase}/api/v1/liabilities/$id'),
  );
  if (data is! Map<String, dynamic>) {
    throw const ApiException('Liability not found', 404);
  }
  return LiabilityDetails.fromJson(data);
}

Future<Liability> closeLiability(int id) async {
  if (await vaultReady()) {
    return Liability.fromJson(
      await writePlanning('liabilities', 'update', {
        'status': 'CLOSED',
        '_action': 'close',
      }, id: id),
    );
  }
  final data = _unwrap(
    await apiPost('${ApiConfig.apiBase}/api/v1/liabilities/$id/close', null),
  );
  if (data is! Map<String, dynamic>) {
    throw const ApiException('Could not close liability', 500);
  }
  return Liability.fromJson(data);
}

LiabilityStats _localLiabilityStats(List<Map<String, dynamic>> rows) {
  var totalOutstanding = 0.0;
  var activeCount = 0;
  var dueThisMonth = 0.0;
  var monthlyCommitted = 0.0;
  var interestPaidThisMonth = 0.0;
  for (final row in rows) {
    final item = Liability.fromJson(row);
    if (item.status != 'ACTIVE') continue;
    activeCount += 1;
    totalOutstanding += item.currentBalance;
    dueThisMonth += item.currentInstallmentDue;
    monthlyCommitted += item.regularPaymentAmount ?? item.minimumPayment ?? 0;
    interestPaidThisMonth += item.interestPaidThisMonth;
  }
  return LiabilityStats(
    totalOutstanding: totalOutstanding,
    activeCount: activeCount,
    dueThisMonth: dueThisMonth,
    monthlyCommitted: monthlyCommitted,
    interestPaidThisMonth: interestPaidThisMonth,
  );
}

Future<bool> _hasPendingLiabilityPayment(int id) async {
  return (await offlineStore.rows('transactions')).any(
    (row) =>
        isLiabilityPayment(row) &&
        '${row['destination_id']}' == '$id' &&
        row['sync_status'] == 'pending',
  );
}

Future<LiabilityDetails> _localLiabilityDetails(int id, Json local) async {
  final payments =
      (await offlineStore.rows('transactions'))
          .where(
            (row) =>
                isLiabilityPayment(row) && '${row['destination_id']}' == '$id',
          )
          .map(
            (row) => LiabilityPayment.fromJson({
              'id': row['id'],
              'payment_amount': row['amount'],
              'principal_amount': 0,
              'interest_amount': 0,
              'fee_amount': 0,
              'balance_after': 0,
              'payment_date': row['date'],
            }),
          )
          .toList()
        ..sort((a, b) => b.paymentDate.compareTo(a.paymentDate));
  return LiabilityDetails.fromJson({
    'liability': local,
    'payments': [
      for (final payment in payments)
        {
          'id': payment.id,
          'payment_amount': payment.paymentAmount,
          'principal_amount': payment.principalAmount,
          'interest_amount': payment.interestAmount,
          'fee_amount': payment.feeAmount,
          'balance_after': payment.balanceAfter,
          'payment_date': payment.paymentDate,
        },
    ],
    'adjustments': const [],
    'totals': const {},
  });
}

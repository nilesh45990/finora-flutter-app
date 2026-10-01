typedef LiabilityTypeOption = ({
  String group,
  String value,
  String label,
  String icon,
  String model,
});

class LiabilityPreset {
  final String id;
  final String name;
  final String description;
  final String icon;
  final String liabilityType;
  final String repaymentModel;
  final String paymentFrequency;

  const LiabilityPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.icon,
    required this.liabilityType,
    required this.repaymentModel,
    required this.paymentFrequency,
  });
}

const liabilityPresets = [
  LiabilityPreset(
    id: 'home-loan',
    name: 'Home loan',
    description: 'Mortgage or housing finance',
    icon: '🏠',
    liabilityType: 'HOME_LOAN',
    repaymentModel: 'AMORTIZED',
    paymentFrequency: 'MONTHLY',
  ),
  LiabilityPreset(
    id: 'vehicle-loan',
    name: 'Vehicle loan',
    description: 'Car or two-wheeler finance',
    icon: '🚗',
    liabilityType: 'VEHICLE_LOAN',
    repaymentModel: 'AMORTIZED',
    paymentFrequency: 'MONTHLY',
  ),
  LiabilityPreset(
    id: 'personal-loan',
    name: 'Personal loan',
    description: 'Unsecured monthly instalments',
    icon: '₹',
    liabilityType: 'PERSONAL_LOAN',
    repaymentModel: 'AMORTIZED',
    paymentFrequency: 'MONTHLY',
  ),
  LiabilityPreset(
    id: 'bnpl',
    name: 'Buy now, pay later',
    description: 'Short-term purchase plan',
    icon: '🛒',
    liabilityType: 'BNPL',
    repaymentModel: 'INSTALLMENT',
    paymentFrequency: 'MONTHLY',
  ),
  LiabilityPreset(
    id: 'family-friend',
    name: 'Money borrowed',
    description: 'Loan from family or friends',
    icon: '🤝',
    liabilityType: 'FAMILY_FRIEND_LOAN',
    repaymentModel: 'BALANCE_ONLY',
    paymentFrequency: 'FLEXIBLE',
  ),
  LiabilityPreset(
    id: 'overdue-bill',
    name: 'Overdue bill',
    description: 'Utility or service arrears',
    icon: '💡',
    liabilityType: 'UTILITY_ARREARS',
    repaymentModel: 'BALANCE_ONLY',
    paymentFrequency: 'FLEXIBLE',
  ),
];

LiabilityPreset? liabilityPresetById(String? id) {
  for (final preset in liabilityPresets) {
    if (preset.id == id) return preset;
  }
  return null;
}

const List<LiabilityTypeOption> liabilityTypeOptions = [
  (
    group: 'Loans',
    value: 'HOME_LOAN',
    label: 'Home loan / mortgage',
    icon: '🏠',
    model: 'AMORTIZED',
  ),
  (
    group: 'Loans',
    value: 'VEHICLE_LOAN',
    label: 'Vehicle loan',
    icon: '🚗',
    model: 'AMORTIZED',
  ),
  (
    group: 'Loans',
    value: 'EDUCATION_LOAN',
    label: 'Education loan',
    icon: '🎓',
    model: 'AMORTIZED',
  ),
  (
    group: 'Loans',
    value: 'PERSONAL_LOAN',
    label: 'Personal loan',
    icon: '₹',
    model: 'AMORTIZED',
  ),
  (
    group: 'Loans',
    value: 'BUSINESS_LOAN',
    label: 'Business loan',
    icon: '💼',
    model: 'AMORTIZED',
  ),
  (
    group: 'Loans',
    value: 'SECURED_LOAN',
    label: 'Loan against property / securities',
    icon: '🏦',
    model: 'AMORTIZED',
  ),
  (
    group: 'Loans',
    value: 'OTHER_AMORTIZED_LOAN',
    label: 'Other loan',
    icon: '📄',
    model: 'AMORTIZED',
  ),
  (
    group: 'Credit cards and overdrafts',
    value: 'CREDIT_CARD',
    label: 'Credit card',
    icon: '💳',
    model: 'REVOLVING',
  ),
  (
    group: 'EMIs and instalments',
    value: 'CREDIT_CARD_EMI',
    label: 'Credit-card EMI',
    icon: '💳',
    model: 'INSTALLMENT',
  ),
  (
    group: 'Credit cards and overdrafts',
    value: 'LINE_OF_CREDIT',
    label: 'Line of credit',
    icon: '↔',
    model: 'REVOLVING',
  ),
  (
    group: 'Credit cards and overdrafts',
    value: 'OVERDRAFT',
    label: 'Overdraft',
    icon: '🏧',
    model: 'REVOLVING',
  ),
  (
    group: 'EMIs and instalments',
    value: 'BNPL',
    label: 'Buy now, pay later',
    icon: '🛍',
    model: 'INSTALLMENT',
  ),
  (
    group: 'EMIs and instalments',
    value: 'CONSUMER_INSTALLMENT',
    label: 'Purchase instalment',
    icon: '📦',
    model: 'INSTALLMENT',
  ),
  (
    group: 'EMIs and instalments',
    value: 'NO_COST_EMI',
    label: 'No-cost EMI',
    icon: '0%',
    model: 'INSTALLMENT',
  ),
  (
    group: 'Taxes and overdue bills',
    value: 'TAX_LIABILITY',
    label: 'Tax owed',
    icon: '🧾',
    model: 'BALANCE_ONLY',
  ),
  (
    group: 'Taxes and overdue bills',
    value: 'MEDICAL_DEBT',
    label: 'Medical debt',
    icon: '⚕',
    model: 'BALANCE_ONLY',
  ),
  (
    group: 'Taxes and overdue bills',
    value: 'UTILITY_ARREARS',
    label: 'Overdue utility or service bill',
    icon: '💡',
    model: 'BALANCE_ONLY',
  ),
  (
    group: 'Personal or other debt',
    value: 'FAMILY_FRIEND_LOAN',
    label: 'Family or friends',
    icon: '🤝',
    model: 'BALANCE_ONLY',
  ),
  (
    group: 'Personal or other debt',
    value: 'OTHER_LIABILITY',
    label: 'Other debt',
    icon: '•',
    model: 'BALANCE_ONLY',
  ),
];

LiabilityTypeOption liabilityTypeFor(String value) =>
    liabilityTypeOptions.firstWhere(
      (option) => option.value == value,
      orElse: () => liabilityTypeOptions.last,
    );

bool isLinkedCreditCardEmi(String liabilityType, int? linkedAccountId) =>
    linkedAccountId != null &&
    const ['CREDIT_CARD_EMI', 'NO_COST_EMI'].contains(liabilityType);

double creditCardInstallmentDue({
  required double remainingPrincipal,
  required double? monthlyInstallment,
}) => (monthlyInstallment ?? 0).clamp(0, remainingPrincipal).toDouble();

double creditCardStatementTotalDue({
  required double revolvingBalance,
  required Iterable<double?> monthlyInstallments,
}) =>
    revolvingBalance +
    monthlyInstallments.fold<double>(0, (sum, amount) => sum + (amount ?? 0));

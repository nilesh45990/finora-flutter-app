typedef LiabilityTypeOption = ({
  String group,
  String value,
  String label,
  String icon,
  String model,
});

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
    label: 'Other amortized loan',
    icon: '📄',
    model: 'AMORTIZED',
  ),
  (
    group: 'Credit and overdraft',
    value: 'CREDIT_CARD',
    label: 'Credit card',
    icon: '💳',
    model: 'REVOLVING',
  ),
  (
    group: 'Installments',
    value: 'CREDIT_CARD_EMI',
    label: 'Credit-card EMI',
    icon: '💳',
    model: 'INSTALLMENT',
  ),
  (
    group: 'Credit and overdraft',
    value: 'LINE_OF_CREDIT',
    label: 'Line of credit',
    icon: '↔',
    model: 'REVOLVING',
  ),
  (
    group: 'Credit and overdraft',
    value: 'OVERDRAFT',
    label: 'Overdraft',
    icon: '🏧',
    model: 'REVOLVING',
  ),
  (
    group: 'Installments',
    value: 'BNPL',
    label: 'Buy Now, Pay Later',
    icon: '🛍',
    model: 'INSTALLMENT',
  ),
  (
    group: 'Installments',
    value: 'CONSUMER_INSTALLMENT',
    label: 'Consumer installment',
    icon: '📦',
    model: 'INSTALLMENT',
  ),
  (
    group: 'Installments',
    value: 'NO_COST_EMI',
    label: 'No-cost EMI',
    icon: '0%',
    model: 'INSTALLMENT',
  ),
  (
    group: 'Taxes and bills owed',
    value: 'TAX_LIABILITY',
    label: 'Tax liability',
    icon: '🧾',
    model: 'BALANCE_ONLY',
  ),
  (
    group: 'Taxes and bills owed',
    value: 'MEDICAL_DEBT',
    label: 'Medical debt',
    icon: '⚕',
    model: 'BALANCE_ONLY',
  ),
  (
    group: 'Taxes and bills owed',
    value: 'UTILITY_ARREARS',
    label: 'Utility / service arrears',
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
    label: 'Other liability',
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

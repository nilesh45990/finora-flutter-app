class BudgetPreset {
  final int categoryId;
  final String categoryName;
  final double amount;

  const BudgetPreset({
    required this.categoryId,
    required this.categoryName,
    required this.amount,
  });

  String get name => 'Monthly $categoryName';

  String get notes => 'Monthly spending budget for $categoryName.';
}

const double defaultBudgetPresetAmount = 3000;

const List<({String pattern, double amount})> budgetPresetAmounts = [
  (pattern: r'grocer|food|dining|restaurant', amount: 5000),
  (pattern: r'transport|fuel|commut', amount: 3000),
  (pattern: r'bill|utilit', amount: 4000),
  (pattern: r'shopping', amount: 3000),
  (pattern: r'entertain|subscription', amount: 1500),
  (pattern: r'health|medical', amount: 2000),
  (pattern: r'educat', amount: 3000),
];

double suggestedBudgetAmount(String categoryName) {
  for (final suggestion in budgetPresetAmounts) {
    if (RegExp(
      suggestion.pattern,
      caseSensitive: false,
    ).hasMatch(categoryName)) {
      return suggestion.amount;
    }
  }
  return defaultBudgetPresetAmount;
}

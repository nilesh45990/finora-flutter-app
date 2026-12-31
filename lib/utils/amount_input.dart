import 'package:flutter/services.dart';

const kAmountDecimalPlaces = 2;

// Grouping characters people type or paste, e.g. "1,00,000" or "1 000".
final _amountGroupingPattern = RegExp(r'[,\s_]');
final _amountInputPattern = RegExp('^\\d*(\\.\\d{0,$kAmountDecimalPlaces})?\$');

/// Drops grouping separators and blocks edits that add a third decimal or a
/// non-numeric character, keeping the previous value instead.
class AmountInputFormatter extends TextInputFormatter {
  const AmountInputFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final cleaned = newValue.text.replaceAll(_amountGroupingPattern, '');
    if (!_amountInputPattern.hasMatch(cleaned)) return oldValue;
    if (cleaned == newValue.text) return newValue;
    final removedBeforeCursor = newValue.selection.baseOffset < 0
        ? 0
        : newValue.text
              .substring(0, newValue.selection.baseOffset)
              .replaceAll(_amountGroupingPattern, '')
              .length;
    return TextEditingValue(
      text: cleaned,
      selection: TextSelection.collapsed(offset: removedBeforeCursor),
    );
  }
}

/// Parses an amount field value; null when it is empty or not above zero.
double? parseAmountInput(String value) {
  final amount = double.tryParse(
    value.trim().replaceAll(_amountGroupingPattern, ''),
  );
  return amount != null && amount.isFinite && amount > 0 ? amount : null;
}

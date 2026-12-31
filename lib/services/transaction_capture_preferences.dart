import 'package:shared_preferences/shared_preferences.dart';

const _preferencePrefix = 'transaction_capture';
const _lastTypeKey = '$_preferencePrefix.last_type';

class TransactionCaptureDefaults {
  final String? type;
  final Map<String, int> accountIds;
  final Map<String, int> categoryIds;
  final Map<String, int> paymentMethodIds;

  const TransactionCaptureDefaults({
    this.type,
    this.accountIds = const {},
    this.categoryIds = const {},
    this.paymentMethodIds = const {},
  });

  int? accountIdFor(String type) => accountIds[type];
  int? categoryIdFor(String type) => categoryIds[type];
  int? paymentMethodIdFor(String type) => paymentMethodIds[type];
}

String _selectionKey(String field, String type) =>
    '$_preferencePrefix.$field.$type';

Map<String, int> _readSelections(SharedPreferences preferences, String field) {
  const types = ['expense', 'income', 'transfer'];
  final selections = <String, int>{};
  for (final type in types) {
    final id = preferences.getInt(_selectionKey(field, type));
    if (id != null) selections[type] = id;
  }
  return selections;
}

Future<TransactionCaptureDefaults> loadTransactionCaptureDefaults() async {
  try {
    final preferences = await SharedPreferences.getInstance();
    return TransactionCaptureDefaults(
      type: preferences.getString(_lastTypeKey),
      accountIds: _readSelections(preferences, 'account'),
      categoryIds: _readSelections(preferences, 'category'),
      paymentMethodIds: _readSelections(preferences, 'payment_method'),
    );
  } catch (_) {
    return const TransactionCaptureDefaults();
  }
}

Future<void> saveTransactionCaptureDefaults({
  required String type,
  required int accountId,
  int? categoryId,
  int? paymentMethodId,
}) async {
  try {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_lastTypeKey, type);
    await preferences.setInt(_selectionKey('account', type), accountId);
    if (categoryId != null) {
      await preferences.setInt(_selectionKey('category', type), categoryId);
    }
    if (paymentMethodId != null) {
      await preferences.setInt(
        _selectionKey('payment_method', type),
        paymentMethodId,
      );
    }
  } catch (_) {
    // Saving a convenience preference must never block transaction capture.
  }
}

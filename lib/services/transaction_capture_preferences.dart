import 'package:shared_preferences/shared_preferences.dart';

const _preferencePrefix = 'transaction_capture';
const _lastTypeKey = '$_preferencePrefix.last_type';
const _recentCategoriesField = 'recent_categories';
const _captureTypes = ['expense', 'income', 'transfer'];

/// How many recent categories are offered as one-tap choices.
const maxRecentCategories = 7;

class TransactionCaptureDefaults {
  final String? type;
  final Map<String, int> accountIds;

  /// Most recently used first.
  final Map<String, List<int>> recentCategoryIds;
  final Map<String, int> paymentMethodIds;

  const TransactionCaptureDefaults({
    this.type,
    this.accountIds = const {},
    this.recentCategoryIds = const {},
    this.paymentMethodIds = const {},
  });

  int? accountIdFor(String type) => accountIds[type];
  List<int> recentCategoryIdsFor(String type) =>
      recentCategoryIds[type] ?? const [];
  int? paymentMethodIdFor(String type) => paymentMethodIds[type];
}

String _selectionKey(String field, String type) =>
    '$_preferencePrefix.$field.$type';

Map<String, int> _readSelections(SharedPreferences preferences, String field) {
  final selections = <String, int>{};
  for (final type in _captureTypes) {
    final id = preferences.getInt(_selectionKey(field, type));
    if (id != null) selections[type] = id;
  }
  return selections;
}

List<int> _readRecentCategories(SharedPreferences preferences, String type) => [
  for (final id
      in preferences.getStringList(
            _selectionKey(_recentCategoriesField, type),
          ) ??
          const <String>[])
    ?int.tryParse(id),
];

Future<TransactionCaptureDefaults> loadTransactionCaptureDefaults() async {
  try {
    final preferences = await SharedPreferences.getInstance();
    return TransactionCaptureDefaults(
      type: preferences.getString(_lastTypeKey),
      accountIds: _readSelections(preferences, 'account'),
      recentCategoryIds: {
        for (final type in _captureTypes)
          type: _readRecentCategories(preferences, type),
      },
      paymentMethodIds: _readSelections(preferences, 'payment_method'),
    );
  } catch (_) {
    return const TransactionCaptureDefaults();
  }
}

Future<void> saveTransactionCaptureDefaults({
  required String type,
  int? accountId,
  int? categoryId,
  int? paymentMethodId,
}) async {
  try {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_lastTypeKey, type);
    if (accountId != null) {
      await preferences.setInt(_selectionKey('account', type), accountId);
    }
    if (categoryId != null) {
      final recent = [
        categoryId,
        ..._readRecentCategories(
          preferences,
          type,
        ).where((id) => id != categoryId),
      ].take(maxRecentCategories);
      await preferences.setStringList(
        _selectionKey(_recentCategoriesField, type),
        [for (final id in recent) '$id'],
      );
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

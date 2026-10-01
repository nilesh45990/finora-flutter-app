dynamic unwrapApiData(dynamic payload) {
  if (payload is Map<String, dynamic> && payload.containsKey('data')) {
    return payload['data'];
  }
  return payload;
}

Map<String, dynamic>? coerceRecord(dynamic payload) {
  final value = unwrapApiData(payload);
  return value is Map<String, dynamic> ? value : null;
}

List<dynamic> coerceList(
  dynamic payload, {
  List<String> collectionKeys = const ['items'],
}) {
  final value = unwrapApiData(payload);
  if (value is List) return value;
  if (value is Map<String, dynamic>) {
    for (final key in collectionKeys) {
      final collection = value[key];
      if (collection is List) return collection;
    }
  }
  return const [];
}

List<Map<String, dynamic>> coerceRecordList(
  dynamic payload, {
  List<String> collectionKeys = const ['items'],
}) => coerceList(
  payload,
  collectionKeys: collectionKeys,
).whereType<Map<String, dynamic>>().toList();

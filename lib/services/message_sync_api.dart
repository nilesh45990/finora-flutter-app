import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api.dart';
import '../utils/number_parsers.dart';
import 'auth_api.dart';

const _channel = MethodChannel('com.hisabniti.app/message_sync');
const _deviceIdKey = 'hisabniti.messageSyncDeviceId';
const _messageSyncWindow = Duration(days: 7);
const _messageReadLimit = 200;

class MessageSyncSummary {
  final int scanned;
  final int drafted;
  final int ignored;
  final int needsReview;
  final int duplicate;

  const MessageSyncSummary({
    required this.scanned,
    required this.drafted,
    required this.ignored,
    required this.needsReview,
    required this.duplicate,
  });
}

class DeveloperSmsSyncResult {
  final String status;
  final String? draftId;
  final String? reason;

  const DeveloperSmsSyncResult({
    required this.status,
    required this.draftId,
    required this.reason,
  });

  bool get readyForReview => status == 'drafted' || status == 'needs_review';

  factory DeveloperSmsSyncResult.fromJson(Map<String, dynamic> json) =>
      DeveloperSmsSyncResult(
        status: json['status']?.toString() ?? 'needs_review',
        draftId: json['draft_id']?.toString(),
        reason: json['reason']?.toString(),
      );
}

class MessageSyncStatus {
  final bool enabled;
  final bool smsPermissionGranted;
  final bool notificationPermissionGranted;
  final DateTime? lastSyncedAt;
  final int lastScanned;
  final int lastReviewCount;

  const MessageSyncStatus({
    required this.enabled,
    required this.smsPermissionGranted,
    required this.notificationPermissionGranted,
    required this.lastSyncedAt,
    required this.lastScanned,
    required this.lastReviewCount,
  });

  factory MessageSyncStatus.fromMap(Map<Object?, Object?> map) {
    final timestamp = _integer(map['last_sync_at']);
    return MessageSyncStatus(
      enabled: map['enabled'] == true,
      smsPermissionGranted: map['sms_permission_granted'] == true,
      notificationPermissionGranted:
          map['notification_permission_granted'] == true,
      lastSyncedAt: timestamp > 0
          ? DateTime.fromMillisecondsSinceEpoch(timestamp)
          : null,
      lastScanned: _integer(map['last_scanned']),
      lastReviewCount: _integer(map['last_review_count']),
    );
  }

  static const unsupported = MessageSyncStatus(
    enabled: false,
    smsPermissionGranted: false,
    notificationPermissionGranted: false,
    lastSyncedAt: null,
    lastScanned: 0,
    lastReviewCount: 0,
  );
}

class MessageImportOption {
  final int id;
  final String name;
  final String type;
  final String? accountNumberLastFour;

  const MessageImportOption({
    required this.id,
    required this.name,
    required this.type,
    required this.accountNumberLastFour,
  });

  factory MessageImportOption.fromJson(Map<String, dynamic> json) =>
      MessageImportOption(
        id: _integer(json['id']),
        name: json['name']?.toString() ?? '',
        type: json['type']?.toString() ?? '',
        accountNumberLastFour: json['account_number_last_four']?.toString(),
      );
}

class ImportedTransaction {
  final int id;
  final String sender;
  final int receivedAt;
  final String excerpt;
  final String status;
  final String eventType;
  final double confidence;
  final Map<String, dynamic>? extracted;
  final Map<String, dynamic>? possibleDuplicate;
  final String? normalizedMerchant;
  final String? transactionReference;
  final String? paymentChannel;
  final bool categoryCorrected;
  final List<String> reviewReasons;
  final Map<String, double> fieldConfidence;
  final String? categorySource;

  const ImportedTransaction({
    required this.id,
    required this.sender,
    required this.receivedAt,
    required this.excerpt,
    required this.status,
    required this.eventType,
    required this.confidence,
    required this.extracted,
    required this.possibleDuplicate,
    required this.normalizedMerchant,
    required this.transactionReference,
    required this.paymentChannel,
    required this.categoryCorrected,
    required this.reviewReasons,
    required this.fieldConfidence,
    required this.categorySource,
  });

  factory ImportedTransaction.fromJson(Map<String, dynamic> json) {
    final reviewMetadata = json['review_metadata'] is Map
        ? Map<String, dynamic>.from(json['review_metadata'] as Map)
        : const <String, dynamic>{};
    final rawConfidence = reviewMetadata['field_confidence'];
    return ImportedTransaction(
      id: _integer(json['id']),
      sender: json['sender']?.toString() ?? '',
      receivedAt: _integer(json['received_at']),
      excerpt: json['redacted_excerpt']?.toString() ?? '',
      status: json['status']?.toString() ?? 'needs_review',
      eventType: json['event_type']?.toString() ?? 'unresolved',
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      extracted: json['extracted'] is Map
          ? Map<String, dynamic>.from(json['extracted'] as Map)
          : null,
      possibleDuplicate: json['possible_duplicate'] is Map
          ? Map<String, dynamic>.from(json['possible_duplicate'] as Map)
          : null,
      normalizedMerchant: json['normalized_merchant']?.toString(),
      transactionReference: json['transaction_reference']?.toString(),
      paymentChannel: json['payment_channel']?.toString(),
      categoryCorrected: json['category_corrected'] == true,
      reviewReasons:
          (reviewMetadata['reasons'] is List
                  ? reviewMetadata['reasons'] as List
                  : const [])
              .map((value) => value.toString())
              .where((value) => value.isNotEmpty)
              .toList(),
      fieldConfidence: rawConfidence is Map
          ? Map<String, dynamic>.from(rawConfidence).map(
              (key, value) => MapEntry(key, (value as num?)?.toDouble() ?? 0),
            )
          : const {},
      categorySource: reviewMetadata['category_source']?.toString(),
    );
  }

  bool get hasCertainDuplicate =>
      possibleDuplicate?['match_kind']?.toString() == 'reference';

  bool get safeForBulkConfirmation =>
      status == 'drafted' &&
      confidence >= .8 &&
      reviewReasons.isEmpty &&
      possibleDuplicate == null;
}

class MessageImportBatchConfirmation {
  final List<int> confirmed;
  final List<Map<String, dynamic>> skipped;

  const MessageImportBatchConfirmation({
    required this.confirmed,
    required this.skipped,
  });
}

class MessageImportsData {
  final List<ImportedTransaction> items;
  final List<MessageImportOption> accounts;
  final List<MessageImportOption> categories;
  final List<MessageImportOption> liabilities;

  /// Server totals across all imports (the item list is capped at 100).
  final ({int review, int confirmed, int ignored})? counts;

  const MessageImportsData({
    required this.items,
    required this.accounts,
    required this.categories,
    required this.liabilities,
    this.counts,
  });
}

Future<MessageImportsData> getMessageImports() async {
  final response = await apiGet(
    '${ApiConfig.apiBase}/api/v1/message-imports?limit=100',
  );
  final data = response is Map ? response['data'] : null;
  final options = data is Map ? data['options'] : null;
  final counts = data is Map ? data['counts'] : null;
  return MessageImportsData(
    counts: counts is Map
        ? (
            review: (counts['review'] as num?)?.toInt() ?? 0,
            confirmed: (counts['confirmed'] as num?)?.toInt() ?? 0,
            ignored: (counts['ignored'] as num?)?.toInt() ?? 0,
          )
        : null,
    items: _mapList(
      data is Map ? data['items'] : null,
      ImportedTransaction.fromJson,
    ),
    accounts: _mapList(
      options is Map ? options['accounts'] : null,
      MessageImportOption.fromJson,
    ),
    categories: _mapList(
      options is Map ? options['categories'] : null,
      MessageImportOption.fromJson,
    ),
    liabilities: _mapList(
      options is Map ? options['liabilities'] : null,
      MessageImportOption.fromJson,
    ),
  );
}

Future<void> updateMessageImport(int id, Map<String, dynamic> values) async {
  await apiPatch('${ApiConfig.apiBase}/api/v1/message-imports/$id', values);
}

Future<void> confirmMessageImport(int id, {bool allowDuplicate = false}) async {
  await apiPost(
    '${ApiConfig.apiBase}/api/v1/message-imports/$id/confirm'
    '?allow_duplicate=$allowDuplicate',
    null,
  );
}

Future<MessageImportBatchConfirmation> confirmMessageImportsBatch(
  List<int> ids,
) async {
  final response = await apiPost(
    '${ApiConfig.apiBase}/api/v1/message-imports/confirm-batch',
    {'ids': ids},
  );
  final data = response is Map ? response['data'] : null;
  final confirmed = data is Map && data['confirmed'] is List
      ? (data['confirmed'] as List).map(_integer).toList()
      : const <int>[];
  final skipped = data is Map && data['skipped'] is List
      ? (data['skipped'] as List)
            .whereType<Map>()
            .map((value) => Map<String, dynamic>.from(value))
            .toList()
      : const <Map<String, dynamic>>[];
  return MessageImportBatchConfirmation(confirmed: confirmed, skipped: skipped);
}

Future<void> reportMessageImportFeedback(
  int id, {
  required String issueType,
  String? note,
}) async {
  await apiPost('${ApiConfig.apiBase}/api/v1/message-imports/$id/feedback', {
    'issue_type': issueType,
    'note': note?.trim().isEmpty == true ? null : note?.trim(),
  });
}

Future<void> ignoreMessageImport(int id) async {
  await apiPost('${ApiConfig.apiBase}/api/v1/message-imports/$id/ignore', null);
}

Future<bool> getAutomaticMessageSyncEnabled() async {
  if (defaultTargetPlatform != TargetPlatform.android) return false;
  return await _channel.invokeMethod<bool>('getAutomaticMessageSyncEnabled') ??
      false;
}

Future<MessageSyncStatus> getMessageSyncStatus() async {
  if (defaultTargetPlatform != TargetPlatform.android) {
    return MessageSyncStatus.unsupported;
  }
  final raw = await _channel.invokeMethod<Map<Object?, Object?>>(
    'getMessageSyncStatus',
    {'owner_id': await _currentUserIdentity()},
  );
  return MessageSyncStatus.fromMap(raw ?? const {});
}

Future<void> setAutomaticMessageSyncEnabled(bool enabled) async {
  if (defaultTargetPlatform != TargetPlatform.android) {
    throw const ApiException(
      'Automatic message sync is available on Android only.',
      400,
      code: 'ANDROID_ONLY',
    );
  }
  final token = enabled ? await getToken() : null;
  final ownerId = enabled ? await _currentUserIdentity() : null;
  if (enabled && (token == null || token.isEmpty)) {
    throw const ApiException(
      'Sign in again before enabling automatic sync.',
      401,
      code: 'AUTH_REQUIRED',
    );
  }
  if (enabled && (ownerId == null || ownerId.isEmpty)) {
    throw const ApiException(
      'Sign in again before enabling automatic sync.',
      401,
      code: 'AUTH_REQUIRED',
    );
  }
  await _channel.invokeMethod<bool>('setAutomaticMessageSyncEnabled', {
    'enabled': enabled,
    if (enabled) 'api_base': ApiConfig.apiBase,
    if (enabled) 'token': token,
    if (enabled) 'device_id': await _deviceId(),
    if (enabled) 'owner_id': ownerId,
  });
}

Future<bool> requestMessageSyncNotificationPermission() async {
  if (defaultTargetPlatform != TargetPlatform.android) return false;
  try {
    return await _channel.invokeMethod<bool>(
          'requestMessageSyncNotificationPermission',
        ) ??
        false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
}

Future<MessageSyncSummary> syncFinancialMessages() async {
  if (defaultTargetPlatform != TargetPlatform.android) {
    throw const ApiException(
      'Automatic message sync is available on Android only.',
      400,
      code: 'ANDROID_ONLY',
    );
  }
  final since = DateTime.now()
      .subtract(_messageSyncWindow)
      .millisecondsSinceEpoch;
  final raw = await _channel.invokeMethod<List<dynamic>>(
    'readFinancialMessages',
    {'since': since, 'limit': _messageReadLimit},
  );
  final messages = (raw ?? const [])
      .whereType<Map>()
      .map((value) => Map<String, dynamic>.from(value))
      .toList();
  if (messages.isEmpty) {
    const summary = MessageSyncSummary(
      scanned: 0,
      drafted: 0,
      ignored: 0,
      needsReview: 0,
      duplicate: 0,
    );
    await _recordMessageSyncResult(summary);
    return summary;
  }

  final deviceId = await _deviceId();
  var drafted = 0;
  var ignored = 0;
  var needsReview = 0;
  var duplicate = 0;
  for (var offset = 0; offset < messages.length; offset += 50) {
    final end = min(offset + 50, messages.length);
    final response = await apiPost(
      '${ApiConfig.apiBase}/api/v1/message-imports/batches',
      {'device_id': deviceId, 'messages': messages.sublist(offset, end)},
    );
    final data = response is Map ? response['data'] : null;
    final summary = data is Map ? data['summary'] : null;
    if (summary is Map) {
      drafted += _integer(summary['drafted']);
      ignored += _integer(summary['ignored']);
      needsReview += _integer(summary['needs_review']);
      duplicate += _integer(summary['duplicate']);
    }
  }
  final result = MessageSyncSummary(
    scanned: messages.length,
    drafted: drafted,
    ignored: ignored,
    needsReview: needsReview,
    duplicate: duplicate,
  );
  await _recordMessageSyncResult(result);
  return result;
}

Future<DeveloperSmsSyncResult> submitDeveloperSms({
  required String sender,
  required String body,
}) async {
  final now = DateTime.now();
  final receivedAt = now.millisecondsSinceEpoch;
  final response = await apiPost(
    '${ApiConfig.apiBase}/api/v1/message-imports/batches',
    {
      'device_id': await _deviceId(),
      'messages': [
        {
          'client_message_id': 'developer-${now.microsecondsSinceEpoch}',
          'sender': sender.trim(),
          'received_at': receivedAt,
          'body': body.trim(),
        },
      ],
    },
  );
  final data = response is Map ? response['data'] : null;
  final items = data is Map ? data['items'] : null;
  final item = items is List && items.isNotEmpty ? items.first : null;
  if (item is! Map) {
    throw const ApiException(
      'The SMS pipeline returned an invalid response.',
      502,
      code: 'INVALID_MESSAGE_IMPORT_RESPONSE',
    );
  }
  return DeveloperSmsSyncResult.fromJson(Map<String, dynamic>.from(item));
}

Future<void> _recordMessageSyncResult(MessageSyncSummary summary) async {
  try {
    await _channel.invokeMethod<void>('recordMessageSyncResult', {
      'scanned': summary.scanned,
      'review_count': summary.drafted + summary.needsReview,
    });
  } on MissingPluginException {
    // Status history is an Android-only convenience.
  }
}

Future<String> _deviceId() async {
  final preferences = await SharedPreferences.getInstance();
  final existing = preferences.getString(_deviceIdKey);
  if (existing != null && existing.length >= 8) return existing;
  late final List<int> bytes;
  try {
    final secureRandom = Random.secure();
    bytes = List<int>.generate(24, (_) => secureRandom.nextInt(256));
  } catch (_) {
    // Browser development over a non-secure LAN origin may not expose Web Crypto.
    // This identifier scopes deduplication only; it is not an authentication secret.
    final fallbackRandom = Random(DateTime.now().microsecondsSinceEpoch);
    bytes = List<int>.generate(24, (_) => fallbackRandom.nextInt(256));
  }
  final created = base64UrlEncode(bytes).replaceAll('=', '');
  await preferences.setString(_deviceIdKey, created);
  return created;
}

Future<String?> _currentUserIdentity() async {
  final user = await getStoredUser();
  for (final key in const ['id', 'user_id', 'userId', 'email']) {
    final value = user?[key]?.toString().trim();
    if (value != null && value.isNotEmpty) return value;
  }
  final token = await getToken();
  if (token == null || token.isEmpty) return null;
  try {
    final parts = token.split('.');
    if (parts.length < 2) return null;
    final payload = utf8.decode(
      base64Url.decode(base64Url.normalize(parts[1])),
    );
    final decoded = jsonDecode(payload);
    if (decoded is Map) {
      for (final key in const ['sub', 'user_id', 'userId', 'email']) {
        final value = decoded[key]?.toString().trim();
        if (value != null && value.isNotEmpty) return value;
      }
    }
  } catch (_) {}
  return null;
}

int _integer(Object? value) => parseInt(value);

List<T> _mapList<T>(Object? value, T Function(Map<String, dynamic>) convert) =>
    (value is List ? value : const [])
        .whereType<Map>()
        .map((item) => convert(Map<String, dynamic>.from(item)))
        .toList();

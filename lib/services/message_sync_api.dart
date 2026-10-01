import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api.dart';
import '../utils/number_parsers.dart';
import 'auth_api.dart';

const _channel = MethodChannel('com.finora.finora_app/message_sync');
const _deviceIdKey = 'finora.messageSyncDeviceId';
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

class MessageImportOption {
  final int id;
  final String name;
  final String type;

  const MessageImportOption({
    required this.id,
    required this.name,
    required this.type,
  });

  factory MessageImportOption.fromJson(Map<String, dynamic> json) =>
      MessageImportOption(
        id: _integer(json['id']),
        name: json['name']?.toString() ?? '',
        type: json['type']?.toString() ?? '',
      );
}

class ImportedTransaction {
  final int id;
  final String sender;
  final int receivedAt;
  final String excerpt;
  final String status;
  final double confidence;
  final Map<String, dynamic>? extracted;

  const ImportedTransaction({
    required this.id,
    required this.sender,
    required this.receivedAt,
    required this.excerpt,
    required this.status,
    required this.confidence,
    required this.extracted,
  });

  factory ImportedTransaction.fromJson(Map<String, dynamic> json) =>
      ImportedTransaction(
        id: _integer(json['id']),
        sender: json['sender']?.toString() ?? '',
        receivedAt: _integer(json['received_at']),
        excerpt: json['redacted_excerpt']?.toString() ?? '',
        status: json['status']?.toString() ?? 'needs_review',
        confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
        extracted: json['extracted'] is Map
            ? Map<String, dynamic>.from(json['extracted'] as Map)
            : null,
      );
}

class MessageImportsData {
  final List<ImportedTransaction> items;
  final List<MessageImportOption> accounts;
  final List<MessageImportOption> categories;

  const MessageImportsData({
    required this.items,
    required this.accounts,
    required this.categories,
  });
}

Future<MessageImportsData> getMessageImports() async {
  final response = await apiGet(
    '${ApiConfig.apiBase}/api/v1/message-imports?limit=100',
  );
  final data = response is Map ? response['data'] : null;
  final options = data is Map ? data['options'] : null;
  return MessageImportsData(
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
  );
}

Future<void> updateMessageImport(int id, Map<String, dynamic> values) async {
  await apiPatch('${ApiConfig.apiBase}/api/v1/message-imports/$id', values);
}

Future<void> confirmMessageImport(int id) async {
  await apiPost(
    '${ApiConfig.apiBase}/api/v1/message-imports/$id/confirm',
    null,
  );
}

Future<void> ignoreMessageImport(int id) async {
  await apiPost('${ApiConfig.apiBase}/api/v1/message-imports/$id/ignore', null);
}

Future<bool> getAutomaticMessageSyncEnabled() async {
  if (defaultTargetPlatform != TargetPlatform.android) return false;
  return await _channel.invokeMethod<bool>('getAutomaticMessageSyncEnabled') ??
      false;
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
  if (enabled && (token == null || token.isEmpty)) {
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
    return const MessageSyncSummary(
      scanned: 0,
      drafted: 0,
      ignored: 0,
      needsReview: 0,
      duplicate: 0,
    );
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
  return MessageSyncSummary(
    scanned: messages.length,
    drafted: drafted,
    ignored: ignored,
    needsReview: needsReview,
    duplicate: duplicate,
  );
}

Future<String> _deviceId() async {
  final preferences = await SharedPreferences.getInstance();
  final existing = preferences.getString(_deviceIdKey);
  if (existing != null && existing.length >= 8) return existing;
  final random = Random.secure();
  final bytes = List<int>.generate(24, (_) => random.nextInt(256));
  final created = base64UrlEncode(bytes).replaceAll('=', '');
  await preferences.setString(_deviceIdKey, created);
  return created;
}

int _integer(Object? value) => parseInt(value);

List<T> _mapList<T>(Object? value, T Function(Map<String, dynamic>) convert) =>
    (value is List ? value : const [])
        .whereType<Map>()
        .map((item) => convert(Map<String, dynamic>.from(item)))
        .toList();

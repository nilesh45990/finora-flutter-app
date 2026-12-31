import 'dart:convert';
import 'dart:typed_data';

import '../constants/api.dart';
import 'auth_api.dart';

const int documentScanMaxFileBytes = 5 * 1024 * 1024;

class DocumentScanUsage {
  final bool enabled;
  final double used;
  final double limit;
  final double remaining;
  final double reserved;
  final double? charged;
  final String? resetAt;

  const DocumentScanUsage({
    required this.enabled,
    required this.used,
    required this.limit,
    required this.remaining,
    required this.reserved,
    this.charged,
    this.resetAt,
  });

  factory DocumentScanUsage.fromJson(Map<String, dynamic> json) =>
      DocumentScanUsage(
        enabled: json['enabled'] == true,
        used: (json['used'] as num?)?.toDouble() ?? 0,
        limit: (json['limit'] as num?)?.toDouble() ?? 0,
        remaining: (json['remaining'] as num?)?.toDouble() ?? 0,
        reserved: (json['reserved'] as num?)?.toDouble() ?? 0,
        charged: (json['charged'] as num?)?.toDouble(),
        resetAt: json['reset_at']?.toString(),
      );
}

class ScannedTransaction {
  final double amount;
  final String type;
  final int categoryId;
  final int sourceAccountId;
  final int? paymentMethodId;
  final String description;
  final String note;
  final DateTime date;
  final double confidence;

  const ScannedTransaction({
    required this.amount,
    required this.type,
    required this.categoryId,
    required this.sourceAccountId,
    required this.paymentMethodId,
    required this.description,
    required this.note,
    required this.date,
    required this.confidence,
  });

  factory ScannedTransaction.fromJson(Map<String, dynamic> json) {
    final date = DateTime.tryParse('${json['date'] ?? ''}T12:00:00');
    if (date == null) {
      throw const FormatException('The scan response did not include a date');
    }
    return ScannedTransaction(
      amount: (json['amount'] as num?)?.toDouble() ?? 0,
      type: json['type']?.toString() ?? 'expense',
      categoryId: (json['category_id'] as num?)?.toInt() ?? 0,
      sourceAccountId: (json['source_account_id'] as num?)?.toInt() ?? 0,
      paymentMethodId: (json['payment_method_id'] as num?)?.toInt(),
      description: json['description']?.toString() ?? '',
      note: json['note']?.toString() ?? '',
      date: date,
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
    );
  }
}

class DocumentScanResult {
  final ScannedTransaction transaction;
  final DocumentScanUsage usage;
  final bool cached;

  const DocumentScanResult({
    required this.transaction,
    required this.usage,
    required this.cached,
  });
}

Future<DocumentScanResult> scanTransactionDocument({
  required String filename,
  required String mimeType,
  required Uint8List bytes,
}) async {
  final response = await apiPost('${ApiConfig.apiBase}/api/v1/document-scans', {
    'filename': filename,
    'mime_type': mimeType,
    'file_base64': base64Encode(bytes),
  }, timeout: slowRequestTimeout);
  final data = response is Map<String, dynamic> ? response['data'] : null;
  if (data is! Map<String, dynamic> ||
      data['transaction'] is! Map<String, dynamic> ||
      data['usage'] is! Map<String, dynamic>) {
    throw const FormatException('The server returned an invalid scan response');
  }
  return DocumentScanResult(
    transaction: ScannedTransaction.fromJson(
      data['transaction'] as Map<String, dynamic>,
    ),
    usage: DocumentScanUsage.fromJson(data['usage'] as Map<String, dynamic>),
    cached: data['cached'] == true,
  );
}

import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../constants/api.dart';
import 'auth_api.dart';

/// Port of finora-web/src/api/notifications.ts.

const List<String> notificationTypes = [
  'budget_warning',
  'goal_reminder',
  'savings_milestone',
  'salary_received',
  'upcoming_bills',
  'spending_spike',
  'cash_flow_warning',
  'review_available',
  'transaction_auto_created',
  'data_quality_warning',
  'subscription_update',
  'new_device_login',
  'failed_login_spike',
  'password_changed',
];

const Map<String, String> notificationLabels = {
  'budget_warning': 'Budget warnings',
  'goal_reminder': 'Goal reminders',
  'savings_milestone': 'Savings milestones',
  'salary_received': 'Salary received',
  'upcoming_bills': 'Upcoming bills',
  'spending_spike': 'Spending spikes',
  'cash_flow_warning': 'Cash flow warnings',
  'review_available': 'Financial reviews',
  'transaction_auto_created': 'Automated transactions',
  'data_quality_warning': 'Data quality warnings',
  'subscription_update': 'Premium updates',
  'new_device_login': 'New logins',
  'failed_login_spike': 'Failed login attempts',
  'password_changed': 'Password changes',
};

/// Shared unread state used by the shell, menu badges, and notifications page.
final ValueNotifier<int> notificationUnreadCount = ValueNotifier<int>(0);

class NotificationPreferences {
  final Map<String, bool> categories;

  const NotificationPreferences({required this.categories});

  factory NotificationPreferences.fromJson(Map<String, dynamic> json) {
    final rawCategories = json['categories'] is Map<String, dynamic>
        ? json['categories'] as Map<String, dynamic>
        : json;
    return NotificationPreferences(
      categories: {
        // An older server leaves out the types it cannot switch yet.
        for (final type in notificationTypes)
          if (rawCategories[type] is bool) type: rawCategories[type] as bool,
      },
    );
  }
}

Future<NotificationPreferences> getNotificationPreferences() async {
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/notification-preferences',
  );
  final data = body is Map<String, dynamic> ? body['data'] ?? body : body;
  if (data is! Map<String, dynamic>) {
    throw ApiException('Could not load notification preferences', 0);
  }
  return NotificationPreferences.fromJson(data);
}

Future<NotificationPreferences> updateNotificationPreferences(
  Map<String, bool> categories,
) async {
  final body = await apiPatch(
    '${ApiConfig.apiBase}/api/v1/notification-preferences',
    {'categories': categories},
  );
  final data = body is Map<String, dynamic> ? body['data'] ?? body : body;
  if (data is! Map<String, dynamic>) {
    throw ApiException('Could not update notification preferences', 0);
  }
  return NotificationPreferences.fromJson(data);
}

/// Port of finora-web/src/api/notifications.ts (feed subset used by Header).

class NotificationItem {
  final int id;
  final String title;
  final String message;
  final String severity; // info | low | medium | high | critical
  final String source;
  final String? entityType;
  final String? entityId;
  final bool isRead;
  final String createdAt;
  final String presentation;
  final String? actionKey;
  final String? actionLabel;
  final bool emailRequired;
  final String? retentionUntil;
  final String? managementUrl;

  const NotificationItem({
    required this.id,
    required this.title,
    required this.message,
    required this.severity,
    required this.source,
    this.entityType,
    this.entityId,
    required this.isRead,
    required this.createdAt,
    this.presentation = 'feed',
    this.actionKey,
    this.actionLabel,
    this.emailRequired = false,
    this.retentionUntil,
    this.managementUrl,
  });

  factory NotificationItem.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    return NotificationItem(
      id: id is num ? id.toInt() : int.tryParse('$id') ?? 0,
      title: json['title']?.toString() ?? '',
      message: json['message']?.toString() ?? '',
      severity: json['severity']?.toString() ?? 'info',
      source: json['source']?.toString() ?? '',
      entityType:
          json['entityType']?.toString() ?? json['entity_type']?.toString(),
      entityId: json['entityId']?.toString() ?? json['entity_id']?.toString(),
      isRead: json['isRead'] == true || json['is_read'] == true,
      createdAt:
          json['createdAt']?.toString() ?? json['created_at']?.toString() ?? '',
      presentation: json['presentation']?.toString() ?? 'feed',
      actionKey:
          json['actionKey']?.toString() ?? json['action_key']?.toString(),
      actionLabel:
          json['actionLabel']?.toString() ?? json['action_label']?.toString(),
      emailRequired:
          json['emailRequired'] == true || json['email_required'] == true,
      retentionUntil:
          json['retentionUntil']?.toString() ??
          json['retention_until']?.toString(),
      managementUrl: json['metaData'] is Map<String, dynamic>
          ? (json['metaData'] as Map<String, dynamic>)['managementUrl']
                ?.toString()
          : null,
    );
  }

  /// Mirrors `getNotificationTone` in Header.tsx.
  String get tone {
    if (severity == 'critical' || severity == 'high') return 'red';
    if (severity == 'medium') return 'blue';
    return 'green';
  }

  /// Mirrors `getNotificationRoute`; returns an AppShell destination id.
  String? get destinationId {
    if (actionKey == 'RESET_CREDENTIALS') return 'forgot-password';
    if (source == 'billing') return 'premium';
    if (source == 'bills') return 'recurring-payments';
    if (entityType == 'budget' || source == 'budget') return 'budget';
    if (entityType == 'goal' || source == 'goal') return 'goals';
    if (entityType == 'transaction' || entityType == 'recurring') {
      return 'transactions';
    }
    if (entityType == 'review' ||
        entityType == 'forecast' ||
        entityType == 'insight') {
      return 'insights';
    }
    return null;
  }
}

const List<String> _storeSubscriptionOrigins = [
  'https://play.google.com/',
  'https://apps.apple.com/',
];

/// Opens the store page where a failed Premium payment is fixed. Returns false
/// when the notification should open inside the app instead.
Future<bool> openNotificationStorePage(NotificationItem item) async {
  final url = item.managementUrl;
  if (item.actionKey != 'FIX_SUBSCRIPTION_PAYMENT' || url == null) return false;
  return openStoreSubscriptionPage(url);
}

Future<bool> openStoreSubscriptionPage(String url) async {
  if (!_storeSubscriptionOrigins.any(url.startsWith)) return false;
  try {
    return await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    return false;
  }
}

String relativeTime(String value) {
  final timestamp = DateTime.tryParse(value)?.millisecondsSinceEpoch;
  if (timestamp == null) return '';
  final elapsedMinutes =
      ((DateTime.now().millisecondsSinceEpoch - timestamp) / 60000)
          .floor()
          .clamp(0, 1 << 30);
  if (elapsedMinutes < 1) return 'Just now';
  if (elapsedMinutes < 60) return '${elapsedMinutes}m ago';
  final hours = elapsedMinutes ~/ 60;
  if (hours < 24) return '${hours}h ago';
  final days = hours ~/ 24;
  return days == 1 ? 'Yesterday' : '${days}d ago';
}

Future<List<NotificationItem>> fetchNotifications({int limit = 8}) async {
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/notifications?limit=$limit&isDismissed=false',
  );
  final data = body is Map<String, dynamic> ? body['data'] ?? body : body;
  List items = const [];
  if (data is Map<String, dynamic> && data['items'] is List) {
    items = data['items'] as List;
  } else if (data is List) {
    items = data;
  }
  return items
      .whereType<Map<String, dynamic>>()
      .map(NotificationItem.fromJson)
      .toList();
}

Future<int> fetchUnreadCount() async {
  final body = await apiGet(
    '${ApiConfig.apiBase}/api/v1/notifications/unread-count',
  );
  final data = body is Map<String, dynamic> ? body['data'] ?? body : body;
  if (data is Map<String, dynamic>) {
    final count = data['count'];
    final value = count is num ? count.toInt() : int.tryParse('$count') ?? 0;
    notificationUnreadCount.value = value;
    return value;
  }
  notificationUnreadCount.value = 0;
  return 0;
}

Future<void> markNotificationRead(int id) async {
  await apiPost('${ApiConfig.apiBase}/api/v1/notifications/$id/read', null);
}

Future<void> dismissNotification(int id) async {
  await apiPost('${ApiConfig.apiBase}/api/v1/notifications/$id/dismiss', null);
}

Future<void> markAllNotificationsRead() async {
  await apiPost('${ApiConfig.apiBase}/api/v1/notifications/read-all', null);
}

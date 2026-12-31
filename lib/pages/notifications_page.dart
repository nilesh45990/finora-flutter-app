import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/auth_api.dart';
import '../services/notifications_api.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  List<NotificationItem> _items = const [];
  bool _loading = true;
  String? _error;

  int get _unreadCount => _items.where((item) => !item.isRead).length;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await fetchNotifications(limit: 50);
      await _syncUnreadCount();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load notifications.';
        _loading = false;
      });
    }
  }

  Future<void> _syncUnreadCount() async {
    try {
      await fetchUnreadCount();
    } catch (_) {
      // The feed remains usable if refreshing the menu badge fails.
    }
  }

  NotificationItem _copyWithRead(NotificationItem item) {
    return NotificationItem(
      id: item.id,
      title: item.title,
      message: item.message,
      severity: item.severity,
      source: item.source,
      entityType: item.entityType,
      entityId: item.entityId,
      isRead: true,
      createdAt: item.createdAt,
      presentation: item.presentation,
      actionKey: item.actionKey,
      actionLabel: item.actionLabel,
      emailRequired: item.emailRequired,
      retentionUntil: item.retentionUntil,
      managementUrl: item.managementUrl,
    );
  }

  Future<void> _markAllRead() async {
    try {
      await markAllNotificationsRead();
      if (!mounted) return;
      setState(() => _items = _items.map(_copyWithRead).toList());
      await _syncUnreadCount();
    } catch (_) {
      if (!mounted) return;
      _showError('Could not mark notifications as read.');
    }
  }

  Future<void> _open(NotificationItem item) async {
    if (!item.isRead) {
      try {
        await markNotificationRead(item.id);
        if (!mounted) return;
        setState(() {
          _items = [
            for (final current in _items)
              current.id == item.id ? _copyWithRead(current) : current,
          ];
        });
        await _syncUnreadCount();
      } catch (_) {
        if (!mounted) return;
        _showError('Could not update this notification.');
        return;
      }
    }

    if (await openNotificationStorePage(item)) return;
    final destination = item.destinationId;
    if (!mounted || destination == null) return;
    await _navigateTo(destination, entityId: item.entityId);
  }

  Future<void> _dismiss(NotificationItem item) async {
    try {
      await dismissNotification(item.id);
      if (!mounted) return;
      setState(() {
        _items = _items.where((current) => current.id != item.id).toList();
      });
      await _syncUnreadCount();
    } catch (_) {
      if (!mounted) return;
      _showError('Could not dismiss this notification.');
    }
  }

  Future<void> _navigateTo(String id, {String? entityId}) async {
    if (id == 'goals') {
      await Navigator.of(context)
          .pushNamed('/goals', arguments: {'goalId': entityId});
      return;
    }

    final route = switch (id) {
      'dashboard' => '/dashboard',
      'transactions' => '/transactions',
      'accounts' => '/accounts',
      'liabilities' => '/liabilities',
      'budget' => '/budget',
      'recurring-payments' => '/recurring-payments',
      'insights' => '/insights',
      'settings' => '/settings',
      'premium' => '/premium',
      'forgot-password' => '/forgot-password',
      _ => null,
    };
    if (route != null) {
      await Navigator.of(context).pushNamed(route);
      return;
    }

    final destination = appDestinations
        .where((item) => item.id == id)
        .firstOrNull;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            ShellPlaceholder(title: destination?.label ?? id, selectedId: id),
      ),
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Map<String, List<NotificationItem>> _groupedItems() {
    final groups = <String, List<NotificationItem>>{};
    final today = DateUtils.dateOnly(DateTime.now());
    for (final item in _items) {
      final parsed = DateTime.tryParse(item.createdAt)?.toLocal();
      final day = parsed == null ? null : DateUtils.dateOnly(parsed);
      final difference = day == null ? 8 : today.difference(day).inDays;
      final label = difference == 0
          ? 'Today'
          : difference <= 7
          ? 'Earlier this week'
          : 'Older';
      groups.putIfAbsent(label, () => []).add(item);
    }
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: 'Notifications',
      sub: _unreadCount == 0
          ? 'You’re all caught up'
          : '$_unreadCount unread notification${_unreadCount == 1 ? '' : 's'}',
      selectedId: 'notifications',
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.primary),
      );
    }

    if (_error != null) {
      return FinCard(
        child: DashboardEmpty(
          icon: Icons.notifications_off_outlined,
          title: 'Could not load notifications',
          description: _error!,
          actionLabel: 'Try again',
          onAction: _load,
        ),
      );
    }

    if (_items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 48),
            FinCard(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 48),
              child: DashboardEmpty(
                icon: Icons.notifications_none_rounded,
                title: 'You’re all caught up',
                description:
                    'New alerts and financial updates will appear here.',
              ),
            ),
          ],
        ),
      );
    }

    final groups = _groupedItems();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 8, bottom: 112),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${_items.length} notification${_items.length == 1 ? '' : 's'}',
                  style: textStyle(
                    AppTextSizes.label,
                    color: AppColors.bodyText,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _unreadCount == 0 ? null : _markAllRead,
                icon: const Icon(Icons.done_all_rounded, size: 17),
                label: const Text('Mark all read'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final group in groups.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
              child: Text(
                group.key,
                style: textStyle(
                  AppTextSizes.small,
                  weight: FontWeight.w600,
                  color: AppColors.fieldLabel,
                ),
              ),
            ),
            ...group.value.map(_notificationTile),
          ],
        ],
      ),
    );
  }

  Widget _notificationTile(NotificationItem item) {
    final tone = item.tone == 'red'
        ? AppColors.dangerInk
        : item.tone == 'blue'
        ? AppColors.info
        : AppColors.successInk;
    final icon = item.tone == 'red'
        ? Icons.warning_amber_rounded
        : item.tone == 'blue'
        ? Icons.info_outline_rounded
        : Icons.check_circle_outline_rounded;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: item.isRead
            ? AppColors.card
            : AppColors.primarySoft.withValues(alpha: .58),
        borderRadius: AppRadii.card,
        child: InkWell(
          onTap: () => _open(item),
          borderRadius: AppRadii.card,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 6, 14),
            decoration: BoxDecoration(
              borderRadius: AppRadii.card,
              border: Border.all(
                color: item.isRead
                    ? AppColors.cardBorder
                    : AppColors.primary.withValues(alpha: .18),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: tone.withValues(alpha: .11),
                    borderRadius: AppRadii.card,
                  ),
                  child: Icon(icon, size: 20, color: tone),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              item.title,
                              style: textStyle(
                                AppTextSizes.body,
                                weight: item.isRead
                                    ? FontWeight.w600
                                    : FontWeight.w600,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                          if (!item.isRead)
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                color: AppColors.primary,
                                shape: BoxShape.circle,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.message,
                        style: GoogleFonts.dmSans(
                          fontSize: AppTextSizes.small,
                          height: 1.45,
                          color: AppColors.bodyText,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        relativeTime(item.createdAt),
                        style: textStyle(
                          AppTextSizes.small,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => _dismiss(item),
                  tooltip: 'Dismiss ${item.title}',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/api.dart';
import '../services/auth_api.dart';
import '../services/session_store.dart';
import '../state/period.dart';
import 'local_reports.dart';
import 'offline_store.dart';

final offlineSyncStatus = ValueNotifier<String?>(null);
Future<void>? _syncing;
const _automaticSyncKey = 'finora.offline.automaticSync';
const _readModelWait = Duration(seconds: 10);

Future<bool> automaticOfflineSyncEnabled() async =>
    (await SharedPreferences.getInstance()).getBool(_automaticSyncKey) ?? true;

Future<void> setAutomaticOfflineSync(bool enabled) async {
  await (await SharedPreferences.getInstance()).setBool(
    _automaticSyncKey,
    enabled,
  );
  if (enabled) unawaited(syncOfflineData());
}

Future<void> _automaticSync() async {
  if (await automaticOfflineSyncEnabled()) await syncOfflineData();
}

/// Refresh frequently used read models after the authoritative snapshot.
Future<void> refreshLocalReadModels(String owner) async {
  final month = currentMonthToken();
  final paths = [
    'users/me',
    'goals',
    'goals?status=ACTIVE',
    'liabilities',
    'liabilities/stats',
    'budgets?limit=20&offset=0',
    currentBudgetsPath(),
    'recurring-schedules?limit=20&offset=0',
    'notifications?limit=8&isDismissed=false',
    'notifications/unread-count',
    'ai-summaries/latest',
    'chat-transactions/quick-suggestions',
    'chat-transactions/history?offset=0&limit=20',
    currentSummaryPath(),
    'dashboard/upcoming-bills?limit=4&offset=0&scope=near_term',
    'dashboard/upcoming-bills/summary?scope=near_term',
    'financial-health-score?month=$month',
    'insights?month=$month&limit=12&offset=0',
    'insights?month=$month&limit=3&offset=0',
  ];
  await Future.wait([
    for (final path in paths)
      () async {
        if (offlineStore.owner != owner || !signedIn.value) return;
        try {
          await apiGet('${ApiConfig.apiBase}/api/v1/$path');
        } catch (_) {
          // Keep the last downloaded copy if this read is unavailable.
        }
      }(),
  ]);
  if (offlineStore.owner == owner) offlineStore.revision.value++;
}

/// Coach explanations are calculated by the server and saved for offline use.
Future<void> _refreshCoach(String owner) async {
  if (offlineStore.owner != owner || !signedIn.value) return;
  try {
    await apiPost(
      '${ApiConfig.apiBase}/api/v1/coach/explain',
      <String, dynamic>{},
      refresh: true,
    );
  } catch (_) {
    // Keep the last saved explanation.
  }
}

/// Downloads current server reports, then lets open pages show them.
Future<void> _publishServerChanges(String owner) async {
  await refreshLocalReadModels(owner).timeout(_readModelWait, onTimeout: () {});
  if (offlineStore.owner != owner) return;
  offlineStore.refreshed.value++;
  await _refreshCoach(owner);
}

/// Online goal, liability and recurring changes can also post transactions, so
/// download the ledger again instead of leaving the local reports behind.
Future<void> syncAfterOnlineWrite(String owner) async {
  if (!await automaticOfflineSyncEnabled()) {
    await _publishServerChanges(owner);
    return;
  }
  // A sync already in progress may have read the server before this write.
  await _syncing;
  if (offlineStore.owner == owner) await syncOfflineData();
}

Future<void> startOfflineSession({bool sync = true}) async {
  try {
    await bootstrapLocalSession();
    final owner = offlineStore.owner;
    if (owner == null) return;
    if (isGuestOwner(owner)) {
      await offlineStore.initializeGuestVault();
      return;
    }
    if (!signedIn.value) return;
    if (sync &&
        offlineStore.ready &&
        (!await offlineStore.initialized ||
            await automaticOfflineSyncEnabled())) {
      await syncOfflineData();
    }
  } catch (error) {
    offlineSyncStatus.value = error.toString();
  }
}

Future<void> syncOfflineData() {
  final current = _syncing;
  if (current != null) return current;
  final owner = offlineStore.owner;
  late final Future<void> task;
  Future<void> run() async {
    if (owner == null || !offlineStore.ready || isGuestOwner(owner)) return;
    offlineSyncStatus.value = 'Syncing';
    var changed = false;
    var completed = false;
    try {
      while (offlineStore.owner == owner) {
        final item = await offlineStore.exclusive<Json?>(() async {
          if (offlineStore.owner != owner) return null;
          final queue = await offlineStore.pending();
          if (queue.isEmpty) return null;
          await offlineStore.markAttempted(queue.first['sequence'] as int);
          return queue.first;
        });
        if (item == null) break;
        final action = item['action'] as String;
        final payload = jsonDecode(item['payload'] as String) as Json;
        final response = await apiPost(
          '${ApiConfig.apiBase}/api/v1/offline-sync/operations',
          {
            'operation_id': item['operation_id'],
            'entity': item['entity'],
            'action': action,
            if (action != 'create') 'id': item['record_id'],
            if (action != 'create') 'base_version': item['base_version'],
            'payload': payload,
          },
          timeout: const Duration(seconds: 10),
        );
        await offlineStore.exclusive(() async {
          if (offlineStore.owner != owner) return;
          changed = true;
          await offlineStore.acknowledge(
            item,
            Map<String, dynamic>.from(response['data'] as Map),
          );
        });
      }
      if (offlineStore.owner != owner) return;
      final response = await apiGet(
        '${ApiConfig.apiBase}/api/v1/offline-sync/snapshot',
      );
      await offlineStore.exclusive(() async {
        if (offlineStore.owner == owner) {
          changed = true;
          await offlineStore.replaceSnapshot(
            Map<String, dynamic>.from(response['data'] as Map),
          );
        }
      });
      await offlineStore.markSyncCompleted(owner);
      offlineSyncStatus.value = null;
      completed = true;
    } catch (error) {
      if (offlineStore.owner != owner) return;
      final queue = await offlineStore.pending();
      if (queue.isNotEmpty) {
        await offlineStore.markError(
          queue.first['sequence'] as int,
          error.toString(),
        );
      }
      offlineSyncStatus.value = error.toString();
    } finally {
      if (changed && offlineStore.owner == owner) {
        await offlineStore.markReadsStale();
        if (completed) {
          unawaited(_publishServerChanges(owner));
        } else {
          offlineStore.refreshed.value++;
        }
      }
    }
  }

  task = run().whenComplete(() {
    if (identical(_syncing, task)) {
      _syncing = null;
      if (offlineStore.ready && offlineStore.owner != owner) {
        unawaited(syncOfflineData());
      }
    }
  });
  _syncing = task;
  return task;
}

/// Discards local pending changes only after downloading a fresh server copy.
Future<void> discardOfflineChanges() async {
  final owner = offlineStore.owner;
  await _syncing;
  // Download outside the exclusive block: a rejected session closes the vault,
  // which waits for that block to finish.
  final response = await apiGet(
    '${ApiConfig.apiBase}/api/v1/offline-sync/snapshot',
  );
  await offlineStore.exclusive(() async {
    if (owner == null || offlineStore.owner != owner) {
      throw StateError('The signed-in account changed.');
    }
    await offlineStore.discardAndReplace(
      Map<String, dynamic>.from(response['data'] as Map),
    );
    offlineSyncStatus.value = null;
    offlineStore.refreshed.value++;
  });
}

class OfflineSyncLifecycle extends StatefulWidget {
  final Widget child;
  const OfflineSyncLifecycle({super.key, required this.child});

  @override
  State<OfflineSyncLifecycle> createState() => _OfflineSyncLifecycleState();
}

class _OfflineSyncLifecycleState extends State<OfflineSyncLifecycle>
    with WidgetsBindingObserver {
  Timer? _timer;
  Timer? _retry;

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(
      const Duration(seconds: 3),
      () => unawaited(_automaticSync()),
    );
  }

  /// Also retries after a failed sync, so data and the session refresh by
  /// themselves once the connection returns.
  Future<void> _retryPending() async {
    if (!offlineStore.ready ||
        isGuestOwner(offlineStore.owner ?? '') ||
        !await automaticOfflineSyncEnabled()) {
      return;
    }
    if (offlineSyncStatus.value != null ||
        (await offlineStore.pending()).isNotEmpty) {
      await syncOfflineData();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    offlineStore.onLocalChange = _schedule;
    _retry = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(_retryPending()),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _retry?.cancel();
    offlineStore.onLocalChange = null;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && offlineStore.ready) {
      unawaited(_automaticSync());
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

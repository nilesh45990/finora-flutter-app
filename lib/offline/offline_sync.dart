import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../constants/api.dart';
import '../services/auth_api.dart';
import 'offline_store.dart';

final offlineSyncStatus = ValueNotifier<String?>(null);
Future<void>? _syncing;

Future<void> startOfflineSession() async {
  try {
    final user = await getStoredUser();
    final owner = (user?['id'] ?? user?['user_id'])?.toString();
    if (owner == null || !signedIn.value) return;
    await offlineStore.open(owner, provision: true);
    if (offlineStore.ready) await syncOfflineData();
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
    if (owner == null || !offlineStore.ready) return;
    offlineSyncStatus.value = 'Syncing';
    var changed = false;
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
      offlineSyncStatus.value = null;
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
      if (changed) offlineStore.refreshed.value++;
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
  await offlineStore.exclusive(() async {
    if (owner == null || offlineStore.owner != owner) {
      throw StateError('The signed-in account changed.');
    }
    final response = await apiGet(
      '${ApiConfig.apiBase}/api/v1/offline-sync/snapshot',
    );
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
      () => unawaited(syncOfflineData()),
    );
  }

  Future<void> _retryPending() async {
    if (offlineStore.ready && (await offlineStore.pending()).isNotEmpty) {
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
      unawaited(syncOfflineData());
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

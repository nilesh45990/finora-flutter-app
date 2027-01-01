import 'package:flutter/material.dart';

import '../offline/offline_store.dart';
import '../offline/offline_sync.dart';
import '../widgets/app_shell.dart';

class OfflineSyncPage extends StatefulWidget {
  const OfflineSyncPage({super.key});

  @override
  State<OfflineSyncPage> createState() => _OfflineSyncPageState();
}

class _OfflineSyncPageState extends State<OfflineSyncPage> {
  bool _busy = false;

  Future<void> _sync() async {
    setState(() => _busy = true);
    try {
      await syncOfflineData();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _discard() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Discard pending changes?'),
        content: const Text(
          'All unsynced changes on this device will be replaced with the server copy. Changes already received by the server will remain there.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await discardOfflineChanges();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Offline sync',
    sub: 'Manage financial changes stored on this device',
    selectedId: 'settings',
    body: ValueListenableBuilder<int>(
      valueListenable: offlineStore.revision,
      builder: (context, _, child) => FutureBuilder<List<Json>>(
        future: offlineStore.pending(),
        builder: (context, snapshot) => ValueListenableBuilder<String?>(
          valueListenable: offlineSyncStatus,
          builder: (context, status, child) {
            final queue = snapshot.data ?? const <Json>[];
            return ListView(
              children: [
                ListTile(
                  title: Text('${queue.length} pending changes'),
                  subtitle: Text(
                    status ?? 'Changes sync automatically when the server is available.',
                  ),
                ),
                if (_busy) const LinearProgressIndicator(),
                FilledButton(
                  onPressed: _busy || !offlineStore.ready ? null : _sync,
                  child: const Text('Sync now'),
                ),
                for (final item in queue)
                  ListTile(
                    title: Text('${item['action']} · ${item['entity']}'),
                    subtitle: Text(
                      item['error']?.toString() ?? 'Waiting to sync',
                    ),
                  ),
                if (queue.isNotEmpty)
                  TextButton(
                    onPressed: _busy ? null : _discard,
                    child: const Text('Discard all pending changes'),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../offline/offline_store.dart';
import '../offline/offline_sync.dart';
import '../services/auth_api.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/cloud_feature_gate.dart';
import '../widgets/dashboard_widgets.dart';

class OfflineSyncPage extends StatefulWidget {
  const OfflineSyncPage({super.key});

  @override
  State<OfflineSyncPage> createState() => _OfflineSyncPageState();
}

class _OfflineSyncPageState extends State<OfflineSyncPage> {
  bool _busy = false;
  bool? _automatic;

  @override
  void initState() {
    super.initState();
    _loadAutomatic();
  }

  Future<void> _loadAutomatic() async {
    final enabled = await automaticOfflineSyncEnabled();
    if (mounted) setState(() => _automatic = enabled);
  }

  Future<void> _setAutomatic(bool enabled) async {
    try {
      await setAutomaticOfflineSync(enabled);
      if (mounted) setState(() => _automatic = enabled);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save the sync setting.')),
        );
      }
    }
  }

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
  Widget build(BuildContext context) {
    if (!signedIn.value) {
      return const AppShell(
        title: 'Offline sync',
        sub: 'Manage data and synchronization on this device',
        selectedId: 'settings',
        body: CloudFeatureGate(
          title: 'Cloud backup needs an account',
          message: 'Guest data stays on this device. Sign in to sync it and restore a cloud backup.',
          guest: true,
        ),
      );
    }
    return AppShell(
      title: 'Offline sync',
      sub: 'Manage data and synchronization on this device',
      selectedId: 'settings',
      body: ValueListenableBuilder<int>(
        valueListenable: offlineStore.revision,
        builder: (context, _, child) => ValueListenableBuilder<String?>(
          valueListenable: offlineSyncStatus,
          builder: (context, status, child) => FutureBuilder<OfflineSyncOverview>(
            future: offlineStore.syncOverview(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Center(
                  child: Text('Could not read local sync data.'),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final overview = snapshot.data!;
              final syncing = _busy || status == 'Syncing';
              final attention = status != null && status != 'Syncing';
              final ready = offlineStore.ready;
              final state = syncing
                  ? 'Syncing'
                  : attention
                  ? 'Needs attention'
                  : !ready
                  ? 'Local data unavailable'
                  : overview.pending.isNotEmpty
                  ? 'Changes pending'
                  : overview.lastSyncedAt == null
                  ? 'Waiting for first sync'
                  : 'Up to date';
              final color = attention
                  ? AppColors.warningInk
                  : syncing
                  ? AppColors.primary
                  : !ready ||
                        overview.pending.isNotEmpty ||
                        overview.lastSyncedAt == null
                  ? AppColors.warningInk
                  : AppColors.successInk;
              return ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  FinCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: color.withValues(alpha: 0.10),
                              foregroundColor: color,
                              child: Icon(
                                syncing
                                    ? Icons.sync
                                    : attention
                                    ? Icons.sync_problem_rounded
                                    : Icons.cloud_done_outlined,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Sync status',
                                    style: ink(
                                      AppTextSizes.bodyLarge,
                                      weight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    state,
                                    style: TextStyle(
                                      color: color,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          overview.lastSyncedAt == null
                              ? 'No completed sync recorded yet.'
                              : 'Last synced ${DateFormat.yMMMd().add_jm().format(overview.lastSyncedAt!.toLocal())}',
                          style: muted(AppTextSizes.small),
                        ),
                        if (attention) ...[
                          const SizedBox(height: 8),
                          Text(
                            status,
                            style: const TextStyle(color: AppColors.warningInk),
                          ),
                        ],
                        if (syncing) ...[
                          const SizedBox(height: 12),
                          const LinearProgressIndicator(),
                        ],
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: syncing || !ready ? null : _sync,
                          icon: const Icon(Icons.sync_rounded),
                          label: Text(syncing ? 'Syncing…' : 'Sync now'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  FinCard(
                    child: SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Automatic sync',
                        style: ink(
                          AppTextSizes.bodyLarge,
                          weight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Sync changes in the background while the app is running.',
                      ),
                      value: _automatic ?? true,
                      onChanged: _automatic == null ? null : _setAutomatic,
                    ),
                  ),
                  const SizedBox(height: 16),
                  FinCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Data on this device',
                          style: ink(
                            AppTextSizes.bodyLarge,
                            weight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Stored in the encrypted local database.',
                          style: muted(AppTextSizes.small),
                        ),
                        const SizedBox(height: 12),
                        for (final entity in [
                          'accounts',
                          'categories',
                          'transactions',
                        ])
                          _countRow(
                            entity[0].toUpperCase() + entity.substring(1),
                            overview.counts[entity] ?? 0,
                          ),
                        _countRow(
                          'Saved reports and responses',
                          overview.savedResponses,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  FinCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Pending changes',
                          style: ink(
                            AppTextSizes.bodyLarge,
                            weight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          overview.pending.isEmpty
                              ? 'No changes waiting to upload.'
                              : '${overview.pending.length} changes waiting to upload.',
                          style: muted(AppTextSizes.small),
                        ),
                        if (overview.held > 0) ...[
                          const SizedBox(height: 6),
                          Text(
                            '${overview.held} ${overview.held == 1 ? 'entry needs' : 'entries need'} an account before syncing. Find them under Needs review in Transactions.',
                            style: const TextStyle(color: AppColors.warningInk),
                          ),
                        ],
                        for (final item in overview.pending) ...[
                          const Divider(),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.pending_actions_outlined),
                            title: Text(
                              '${item['action'] ?? ''} ${item['entity'] ?? ''}',
                            ),
                            subtitle: Text(
                              item['error']?.toString() ?? 'Waiting to sync',
                            ),
                          ),
                        ],
                        if (overview.pending.isNotEmpty)
                          TextButton.icon(
                            onPressed: syncing ? null : _discard,
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Discard pending changes'),
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.dangerInk,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _countRow(String label, int count) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(child: Text(label, style: muted(AppTextSizes.label))),
        Text(
          count.toString(),
          style: ink(AppTextSizes.body, weight: FontWeight.w600),
        ),
      ],
    ),
  );
}

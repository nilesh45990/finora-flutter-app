import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../offline/offline_store.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';

const _jsonIndent = '  ';
const _allTables = 'all';
const _recordTables = [
  'accounts',
  'categories',
  'transactions',
  'budgets',
  'goals',
  'liabilities',
  'recurring',
];
const _otherTables = [
  'outbox',
  'held_transactions',
  'id_aliases',
  'undo_deletions',
  'metadata',
];

/// Debug-only inspector for the encrypted local vault.
class DebugVaultPage extends StatefulWidget {
  const DebugVaultPage({super.key});

  @override
  State<DebugVaultPage> createState() => _DebugVaultPageState();
}

class _DebugVaultPageState extends State<DebugVaultPage> {
  final _search = TextEditingController();
  Json? _dump;
  String? _error;
  String _table = _allTables;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    offlineStore.revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    offlineStore.revision.removeListener(_load);
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final dump = await offlineStore.debugDump();
      if (!mounted) return;
      setState(() {
        _dump = dump;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _loading = false;
      });
    }
  }

  String get _prettyJson =>
      const JsonEncoder.withIndent(_jsonIndent).convert(_dump ?? const {});

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _prettyJson));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Vault JSON copied.')));
  }

  Future<void> _share() async {
    await SharePlus.instance.share(
      ShareParams(text: _prettyJson, subject: 'Hisabniti debug vault dump'),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode) {
      return const AppShell(
        title: 'Debug vault',
        sub: 'Local database inspector',
        selectedId: 'settings',
        body: Center(
          child: Text('This screen is only available in debug builds.'),
        ),
      );
    }
    return AppShell(
      title: 'Debug vault',
      sub: 'Inspect every row in the encrypted local database',
      selectedId: 'settings',
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : _body(),
    );
  }

  Widget _body() {
    final dump = _dump ?? const <String, dynamic>{};
    final records = (dump['records'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    final query = _search.text.trim().toLowerCase();
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        FinCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Current vault',
                style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                'Owner: ${dump['owner'] ?? 'none'}',
                style: muted(AppTextSizes.small),
              ),
              Text(
                'File: ${dump['database_file'] ?? 'unavailable'}',
                style: muted(AppTextSizes.small),
              ),
              Text(
                dump['ready'] == true
                    ? 'Database is open on this device.'
                    : 'Database is not open. Use an Android or iOS debug build.',
                style: muted(AppTextSizes.small),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _dump == null ? null : _copy,
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Copy JSON'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _dump == null ? null : _share,
                    icon: const Icon(Icons.ios_share_rounded),
                    label: const Text('Share JSON'),
                  ),
                  TextButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Refresh'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _search,
          decoration: const InputDecoration(
            labelText: 'Search rows',
            prefixIcon: Icon(Icons.search_rounded),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final table in [_allTables, ..._recordTables, ..._otherTables])
              ChoiceChip(
                label: Text(_tableLabel(table, dump, records)),
                selected: _table == table,
                onSelected: (_) => setState(() => _table = table),
              ),
          ],
        ),
        const SizedBox(height: 16),
        ..._visibleSections(dump, records, query),
      ],
    );
  }

  String _tableLabel(String table, Json dump, List<Json> records) {
    if (table == _allTables) return 'All';
    if (_recordTables.contains(table)) {
      final count = records.where((row) => row['entity'] == table).length;
      return '$table ($count)';
    }
    final rows = dump[table];
    final count = rows is List ? rows.length : 0;
    return '$table ($count)';
  }

  List<Widget> _visibleSections(Json dump, List<Json> records, String query) {
    final sections = <Widget>[];
    for (final entity in _recordTables) {
      if (_table != _allTables && _table != entity) continue;
      final rows = records
          .where((row) => row['entity'] == entity)
          .where((row) => _matches(row, query))
          .toList();
      sections.add(_section(entity, rows));
    }
    for (final table in _otherTables) {
      if (_table != _allTables && _table != table) continue;
      final rows = (dump[table] as List? ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .where((row) => _matches(row, query))
          .toList();
      sections.add(_section(table, rows));
    }
    return sections;
  }

  bool _matches(Json row, String query) {
    if (query.isEmpty) return true;
    return jsonEncode(row).toLowerCase().contains(query);
  }

  Widget _section(String title, List<Json> rows) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: FinCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '$title (${rows.length})',
              style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (rows.isEmpty)
              Text('No rows.', style: muted(AppTextSizes.small))
            else
              for (final row in rows) _rowTile(title, row),
          ],
        ),
      ),
    );
  }

  Widget _rowTile(String table, Json row) {
    final data = row['data'] is Map
        ? Map<String, dynamic>.from(row['data'] as Map)
        : row;
    final id = row['id'] ?? data['id'] ?? row['sequence'] ?? row['key'] ?? '';
    final name =
        data['name'] ??
        data['description'] ??
        data['note'] ??
        row['action'] ??
        row['key'] ??
        table;
    final status = row['sync_status'] ?? data['sync_status'] ?? '';
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text('$id  $name', maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: status.toString().isEmpty
          ? null
          : Text(
              '$status',
              style: TextStyle(
                color: status == 'pending'
                    ? AppColors.warningInk
                    : AppColors.successInk,
              ),
            ),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: SelectableText(
            const JsonEncoder.withIndent(_jsonIndent).convert(row),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ),
      ],
    );
  }
}

import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

import '../services/session_store.dart';
import '../utils/unique_id.dart';
import 'guest_categories.dart';

typedef Json = Map<String, dynamic>;

class OfflineSyncOverview {
  final DateTime? lastSyncedAt;
  final Map<String, int> counts;
  final List<Json> pending;
  final int savedResponses;

  const OfflineSyncOverview({
    this.lastSyncedAt,
    this.counts = const {},
    this.pending = const [],
    this.savedResponses = 0,
  });
}

const _entities = ['accounts', 'categories', 'transactions'];
const _localEntities = ['accounts', 'categories', 'transactions', 'budgets'];
const _localIdStart = 4000000000000000;
const _keyPrefix = 'finora.vault.key.';
const _savedReadPrefix = 'read:';
const _staleReadPrefix = 'stale:';
const _generatedReadPrefix = 'generated:';
const _vaultSchemaVersion = 2;
const _syncPending = 'pending';
const _syncSynced = 'synced';
const _secure = FlutterSecureStorage();

/// One encrypted database per signed-in user. A single transaction commits
/// each local change together with its upload operation.
class OfflineStore {
  Database? _db;
  String? _owner;
  Future<void> _tail = Future.value();
  final revision = ValueNotifier<int>(0);
  final refreshed = ValueNotifier<int>(0);
  VoidCallback? onLocalChange;
  int _readGeneration = 0;

  /// Changes whenever saved responses become outdated.
  int get readGeneration => _readGeneration;

  bool get ready => _db != null;
  String? get owner => _owner;

  Future<OfflineSyncOverview> syncOverview() => exclusive(() async {
    final db = _db;
    if (db == null) return const OfflineSyncOverview();
    final dates = await db.query(
      'metadata',
      where: 'key IN (?, ?)',
      whereArgs: ['last_sync', 'initialized'],
    );
    final values = {for (final row in dates) row['key']: row['value']};
    final counts = await db.rawQuery(
      'SELECT entity, COUNT(*) AS count FROM records GROUP BY entity',
    );
    final queue = await db.query('outbox', orderBy: 'sequence');
    final responses =
        Sqflite.firstIntValue(
          await db.rawQuery(
            'SELECT COUNT(*) FROM metadata WHERE key LIKE ? OR key LIKE ?',
            ['$_savedReadPrefix%', '$_staleReadPrefix%'],
          ),
        ) ??
        0;
    return OfflineSyncOverview(
      lastSyncedAt: DateTime.tryParse(
        '${values['last_sync'] ?? values['initialized'] ?? ''}',
      ),
      counts: {
        for (final row in counts) row['entity'] as String: row['count'] as int,
      },
      pending: queue.map((row) => Map<String, dynamic>.from(row)).toList(),
      savedResponses: responses,
    );
  });

  Future<void> markSyncCompleted(String owner) => exclusive(() async {
    if (_owner != owner || _db == null) return;
    await _db!.insert('metadata', {
      'key': 'last_sync',
      'value': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    revision.value++;
  });

  Future<T> exclusive<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> open(String owner, {bool provision = false}) async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS) ||
        !isVaultOwner(owner)) {
      return;
    }
    if (_owner == owner && ready) return;
    await close();
    var key = await _secure.read(key: '$_keyPrefix$owner');
    if (key == null && !provision) return;
    if (key == null) {
      final random = Random.secure();
      key = base64UrlEncode(List.generate(32, (_) => random.nextInt(256)));
      await _secure.write(key: '$_keyPrefix$owner', value: key);
    }
    final directory = await getApplicationSupportDirectory();
    _db = await openDatabase(
      '${directory.path}/finora-vault-$owner.db',
      password: key,
      version: _vaultSchemaVersion,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE records (entity TEXT NOT NULL, id INTEGER NOT NULL, user_id TEXT NOT NULL, sync_status TEXT NOT NULL, updated_at TEXT NOT NULL, data TEXT NOT NULL, PRIMARY KEY(entity, id))',
        );
        await db.execute(
          'CREATE TABLE outbox (sequence INTEGER PRIMARY KEY AUTOINCREMENT, operation_id TEXT NOT NULL UNIQUE, entity TEXT NOT NULL, record_id INTEGER NOT NULL, action TEXT NOT NULL, base_version TEXT, payload TEXT NOT NULL, attempted INTEGER NOT NULL DEFAULT 0, error TEXT)',
        );
        await db.execute(
          'CREATE TABLE id_aliases (entity TEXT NOT NULL, local_id INTEGER NOT NULL, server_id INTEGER NOT NULL, PRIMARY KEY(entity, local_id))',
        );
        await db.execute(
          'CREATE TABLE undo_deletions (id INTEGER PRIMARY KEY, data TEXT NOT NULL, prior_outbox TEXT)',
        );
        await db.execute(
          'CREATE TABLE metadata (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
        );
      },
      onUpgrade: (db, oldVersion, _) async {
        if (oldVersion < 2) {
          await db.execute('ALTER TABLE records ADD COLUMN user_id TEXT');
          await db.execute(
            "ALTER TABLE records ADD COLUMN sync_status TEXT NOT NULL DEFAULT 'synced'",
          );
          await db.execute('ALTER TABLE records ADD COLUMN updated_at TEXT');
          await db.update('records', {
            'user_id': owner,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          });
        }
      },
    );
    _owner = owner;
  }

  Future<void> close() => exclusive(() async {
    final db = _db;
    _db = null;
    _owner = null;
    await db?.close();
    revision.value++;
  });

  Future<void> purge(String owner) async {
    await close();
    final directory = await getApplicationSupportDirectory();
    await deleteDatabase('${directory.path}/finora-vault-$owner.db');
    await _secure.delete(key: '$_keyPrefix$owner');
  }

  Future<bool> get initialized async {
    if (!ready) return false;
    final rows = await _db!.query(
      'metadata',
      where: 'key = ?',
      whereArgs: ['initialized'],
    );
    return rows.isNotEmpty;
  }

  // Read models share the encrypted vault and are isolated by its owner.
  /// Returns a saved response that is still current.
  Future<dynamic> cachedResponse(String key) =>
      _readSaved(['$_savedReadPrefix$key']);

  /// Returns a saved response even when a newer server copy may exist.
  Future<dynamic> savedResponse(String key) =>
      _readSaved(['$_savedReadPrefix$key', '$_staleReadPrefix$key']);

  Future<dynamic> _readSaved(List<String> keys) async {
    final db = _db;
    if (db == null) return null;
    for (final key in keys) {
      final rows = await db.query(
        'metadata',
        where: 'key = ?',
        whereArgs: [key],
      );
      if (rows.isNotEmpty) return jsonDecode(rows.first['value'] as String);
    }
    return null;
  }

  /// Saves a response. [generation] is the value of [readGeneration] when the
  /// request began, so a reply that predates a change is not treated as current.
  Future<void> cacheResponse(
    String owner,
    String key,
    dynamic value, {
    int? generation,
  }) async {
    await exclusive(() async {
      if (_owner != owner || _db == null || value == null) return;
      final current = generation == null || generation == _readGeneration;
      await _db!.transaction((db) async {
        await db.delete(
          'metadata',
          where: 'key IN (?, ?)',
          whereArgs: ['$_savedReadPrefix$key', '$_staleReadPrefix$key'],
        );
        await db.insert('metadata', {
          'key': '${current ? _savedReadPrefix : _staleReadPrefix}$key',
          'value': jsonEncode(value),
        });
      });
    });
  }

  /// Marks saved responses as outdated but keeps them for offline use. Limit
  /// this to one resource with [root]. Generated AI text is unaffected.
  Future<void> markReadsStale({String root = ''}) => exclusive(() async {
    _readGeneration++;
    await _db?.rawUpdate(
      'UPDATE OR REPLACE metadata SET key = ? || substr(key, ?) '
      'WHERE key LIKE ? AND key NOT LIKE ?',
      [
        _staleReadPrefix,
        _savedReadPrefix.length + 1,
        '$_savedReadPrefix$root%',
        '$_savedReadPrefix$_generatedReadPrefix%',
      ],
    );
  });

  Future<List<Json>> rows(String entity, [DatabaseExecutor? executor]) async {
    final db = executor ?? _db!;
    final rows = await db.query(
      'records',
      where: 'entity = ?',
      whereArgs: [entity],
    );
    return rows
        .map((row) => jsonDecode(row['data'] as String) as Json)
        .toList();
  }

  Future<int> _resolveId(DatabaseExecutor db, String entity, int id) async {
    final aliases = await db.query(
      'id_aliases',
      where: 'entity = ? AND local_id = ?',
      whereArgs: [entity, id],
    );
    return aliases.isEmpty ? id : aliases.first['server_id'] as int;
  }

  Future<Json?> record(
    String entity,
    int id, [
    DatabaseExecutor? executor,
  ]) async {
    final db = executor ?? _db!;
    final resolved = await _resolveId(db, entity, id);
    final rows = await db.query(
      'records',
      where: 'entity = ? AND id = ?',
      whereArgs: [entity, resolved],
    );
    return rows.isEmpty
        ? null
        : jsonDecode(rows.first['data'] as String) as Json;
  }

  Future<void> _put(
    DatabaseExecutor db,
    String entity,
    Json row, {
    String syncStatus = _syncSynced,
  }) async {
    final updatedAt = _isoTimestamp(row['updated_at']);
    row['user_id'] = row['user_id'] ?? _owner;
    row['sync_status'] = syncStatus;
    row['updated_at'] = updatedAt;
    await db.insert('records', {
      'entity': entity,
      'id': int.parse('${row['id']}'),
      'user_id': '${row['user_id'] ?? _owner ?? ''}',
      'sync_status': syncStatus,
      'updated_at': updatedAt,
      'data': jsonEncode(row),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  String _isoTimestamp(dynamic value) {
    if (value is String && DateTime.tryParse(value) != null) {
      return DateTime.parse(value).toUtc().toIso8601String();
    }
    final millis = value is num
        ? value.toInt()
        : int.tryParse('${value ?? ''}');
    if (millis != null && millis > 0) {
      return DateTime.fromMillisecondsSinceEpoch(
        millis,
        isUtc: true,
      ).toIso8601String();
    }
    return DateTime.now().toUtc().toIso8601String();
  }

  /// Seeds a guest vault with system categories so tracking works offline.
  Future<void> initializeGuestVault() => exclusive(() async {
    if (!ready || _owner == null) return;
    if (await initialized) return;
    await _db!.transaction((db) async {
      for (final category in guestSystemCategories) {
        await _put(db, 'categories', {
          ...category,
          'user_id': null,
          'is_system': true,
          'is_selectable': true,
        });
      }
      await db.insert('metadata', {
        'key': 'initialized',
        'value': DateTime.now().toUtc().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
    revision.value++;
  });

  Future<bool> hasUserCreatedData() async {
    if (!ready) return false;
    final accounts = await rows('accounts');
    final transactions = await rows('transactions');
    final budgets = await rows('budgets');
    final customCategories = (await rows('categories'))
        .where((row) => row['is_system'] != true && row['is_system'] != 1);
    return accounts.isNotEmpty ||
        transactions.isNotEmpty ||
        budgets.isNotEmpty ||
        customCategories.isNotEmpty;
  }

  Future<Json> exportLedger() async {
    return {
      for (final entity in _localEntities) entity: await rows(entity),
      'outbox': await pending(),
    };
  }

  /// Copies guest records into the signed-in vault and queues cloud creates.
  Future<void> importClaimedRecords(Json ledger) => exclusive(() async {
    if (!ready || !await initialized) {
      throw StateError('Offline data is not initialized');
    }
    await _db!.transaction((db) async {
      for (final entity in const ['accounts', 'categories', 'transactions']) {
        for (final row
            in (ledger[entity] as List? ?? const []).whereType<Json>()) {
          if (entity == 'categories' &&
              (row['is_system'] == true || row['is_system'] == 1)) {
            continue;
          }
          final next = Map<String, dynamic>.from(row)
            ..['user_id'] = _owner
            ..['sync_status'] = _syncPending
            ..['updated_at'] = DateTime.now().toUtc().toIso8601String();
          if (entity == 'transactions') next['_offline_editable'] = true;
          await _put(db, entity, next, syncStatus: _syncPending);
          await db.insert('outbox', {
            'operation_id': createUniqueId(),
            'entity': entity,
            'record_id': int.parse('${next['id']}'),
            'action': 'create',
            'payload': jsonEncode(next),
          });
        }
      }
      for (final row
          in (ledger['budgets'] as List? ?? const []).whereType<Json>()) {
        final next = Map<String, dynamic>.from(row)
          ..['user_id'] = _owner
          ..['sync_status'] = _syncPending
          ..['updated_at'] = DateTime.now().toUtc().toIso8601String();
        await _put(db, 'budgets', next, syncStatus: _syncPending);
      }
    });
    revision.value++;
    refreshed.value++;
    onLocalChange?.call();
  });

  Future<void> replaceSnapshot(Json snapshot) async {
    await _db!.transaction((db) async {
      final pending =
          Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM outbox'),
          ) ??
          0;
      if (pending != 0) return;
      await db.delete('records');
      for (final entity in _entities) {
        for (final row in (snapshot[entity] as List).whereType<Json>()) {
          await _put(db, entity, row);
        }
      }
      await db.insert('metadata', {
        'key': 'initialized',
        'value': DateTime.now().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
    revision.value++;
  }

  Future<void> discardAndReplace(Json snapshot) async {
    await _db!.transaction((db) async {
      await db.delete('outbox');
      await db.delete('undo_deletions');
      await db.delete('records');
      for (final entity in _entities) {
        for (final row in (snapshot[entity] as List).whereType<Json>()) {
          await _put(db, entity, row);
        }
      }
    });
    revision.value++;
  }

  Future<List<Json>> pending() async {
    if (!ready) return [];
    final rows = await _db!.query('outbox', orderBy: 'sequence');
    return rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  Future<void> markAttempted(int sequence) => _db!
      .update(
        'outbox',
        {'attempted': 1, 'error': null},
        where: 'sequence = ?',
        whereArgs: [sequence],
      )
      .then((_) {});

  Future<void> markError(int sequence, String error) => _db!
      .update(
        'outbox',
        {'error': error},
        where: 'sequence = ?',
        whereArgs: [sequence],
      )
      .then((_) {});

  Future<Json> mutate(
    String entity,
    String action,
    Json payload, {
    int? id,
  }) => exclusive(() async {
    if (!ready || !await initialized) {
      throw StateError('Offline data is not initialized');
    }
    if (!_localEntities.contains(entity)) throw ArgumentError.value(entity);
    final result = await _db!.transaction((db) async {
      final recordId = id == null
          ? _localIdStart +
                DateTime.now().microsecondsSinceEpoch % 1000000000000
          : await _resolveId(db, entity, id);
      payload = Map<String, dynamic>.from(payload);
      for (final entry in const {
        'source_account_id': 'accounts',
        'destination_id': 'accounts',
        'linked_bank_account_id': 'accounts',
        'category_id': 'categories',
        'parent_category_id': 'categories',
      }.entries) {
        final value = int.tryParse('${payload[entry.key]}');
        if (value != null) {
          payload[entry.key] = await _resolveId(db, entry.value, value);
        }
      }
      final existing = await record(entity, recordId, db);
      if (action != 'create' && existing == null) {
        throw StateError('Record not found');
      }
      final queued = await db.query(
        'outbox',
        where: 'entity = ? AND record_id = ?',
        whereArgs: [entity, recordId],
      );
      final prior = queued.isEmpty ? null : queued.first;
      if (prior?['attempted'] == 1) {
        throw StateError(
          'This change is awaiting sync. Sync it before editing again.',
        );
      }
      if (entity == 'transactions') {
        if (existing != null && existing['_offline_editable'] != true) {
          throw StateError('This transaction requires an online connection.');
        }
        await _applyBalance(db, existing, reverse: true);
      }
      final next = <String, dynamic>{
        ...?existing,
        ...payload,
        'id': recordId,
        if (action == 'create')
          'created_at': DateTime.now().millisecondsSinceEpoch,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'user_id': _owner,
        'sync_status': _syncPending,
        if (entity == 'transactions') '_offline_editable': true,
        if (entity == 'categories' && action == 'create') ...{
          'user_id': int.tryParse(_owner!) ?? _owner,
          'is_system': false,
          'is_selectable': true,
          'sort_order': 100,
        },
      };
      if (entity == 'accounts') {
        final opening = _money(next['balance']);
        final oldOpening = _money(existing?['balance']);
        next['current_balance'] =
            _money(existing?['current_balance']) + opening - oldOpening;
        if (next['type'] == 'credit_card' && payload.containsKey('balance')) {
          next['balance'] = -opening.abs();
          next['current_balance'] =
              _money(existing?['current_balance']) - opening.abs() - oldOpening;
        }
        if (next['is_default'] == true) {
          for (final account in await rows('accounts', db)) {
            if (account['id'] != recordId &&
                (account['is_default'] == true || account['is_default'] == 1)) {
              account['is_default'] = false;
              await _put(db, 'accounts', account);
            }
          }
        }
      }
      if (entity == 'categories' &&
          existing != null &&
          (existing['is_system'] == true || existing['is_system'] == 1)) {
        throw StateError('System categories cannot be edited.');
      }
      if (existing != null &&
          payload.containsKey('name') &&
          (entity == 'accounts' || entity == 'categories')) {
        for (final transaction in await rows('transactions', db)) {
          var changed = false;
          if (entity == 'accounts' &&
              '${transaction['source_account_id']}' == '$recordId') {
            transaction['account'] = next['name'];
            transaction['source_account_name'] = next['name'];
            changed = true;
          }
          if (entity == 'accounts' &&
              transaction['destination_type'] == 'ACCOUNT' &&
              '${transaction['destination_id']}' == '$recordId') {
            transaction['to_account'] = next['name'];
            transaction['destination_name'] = next['name'];
            changed = true;
          }
          if (entity == 'categories' &&
              '${transaction['category_id']}' == '$recordId') {
            transaction['category'] = next['name'];
            changed = true;
          }
          if (changed) await _put(db, 'transactions', transaction);
        }
      }
      if (entity == 'transactions' && action != 'delete') {
        await _decorateTransaction(db, next);
        await _applyBalance(db, next);
      }
      if (action == 'delete') {
        await db.insert('undo_deletions', {
          'id': recordId,
          'data': jsonEncode(existing),
          'prior_outbox': prior == null ? null : jsonEncode(prior),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        await db.delete(
          'records',
          where: 'entity = ? AND id = ?',
          whereArgs: [entity, recordId],
        );
      } else {
        await _put(db, entity, next, syncStatus: _syncPending);
      }
      if (entity == 'budgets') return next;
      if (prior != null) {
        final originalAction = prior['action'] as String;
        if (originalAction == 'create' && action == 'delete') {
          await db.delete(
            'outbox',
            where: 'sequence = ?',
            whereArgs: [prior['sequence']],
          );
        } else {
          final merged = <String, dynamic>{
            ...jsonDecode(prior['payload'] as String) as Json,
            ...payload,
          };
          await db.update(
            'outbox',
            {
              'action': action == 'delete' ? 'delete' : originalAction,
              'payload': jsonEncode(action == 'delete' ? payload : merged),
              'error': null,
            },
            where: 'sequence = ?',
            whereArgs: [prior['sequence']],
          );
        }
      } else {
        await db.insert('outbox', {
          'operation_id': createUniqueId(),
          'entity': entity,
          'record_id': recordId,
          'action': action,
          'base_version': existing?['_sync_version'],
          'payload': jsonEncode(payload),
        });
      }
      return next;
    });
    revision.value++;
    refreshed.value++;
    onLocalChange?.call();
    return result;
  });

  /// Undo a deletion while it is still only on this device.
  Future<bool> undoDeletion(int id) => exclusive(() async {
    if (!ready) return false;
    final restored = await _db!.transaction((db) async {
      final resolved = await _resolveId(db, 'transactions', id);
      final saved = await db.query(
        'undo_deletions',
        where: 'id = ?',
        whereArgs: [resolved],
      );
      if (saved.isEmpty) return false;
      final queue = await db.query(
        'outbox',
        where: 'entity = ? AND record_id = ?',
        whereArgs: ['transactions', resolved],
      );
      if (queue.isNotEmpty && queue.first['attempted'] == 1) return false;
      final row = jsonDecode(saved.first['data'] as String) as Json;
      await _put(db, 'transactions', row);
      await _applyBalance(db, row);
      await db.delete(
        'outbox',
        where: 'entity = ? AND record_id = ?',
        whereArgs: ['transactions', resolved],
      );
      final prior = saved.first['prior_outbox'];
      if (prior != null) {
        await db.insert('outbox', jsonDecode(prior as String) as Json);
      }
      await db.delete('undo_deletions', where: 'id = ?', whereArgs: [resolved]);
      return true;
    });
    if (restored) {
      revision.value++;
      refreshed.value++;
      onLocalChange?.call();
    }
    return restored;
  });

  double _money(dynamic value) =>
      ((double.tryParse('${value ?? 0}') ?? 0) * 100).round() / 100;

  Future<void> _decorateTransaction(DatabaseExecutor db, Json row) async {
    final account = await record(
      'accounts',
      (row['source_account_id'] as num).toInt(),
      db,
    );
    if (account == null) throw StateError('Account not found');
    final categoryId = row['category_id'];
    final category = categoryId == null
        ? null
        : await record('categories', (categoryId as num).toInt(), db);
    row['account'] = account['name'];
    row['source_account_name'] = account['name'];
    row['category'] = category?['name'] ?? 'N/A';
    if (row['destination_id'] != null && row['destination_type'] == 'ACCOUNT') {
      final destination = await record(
        'accounts',
        (row['destination_id'] as num).toInt(),
        db,
      );
      if (destination == null) {
        throw StateError('Destination account not found');
      }
      row['to_account'] = destination['name'];
      row['destination_name'] = destination['name'];
    }
  }

  Future<void> _applyBalance(
    DatabaseExecutor db,
    Json? transaction, {
    bool reverse = false,
  }) async {
    if (transaction == null) return;
    final amount = _money(transaction['amount']) * (reverse ? -1 : 1);
    final type = transaction['type'];
    final changes = <int, double>{};
    final source = int.tryParse('${transaction['source_account_id']}');
    if (source == null) return;
    changes[source] = type == 'income' ? amount : -amount;
    if (type == 'transfer' && transaction['destination_type'] == 'ACCOUNT') {
      final destination = int.tryParse('${transaction['destination_id']}');
      if (destination != null) {
        changes[destination] = (changes[destination] ?? 0) + amount;
      }
    }
    for (final entry in changes.entries) {
      final account = await record('accounts', entry.key, db);
      if (account == null) throw StateError('Account not found');
      account['current_balance'] = _money(
        _money(account['current_balance']) + entry.value,
      );
      if (account['type'] == 'credit_card' && account['credit_limit'] != null) {
        final limit = _money(account['credit_limit']);
        account['available_credit'] =
            (limit + _money(account['current_balance'])).clamp(0, limit);
      }
      await _put(db, 'accounts', account);
    }
  }

  Future<void> acknowledge(Json operation, Json response) async {
    await _db!.transaction((db) async {
      final entity = operation['entity'] as String;
      final oldId = operation['record_id'] as int;
      final newId = int.parse('${response['id']}');
      if (operation['action'] != 'delete') {
        final previous = await record(entity, oldId, db);
        if (oldId != newId) {
          await db.insert('id_aliases', {
            'entity': entity,
            'local_id': oldId,
            'server_id': newId,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
          await db.delete(
            'records',
            where: 'entity = ? AND id = ?',
            whereArgs: [entity, oldId],
          );
          final all = await db.query('records');
          final referenceKeys = switch (entity) {
            'accounts' => [
              'source_account_id',
              'destination_id',
              'linked_bank_account_id',
            ],
            'categories' => ['category_id', 'parent_category_id'],
            _ => <String>[],
          };
          for (final item in all) {
            final data = jsonDecode(item['data'] as String) as Json;
            var changed = false;
            for (final key in referenceKeys) {
              if ('${data[key]}' == '$oldId') {
                data[key] = newId;
                changed = true;
              }
            }
            if (changed) await _put(db, item['entity'] as String, data);
          }
          final queue = await db.query('outbox');
          for (final item in queue) {
            final data = jsonDecode(item['payload'] as String) as Json;
            var changed = false;
            for (final key in referenceKeys) {
              if ('${data[key]}' == '$oldId') {
                data[key] = newId;
                changed = true;
              }
            }
            if (changed) {
              await db.update(
                'outbox',
                {'payload': jsonEncode(data)},
                where: 'sequence = ?',
                whereArgs: [item['sequence']],
              );
            }
          }
        }
        // Preserve local balances, which already include other pending postings.
        final local = previous;
        if (entity == 'accounts' && local != null) {
          response['current_balance'] = local['current_balance'];
        }
        await _put(db, entity, response, syncStatus: _syncSynced);
      }
      if (operation['action'] == 'delete') {
        await db.delete(
          'undo_deletions',
          where: 'id = ?',
          whereArgs: [operation['record_id']],
        );
      }
      await db.delete(
        'outbox',
        where: 'sequence = ?',
        whereArgs: [operation['sequence']],
      );
    });
    revision.value++;
  }
}

final offlineStore = OfflineStore();

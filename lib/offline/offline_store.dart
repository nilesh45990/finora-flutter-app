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

  /// Entries kept on this device until the user chooses an account.
  final int held;

  const OfflineSyncOverview({
    this.lastSyncedAt,
    this.counts = const {},
    this.pending = const [],
    this.savedResponses = 0,
    this.held = 0,
  });
}

const _entities = ['accounts', 'categories', 'transactions'];
const planningEntities = ['budgets', 'goals', 'liabilities', 'recurring'];
const _localEntities = [
  'accounts',
  'categories',
  'transactions',
  ...planningEntities,
];
const _localIdStart = 4000000000000000;
const _keyPrefix = 'hisabniti.vault.key.';
const _vaultFilePrefix = 'hisabniti-vault-';
const _savedReadPrefix = 'read:';
const _staleReadPrefix = 'stale:';
const _generatedReadPrefix = 'generated:';
const _vaultSchemaVersion = 3;
const _heldTable = 'held_transactions';

/// Marks a transaction that has no account yet and so cannot be synced.
const heldTransactionKey = '_held';
const _syncPending = 'pending';
const _syncSynced = 'synced';
const _secure = FlutterSecureStorage();

const accountDestination = 'ACCOUNT';
const goalDestination = 'GOAL';
const liabilityDestination = 'LIABILITY';
const liabilityPaymentCategoryId = 10;
const unallocatedSplitSource = 'UNALLOCATED';
const _liquidLiabilitySources = {'bank', 'cash', 'wallet'};
const _unsupportedLiabilityTypes = {
  'CREDIT_CARD',
  'CREDIT_CARD_EMI',
  'NO_COST_EMI',
  'LINE_OF_CREDIT',
  'OVERDRAFT',
};
const _flexiblePaymentFrequency = 'FLEXIBLE';
const _monthlyPaymentFrequency = 'MONTHLY';
const _activeLiabilityStatus = 'ACTIVE';
const _paidOffLiabilityStatus = 'PAID_OFF';
const _liabilityDueBeforeKey = '_liability_due_before';
const _liabilityStatusBeforeKey = '_liability_status_before';
const _liabilityInstallmentsBeforeKey = '_liability_installments_before';
const _liabilityLastPaymentBeforeKey = '_liability_last_payment_before';

bool isLinkedPosting(Json row) {
  final destination = '${row['destination_type'] ?? ''}';
  if (destination == goalDestination || destination == liabilityDestination) {
    return true;
  }
  return row['type'] == 'expense' &&
      int.tryParse('${row['category_id']}') == liabilityPaymentCategoryId;
}

bool isLinkedLedgerOperation(Json item) {
  if (item['entity'] != 'transactions') return false;
  final raw = item['payload'];
  final payload = raw is String ? jsonDecode(raw) : raw;
  if (payload is! Map) return false;
  return isLinkedPosting(Map<String, dynamic>.from(payload));
}

bool isLiabilityPayment(Json row) {
  final destination = '${row['destination_type'] ?? ''}';
  return destination == liabilityDestination ||
      (row['type'] == 'expense' &&
          int.tryParse('${row['category_id']}') == liabilityPaymentCategoryId);
}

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
      held:
          Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM $_heldTable'),
          ) ??
          0,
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
      '${directory.path}/$_vaultFilePrefix$owner.db',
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
        await _createHeldTable(db);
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
        if (oldVersion < 3) await _createHeldTable(db);
      },
    );
    _owner = owner;
  }

  // Held entries live outside `records`, so replacing the server snapshot,
  // balances, reports and the upload queue never touch them.
  Future<void> _createHeldTable(DatabaseExecutor db) => db.execute(
    'CREATE TABLE $_heldTable (id INTEGER PRIMARY KEY, data TEXT NOT NULL)',
  );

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
    await deleteDatabase('${directory.path}/$_vaultFilePrefix$owner.db');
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

  Future<String?> get ledgerRevision async {
    final db = _db;
    if (db == null) return null;
    final rows = await db.query(
      'metadata',
      where: 'key = ?',
      whereArgs: ['transaction_cursor'],
    );
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> _saveLedgerRevision(DatabaseExecutor db, Json snapshot) async {
    final value = snapshot['ledger_revision'];
    if (value is! String || !RegExp(r'^\d+$').hasMatch(value)) return;
    await db.insert('metadata', {
      'key': 'transaction_cursor',
      'value': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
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
    final held = await heldTransactions();
    final customCategories = (await rows('categories'))
        .where((row) => row['is_system'] != true && row['is_system'] != 1);
    var planning = false;
    for (final entity in planningEntities) {
      if ((await rows(entity)).isNotEmpty) {
        planning = true;
        break;
      }
    }
    return accounts.isNotEmpty ||
        transactions.isNotEmpty ||
        planning ||
        held.isNotEmpty ||
        customCategories.isNotEmpty;
  }

  Future<Json> exportLedger() async {
    return {
      for (final entity in _localEntities) entity: await rows(entity),
      'outbox': await pending(),
      _heldTable: await heldTransactions(),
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
          if (entity == 'transactions' &&
              row['_local_only_recurring'] == true) {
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
      for (final entity in planningEntities) {
        for (final row
            in (ledger[entity] as List? ?? const []).whereType<Json>()) {
          final next = Map<String, dynamic>.from(row)
            ..['user_id'] = _owner
            ..['sync_status'] = _syncPending
            ..['updated_at'] = DateTime.now().toUtc().toIso8601String();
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
          in (ledger[_heldTable] as List? ?? const []).whereType<Json>()) {
        await _putHeld(db, row);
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
            await db.rawQuery(
              "SELECT COUNT(*) FROM outbox WHERE entity IN ('accounts', 'categories', 'transactions')",
            ),
          ) ??
          0;
      if (pending != 0) return;
      for (final entity in _entities) {
        final existing = await db.query(
          'records',
          where: 'entity = ?',
          whereArgs: [entity],
        );
        for (final row in existing) {
          if (row['sync_status'] == _syncPending) continue;
          await db.delete(
            'records',
            where: 'entity = ? AND id = ?',
            whereArgs: [entity, row['id']],
          );
        }
        for (final row in (snapshot[entity] as List).whereType<Json>()) {
          final id = int.parse('${row['id']}');
          final local = await record(entity, id, db);
          if (local != null && local['sync_status'] == _syncPending) continue;
          await _put(db, entity, row);
        }
      }
      await _saveLedgerRevision(db, snapshot);
      await db.insert('metadata', {
        'key': 'initialized',
        'value': DateTime.now().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await _recomputeGoalProgress(db);
    });
    revision.value++;
  }

  /// Apply only server changes when no ledger upload is pending.
  Future<bool> applyTransactionChanges(
    Json changes,
    String expectedCursor,
  ) async {
    final db = _db;
    if (db == null) return false;
    final applied = await db.transaction((txn) async {
      final cursor = await txn.query(
        'metadata',
        where: 'key = ?',
        whereArgs: ['transaction_cursor'],
      );
      if (cursor.isEmpty || cursor.first['value'] != expectedCursor) {
        return false;
      }
      final queue = await txn.query(
        'outbox',
        where: "entity IN ('accounts', 'categories', 'transactions')",
        limit: 1,
      );
      if (queue.isNotEmpty) return false;
      final next = changes['ledger_revision'];
      if (next is! String ||
          !RegExp(r'^\d+$').hasMatch(next) ||
          changes['transactions'] is! List ||
          changes['deleted'] is! List ||
          changes['accounts'] is! List) {
        throw StateError('Invalid transaction changes');
      }
      for (final id in changes['deleted'] as List) {
        await txn.delete(
          'records',
          where: 'entity = ? AND id = ?',
          whereArgs: ['transactions', int.parse('$id')],
        );
      }
      for (final row in (changes['transactions'] as List).whereType<Json>()) {
        await _put(txn, 'transactions', row);
      }
      for (final row in (changes['accounts'] as List).whereType<Json>()) {
        await _put(txn, 'accounts', row);
      }
      await _saveLedgerRevision(txn, changes);
      await _recomputeGoalProgress(txn);
      return true;
    });
    if (applied) {
      revision.value++;
      refreshed.value++;
    }
    return applied;
  }

  Future<void> discardAndReplace(Json snapshot) async {
    await _db!.transaction((db) async {
      await db.delete('outbox');
      await db.delete('undo_deletions');
      await db.delete('records');
      await db.delete(
        'metadata',
        where: 'key = ?',
        whereArgs: ['transaction_cursor'],
      );
      await _saveLedgerRevision(db, snapshot);
      for (final entity in _entities) {
        for (final row in (snapshot[entity] as List).whereType<Json>()) {
          await _put(db, entity, row);
        }
      }
    });
    revision.value++;
  }

  Future<List<Json>> pending({Iterable<String>? entities}) async {
    if (!ready) return [];
    final rows = await _db!.query('outbox', orderBy: 'sequence');
    final pending = rows.map((row) => Map<String, dynamic>.from(row)).toList();
    if (entities == null) return pending;
    final allowed = entities.toSet();
    return pending.where((row) => allowed.contains(row['entity'])).toList();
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

  /// Records a server refusal and lets the user edit or delete the change.
  Future<void> markRejected(int sequence, String error) => _db!
      .update(
        'outbox',
        {'attempted': 0, 'error': error},
        where: 'sequence = ?',
        whereArgs: [sequence],
      )
      .then((_) {});

  int _newLocalId() =>
      _localIdStart + DateTime.now().microsecondsSinceEpoch % 1000000000000;

  Future<void> _putHeld(DatabaseExecutor db, Json row) => db.insert(
    _heldTable,
    {'id': int.parse('${row['id']}'), 'data': jsonEncode(row)},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  Future<Json> _readHeld(DatabaseExecutor db, String data) async {
    final row = jsonDecode(data) as Json;
    final categoryId = int.tryParse('${row['category_id']}');
    // A custom category gets a new ID once it syncs, so look it up each time.
    final category = categoryId == null
        ? null
        : await record('categories', categoryId, db);
    row['category_id'] = category?['id'];
    row['category'] = category?['name'];
    return row;
  }

  /// Transactions waiting for an account. They are never uploaded or counted.
  Future<List<Json>> heldTransactions() async {
    final db = _db;
    if (db == null) return [];
    return [
      for (final row in await db.query(_heldTable))
        await _readHeld(db, row['data'] as String),
    ];
  }

  Future<Json?> heldTransaction(int id) async {
    final db = _db;
    if (db == null) return null;
    final rows = await db.query(_heldTable, where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : _readHeld(db, rows.first['data'] as String);
  }

  /// Saves an entry without an account. Pass [id] to replace a held entry.
  Future<Json> holdTransaction(Json payload, {int? id}) => exclusive(() async {
    if (!ready || !await initialized) {
      throw StateError('Offline data is not initialized');
    }
    final now = DateTime.now();
    final previous = id == null ? null : await heldTransaction(id);
    final row = <String, dynamic>{
      ...payload,
      'id': id ?? _newLocalId(),
      'created_at': previous?['created_at'] ?? now.millisecondsSinceEpoch,
      'updated_at': now.toUtc().toIso8601String(),
      heldTransactionKey: true,
    };
    await _putHeld(_db!, row);
    _notifyHeldChanged();
    return row;
  });

  /// Returns false when [id] is not a held entry.
  Future<bool> deleteHeldTransaction(int id) => exclusive(() async {
    final held = await heldTransaction(id);
    if (held == null) return false;
    await _db!.transaction((db) async {
      await db.insert('undo_deletions', {
        'id': id,
        'data': jsonEncode(held),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      await db.delete(_heldTable, where: 'id = ?', whereArgs: [id]);
    });
    _notifyHeldChanged();
    return true;
  });

  void _notifyHeldChanged() {
    revision.value++;
    refreshed.value++;
  }

  /// Pass [heldId] when creating a transaction from a held entry, so the entry
  /// is removed in the same commit.
  Future<Json> mutate(
    String entity,
    String action,
    Json payload, {
    int? id,
    int? heldId,
    bool queue = true,
  }) => exclusive(() async {
    if (!ready || !await initialized) {
      throw StateError('Offline data is not initialized');
    }
    if (!_localEntities.contains(entity)) throw ArgumentError.value(entity);
    final result = await _db!.transaction((db) async {
      final recordId = id == null
          ? _newLocalId()
          : await _resolveId(db, entity, id);
      payload = Map<String, dynamic>.from(payload);
      for (final entry in const {
        'source_account_id': 'accounts',
        'sourceAccountId': 'accounts',
        'linked_bank_account_id': 'accounts',
        'linked_account_id': 'accounts',
        'category_id': 'categories',
        'categoryId': 'categories',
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
      if (entity == 'transactions') {
        await _resolveTransactionDestination(db, payload, existing);
        _normalizeLinkedPosting(payload, existing);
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
        if (existing != null &&
            isLiabilityPayment(existing) &&
            action == 'update') {
          throw StateError(
            'Liability payments cannot be edited because they update the linked liability.',
          );
        }
        await _applyBalance(db, existing, reverse: true);
        await _applyLinkedPosting(db, existing, reverse: true);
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
          (entity == 'accounts' ||
              entity == 'categories' ||
              entity == 'goals' ||
              entity == 'liabilities')) {
        for (final transaction in await rows('transactions', db)) {
          var changed = false;
          if (entity == 'accounts' &&
              '${transaction['source_account_id']}' == '$recordId') {
            transaction['account'] = next['name'];
            transaction['source_account_name'] = next['name'];
            changed = true;
          }
          if (entity == 'accounts' &&
              transaction['destination_type'] == accountDestination &&
              '${transaction['destination_id']}' == '$recordId') {
            transaction['to_account'] = next['name'];
            transaction['destination_name'] = next['name'];
            changed = true;
          }
          if (entity == 'goals' &&
              transaction['destination_type'] == goalDestination &&
              '${transaction['destination_id']}' == '$recordId') {
            transaction['to_account'] = next['name'];
            transaction['destination_name'] = next['name'];
            changed = true;
          }
          if (entity == 'liabilities' &&
              transaction['destination_type'] == liabilityDestination &&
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
        await _applyLinkedPosting(db, next);
      }
      if (action == 'delete') {
        if (entity == 'transactions' && existing != null) {
          payload = {
            ...payload,
            'type': existing['type'],
            'category_id': existing['category_id'],
            'destination_type': existing['destination_type'],
            'destination_id': existing['destination_id'],
          };
        }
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
      if (heldId != null) {
        await db.delete(_heldTable, where: 'id = ?', whereArgs: [heldId]);
      }
      if (!queue) return next;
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
      if (row[heldTransactionKey] == true) {
        await _putHeld(db, row);
        await db.delete(
          'undo_deletions',
          where: 'id = ?',
          whereArgs: [resolved],
        );
        return true;
      }
      await _put(db, 'transactions', row);
      await _applyBalance(db, row);
      await _applyLinkedPosting(db, row);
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
    if (row['destination_id'] != null) {
      final destinationType =
          '${row['destination_type'] ?? accountDestination}';
      final destinationEntity = destinationType == goalDestination
          ? 'goals'
          : destinationType == liabilityDestination
          ? 'liabilities'
          : 'accounts';
      if (destinationType == accountDestination ||
          destinationType == goalDestination ||
          destinationType == liabilityDestination) {
        final destination = await record(
          destinationEntity,
          (row['destination_id'] as num).toInt(),
          db,
        );
        if (destination == null) {
          throw StateError(
            destinationType == goalDestination
                ? 'Destination goal not found'
                : destinationType == liabilityDestination
                ? 'Destination liability not found'
                : 'Destination account not found',
          );
        }
        row['to_account'] = destination['name'];
        row['destination_name'] = destination['name'];
      }
    }
  }

  Future<void> _resolveTransactionDestination(
    DatabaseExecutor db,
    Json payload,
    Json? existing,
  ) async {
    final destinationType =
        '${payload['destination_type'] ?? existing?['destination_type'] ?? accountDestination}';
    final destinationEntity = destinationType == goalDestination
        ? 'goals'
        : destinationType == liabilityDestination
        ? 'liabilities'
        : 'accounts';
    for (final key in const ['destination_id', 'destinationId']) {
      final value = int.tryParse('${payload[key]}');
      if (value != null) {
        payload[key] = await _resolveId(db, destinationEntity, value);
      }
    }
  }

  void _normalizeLinkedPosting(Json payload, Json? existing) {
    final next = {...?existing, ...payload};
    if (!isLinkedPosting(next) && !isLiabilityPayment(next)) return;
    if (isLiabilityPayment(next)) {
      payload['type'] = 'expense';
      payload['category_id'] = liabilityPaymentCategoryId;
      payload['destination_type'] = liabilityDestination;
      payload['split_source'] =
          payload['split_source'] ?? unallocatedSplitSource;
      return;
    }
    if ('${next['destination_type']}' == goalDestination) {
      payload['type'] = 'transfer';
      payload['destination_type'] = goalDestination;
    }
  }

  Future<void> _applyLinkedPosting(
    DatabaseExecutor db,
    Json? transaction, {
    bool reverse = false,
  }) async {
    if (transaction == null || !isLinkedPosting(transaction)) return;
    if ('${transaction['destination_type']}' == goalDestination) {
      await _applyGoalContribution(db, transaction, reverse: reverse);
      return;
    }
    if (isLiabilityPayment(transaction)) {
      await _applyLiabilityPayment(db, transaction, reverse: reverse);
    }
  }

  Future<void> _applyGoalContribution(
    DatabaseExecutor db,
    Json transaction, {
    required bool reverse,
  }) async {
    if (transaction['type'] != 'transfer') {
      throw StateError('Goal contributions must use the transfer type.');
    }
    final goalId = int.tryParse('${transaction['destination_id']}');
    if (goalId == null) throw StateError('Choose a destination goal.');
    final goal = await record('goals', goalId, db);
    if (goal == null) throw StateError('Destination goal not found');
    final amount = _money(transaction['amount']) * (reverse ? -1 : 1);
    final contributed = _money(
      (_money(goal['contributed_amount']) + amount).clamp(0, double.infinity),
    );
    final target = _money(goal['target_amount']);
    goal['contributed_amount'] = contributed;
    goal['achieved_contribution'] = target > 0
        ? ((contributed / target) * 10000).round() / 100
        : 0;
    await _put(
      db,
      'goals',
      goal,
      syncStatus: '${goal['sync_status'] ?? _syncSynced}',
    );
  }

  Future<void> _applyLiabilityPayment(
    DatabaseExecutor db,
    Json transaction, {
    required bool reverse,
  }) async {
    final liabilityId = int.tryParse('${transaction['destination_id']}');
    if (liabilityId == null) {
      throw StateError('A liability is required for a liability payment.');
    }
    final liability = await record('liabilities', liabilityId, db);
    if (liability == null) throw StateError('Destination liability not found');
    if (reverse) {
      if (transaction.containsKey(_liabilityDueBeforeKey)) {
        liability['next_due_date'] = transaction[_liabilityDueBeforeKey];
      }
      if (transaction.containsKey(_liabilityStatusBeforeKey)) {
        liability['status'] = transaction[_liabilityStatusBeforeKey];
      }
      if (transaction.containsKey(_liabilityInstallmentsBeforeKey)) {
        liability['installments_paid'] =
            transaction[_liabilityInstallmentsBeforeKey];
      }
      if (transaction.containsKey(_liabilityLastPaymentBeforeKey)) {
        liability['last_payment_date'] =
            transaction[_liabilityLastPaymentBeforeKey];
      }
      await _put(
        db,
        'liabilities',
        liability,
        syncStatus: '${liability['sync_status'] ?? _syncSynced}',
      );
      return;
    }
    if ('${liability['status']}' != _activeLiabilityStatus) {
      throw StateError('The selected commitment is no longer active.');
    }
    if (_unsupportedLiabilityTypes.contains('${liability['liability_type']}')) {
      throw StateError('This liability cannot receive payments.');
    }
    final sourceId = int.tryParse('${transaction['source_account_id']}');
    final source = sourceId == null
        ? null
        : await record('accounts', sourceId, db);
    if (source == null ||
        !_liquidLiabilitySources.contains('${source['type']}')) {
      throw StateError('Choose a bank, cash, or wallet account you own.');
    }
    transaction[_liabilityDueBeforeKey] = liability['next_due_date'];
    transaction[_liabilityStatusBeforeKey] = liability['status'];
    transaction[_liabilityInstallmentsBeforeKey] =
        int.tryParse('${liability['installments_paid'] ?? 0}') ?? 0;
    transaction[_liabilityLastPaymentBeforeKey] =
        liability['last_payment_date'];
    if ((transaction['description'] == null ||
            '${transaction['description']}'.trim().isEmpty) &&
        liability['name'] != null) {
      transaction['description'] = 'Payment for ${liability['name']}';
    }
    final nextDueDate = _advanceLiabilityDueDate(
      '${liability['payment_frequency'] ?? _flexiblePaymentFrequency}',
      liability['next_due_date'],
      int.tryParse('${liability['due_day'] ?? ''}'),
    );
    final installmentsPaid =
        (int.tryParse('${liability['installments_paid'] ?? 0}') ?? 0) + 1;
    final tenure = int.tryParse('${liability['tenure_months'] ?? ''}');
    final completedByCount = tenure != null && installmentsPaid >= tenure;
    final expectedEnd = _dateOnlyString(liability['expected_end_date']);
    final completedByDate =
        expectedEnd != null &&
        nextDueDate != null &&
        nextDueDate.compareTo(expectedEnd) > 0;
    liability['next_due_date'] = nextDueDate;
    liability['installments_paid'] = installmentsPaid;
    liability['last_payment_date'] = transaction['date'];
    liability['status'] = completedByCount || completedByDate
        ? _paidOffLiabilityStatus
        : _activeLiabilityStatus;
    await _put(
      db,
      'liabilities',
      liability,
      syncStatus: '${liability['sync_status'] ?? _syncSynced}',
    );
  }

  Future<void> _recomputeGoalProgress(DatabaseExecutor db) async {
    final totals = <int, double>{};
    for (final transaction in await rows('transactions', db)) {
      if (transaction['type'] != 'transfer' ||
          '${transaction['destination_type']}' != goalDestination) {
        continue;
      }
      final goalId = int.tryParse('${transaction['destination_id']}');
      if (goalId == null) continue;
      totals[goalId] = _money(
        (totals[goalId] ?? 0) + _money(transaction['amount']),
      );
    }
    for (final goal in await rows('goals', db)) {
      final id = int.tryParse('${goal['id']}');
      if (id == null) continue;
      final contributed = totals[id] ?? 0;
      final target = _money(goal['target_amount']);
      final progress = target > 0
          ? ((contributed / target) * 10000).round() / 100
          : 0;
      if (_money(goal['contributed_amount']) == contributed &&
          _money(goal['achieved_contribution']) == progress) {
        continue;
      }
      goal['contributed_amount'] = contributed;
      goal['achieved_contribution'] = progress;
      await _put(
        db,
        'goals',
        goal,
        syncStatus: '${goal['sync_status'] ?? _syncSynced}',
      );
    }
  }

  Future<void> _reapplyPendingLiabilityPayments(DatabaseExecutor db) async {
    final pending =
        (await rows('transactions', db))
            .where(
              (row) =>
                  isLiabilityPayment(row) && row['sync_status'] == _syncPending,
            )
            .toList()
          ..sort((a, b) {
            final dateA = int.tryParse('${a['date']}') ?? 0;
            final dateB = int.tryParse('${b['date']}') ?? 0;
            return dateA != dateB
                ? dateA.compareTo(dateB)
                : '${a['id']}'.compareTo('${b['id']}');
          });
    if (pending.isEmpty) return;
    final touched = {
      for (final row in pending) int.tryParse('${row['destination_id']}'),
    }..remove(null);
    for (final liability in await rows('liabilities', db)) {
      final id = int.tryParse('${liability['id']}');
      if (id == null || !touched.contains(id)) continue;
      if (liability['sync_status'] == _syncPending) continue;
      for (final payment in pending) {
        if ('${payment['destination_id']}' != '$id') continue;
        await _applyLiabilityPayment(db, payment, reverse: false);
        await _put(db, 'transactions', payment, syncStatus: _syncPending);
      }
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
          for (final item in all) {
            final data = jsonDecode(item['data'] as String) as Json;
            if (_remapRecordReferences(entity, data, oldId, newId)) {
              await _put(db, item['entity'] as String, data);
            }
          }
          final queue = await db.query('outbox');
          for (final item in queue) {
            final data = jsonDecode(item['payload'] as String) as Json;
            if (_remapRecordReferences(entity, data, oldId, newId)) {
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

  /// Replaces synced planning rows with the latest server copy and keeps
  /// unsynced local edits.
  Future<void> mergePlanningRecords(
    String entity,
    List<Json> serverRows,
  ) => exclusive(() async {
    if (!ready || !planningEntities.contains(entity)) return;
    await _db!.transaction((db) async {
      final queued = await db.query(
        'outbox',
        where: 'entity = ?',
        whereArgs: [entity],
      );
      final pendingIds = {for (final row in queued) row['record_id'] as int};
      final deletedIds = {
        for (final row in queued)
          if (row['action'] == 'delete') row['record_id'] as int,
      };
      final serverIds = <int>{};
      for (final row in serverRows) {
        final id = int.tryParse('${row['id']}');
        if (id == null || id <= 0 || deletedIds.contains(id)) continue;
        serverIds.add(id);
        if (pendingIds.contains(id)) continue;
        await _put(db, entity, {
          ...row,
          'id': id,
          'user_id': row['user_id'] ?? _owner,
        });
      }
      for (final local in await rows(entity, db)) {
        final id = int.tryParse('${local['id']}');
        if (id == null) continue;
        if (local['sync_status'] == _syncPending || pendingIds.contains(id)) {
          continue;
        }
        if (!serverIds.contains(id)) {
          await db.delete(
            'records',
            where: 'entity = ? AND id = ?',
            whereArgs: [entity, id],
          );
        }
      }
      if (entity == 'goals') await _recomputeGoalProgress(db);
      if (entity == 'liabilities') {
        await _reapplyPendingLiabilityPayments(db);
      }
    });
    revision.value++;
  });

  Future<void> removeLocalRecord(String entity, int id) => exclusive(() async {
    if (!ready) return;
    await _db!.delete(
      'records',
      where: 'entity = ? AND id = ?',
      whereArgs: [entity, id],
    );
    revision.value++;
  });

  Future<void> dropOutbox(int sequence) => exclusive(() async {
    if (!ready) return;
    await _db!.delete('outbox', where: 'sequence = ?', whereArgs: [sequence]);
    revision.value++;
  });

  /// Debug-only snapshot of every vault table. The database key is omitted.
  Future<Json> debugDump() => exclusive(() async {
    final owner = _owner;
    if (!ready || _db == null) {
      return {'ready': false, 'owner': owner};
    }
    final directory = await getApplicationSupportDirectory();
    return {
      'ready': true,
      'owner': owner,
      'initialized': await initialized,
      'database_file': '$_vaultFilePrefix$owner.db',
      'database_directory': directory.path,
      'records': [
        for (final row in await _db!.query('records', orderBy: 'entity, id'))
          {
            'entity': row['entity'],
            'id': row['id'],
            'user_id': row['user_id'],
            'sync_status': row['sync_status'],
            'updated_at': row['updated_at'],
            'data': jsonDecode(row['data'] as String),
          },
      ],
      'outbox': await pending(),
      'id_aliases': await _db!.query('id_aliases', orderBy: 'entity, local_id'),
      'undo_deletions': [
        for (final row in await _db!.query('undo_deletions', orderBy: 'id'))
          {
            'id': row['id'],
            'data': jsonDecode(row['data'] as String),
            'prior_outbox': row['prior_outbox'] == null
                ? null
                : jsonDecode(row['prior_outbox'] as String),
          },
      ],
      _heldTable: await heldTransactions(),
      'metadata': [
        for (final row in await _db!.query('metadata', orderBy: 'key'))
          {'key': row['key'], 'value': _decodeMetadata(row['value'])},
      ],
    };
  });

  dynamic _decodeMetadata(dynamic value) {
    if (value is! String) return value;
    try {
      return jsonDecode(value);
    } catch (_) {
      return value;
    }
  }

  bool _remapRecordReferences(String entity, Json data, int oldId, int newId) {
    var changed = false;
    void replace(String key) {
      if ('${data[key]}' == '$oldId') {
        data[key] = newId;
        changed = true;
      }
    }

    if (entity == 'accounts') {
      for (final key in const [
        'source_account_id',
        'sourceAccountId',
        'linked_bank_account_id',
        'linked_account_id',
      ]) {
        replace(key);
      }
      final destinationType =
          '${data['destination_type'] ?? accountDestination}';
      if (destinationType == accountDestination || destinationType.isEmpty) {
        replace('destination_id');
        replace('destinationId');
      }
    } else if (entity == 'categories') {
      for (final key in const [
        'category_id',
        'categoryId',
        'parent_category_id',
      ]) {
        replace(key);
      }
    } else if (entity == 'goals') {
      if ('${data['destination_type']}' == goalDestination) {
        replace('destination_id');
        replace('destinationId');
      }
    } else if (entity == 'liabilities') {
      if ('${data['destination_type']}' == liabilityDestination) {
        replace('destination_id');
        replace('destinationId');
      }
    }
    return changed;
  }
}

int _daysInMonth(int year, int month) => DateTime.utc(year, month + 1, 0).day;

String _formatDateOnly(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

DateTime? _parseDateOnly(dynamic value) {
  if (value == null) return null;
  if (value is DateTime) {
    return DateTime.utc(value.year, value.month, value.day);
  }
  final numeric = value is num ? value.toInt() : int.tryParse('${value ?? ''}');
  if (numeric != null && numeric > 0 && '$value'.length >= 11) {
    final timestamp = DateTime.fromMillisecondsSinceEpoch(numeric, isUtc: true);
    return DateTime.utc(timestamp.year, timestamp.month, timestamp.day);
  }
  final text = '$value'.trim();
  if (text.isEmpty) return null;
  final dayFirst = RegExp(r'^(\d{2})-(\d{2})-(\d{4})$').firstMatch(text);
  final iso = dayFirst == null
      ? text.substring(0, text.length < 10 ? text.length : 10)
      : '${dayFirst[3]}-${dayFirst[2]}-${dayFirst[1]}';
  return DateTime.tryParse('${iso}T00:00:00Z');
}

String? _dateOnlyString(dynamic value) {
  final parsed = _parseDateOnly(value);
  return parsed == null ? null : _formatDateOnly(parsed);
}

String _nextMonthlyDueDate(int dueDay, [DateTime? now]) {
  final current = now ?? DateTime.now().toUtc();
  var year = current.year;
  var month = current.month;
  var candidate = DateTime.utc(
    year,
    month,
    dueDay.clamp(1, _daysInMonth(year, month)),
  );
  final today = DateTime.utc(current.year, current.month, current.day);
  if (candidate.isBefore(today)) {
    month += 1;
    year += (month - 1) ~/ 12;
    month = ((month - 1) % 12) + 1;
    candidate = DateTime.utc(
      year,
      month,
      dueDay.clamp(1, _daysInMonth(year, month)),
    );
  }
  return _formatDateOnly(candidate);
}

String? _advanceLiabilityDueDate(
  String frequency,
  dynamic currentDueDate,
  int? dueDay,
) {
  final current = _parseDateOnly(currentDueDate);
  if (frequency == _flexiblePaymentFrequency) {
    return current == null ? null : _formatDateOnly(current);
  }
  if (current == null) {
    return frequency == _monthlyPaymentFrequency && dueDay != null
        ? _nextMonthlyDueDate(dueDay)
        : null;
  }
  if (frequency == _monthlyPaymentFrequency && dueDay != null) {
    var month = current.month + 1;
    var year = current.year;
    if (month > 12) {
      month = 1;
      year += 1;
    }
    return _formatDateOnly(
      DateTime.utc(year, month, dueDay.clamp(1, _daysInMonth(year, month))),
    );
  }
  final year = current.year + 1;
  return _formatDateOnly(
    DateTime.utc(
      year,
      current.month,
      current.day.clamp(1, _daysInMonth(year, current.month)),
    ),
  );
}

final offlineStore = OfflineStore();

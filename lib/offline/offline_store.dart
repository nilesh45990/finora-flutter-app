import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';

import '../utils/unique_id.dart';

typedef Json = Map<String, dynamic>;

const _entities = ['accounts', 'categories', 'transactions'];
const _localIdStart = 4000000000000000;
const _keyPrefix = 'finora.vault.key.';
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

  bool get ready => _db != null;
  String? get owner => _owner;

  Future<T> exclusive<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> open(String owner, {bool provision = false}) async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS) ||
        !RegExp(r'^\d+$').hasMatch(owner)) {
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
      version: 1,
      onCreate: (db, _) async {
        await db.execute(
          'CREATE TABLE records (entity TEXT NOT NULL, id INTEGER NOT NULL, data TEXT NOT NULL, PRIMARY KEY(entity, id))',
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

  Future<void> _put(DatabaseExecutor db, String entity, Json row) async {
    await db.insert('records', {
      'entity': entity,
      'id': int.parse('${row['id']}'),
      'data': jsonEncode(row),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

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
    if (!_entities.contains(entity)) throw ArgumentError.value(entity);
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
        'updated_at': DateTime.now().millisecondsSinceEpoch,
        if (entity == 'transactions') '_offline_editable': true,
        if (entity == 'categories' && action == 'create') ...{
          'user_id': int.parse(_owner!),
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
        await _put(db, entity, next);
      }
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
        await _put(db, entity, response);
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

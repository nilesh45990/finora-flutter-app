import 'dart:async';
import 'dart:convert';

import '../constants/api.dart';
import '../services/auth_api.dart';
import '../services/session_store.dart';
import '../utils/coercion.dart';
import 'offline_store.dart';

const _planningPageSize = 100;
const _clientErrorStatus = 400;
const _serverErrorStatus = 500;

/// Client errors that can succeed later without changing the record.
const _retryableClientStatuses = {401, 408, 429};
Future<void>? _planningSyncing;

/// Operations the server refused. They stay queued, but the retry timer does
/// not resend them every minute.
final _rejectedOperations = <String>{};

/// Editing a change clears its error, which makes it eligible for retry again.
bool isRejectedPlanning(Json item) =>
    item['error'] != null && _rejectedOperations.contains(item['operation_id']);

bool _isRejection(Object error) =>
    error is ApiException &&
    error.status >= _clientErrorStatus &&
    error.status < _serverErrorStatus &&
    !_retryableClientStatuses.contains(error.status);

const _localOnlyKeys = {
  'sync_status',
  'user_id',
  '_offline_editable',
  '_upload_transaction',
  '_schedule_action',
  '_action',
  '_sync_version',
};
const _linkedTransactionKeys = {
  'client_request_id',
  'amount',
  'type',
  'note',
  'date',
  'local_transaction_date',
  'category_id',
  'source_account_id',
  'destination_id',
  'destination_type',
  'description',
  'payment_method_id',
  'split_source',
  'recurring_template_id',
  'recurring_due_date',
  'exclude_from_budget',
};

Future<bool> vaultReady() => offlineStore.initialized;

/// Signed-in screens download planning records before reading the vault.
Future<bool> useLocalPlanning() async {
  if (!await vaultReady()) return false;
  if (!await isGuestSession() && signedIn.value) {
    try {
      await hydratePlanningVault();
    } catch (_) {
      // Keep the last vault copy when the server cannot be reached.
    }
  }
  return true;
}

Future<List<Json>> localPlanningRows(String entity) =>
    offlineStore.rows(entity);

Future<Json?> localPlanningRecord(String entity, int id) =>
    offlineStore.record(entity, id);

Future<Json> writePlanning(
  String entity,
  String action,
  Json payload, {
  int? id,
}) async {
  final row = await offlineStore.mutate(entity, action, payload, id: id);
  await offlineStore.markReadsStale();
  if (!await isGuestSession() && signedIn.value) {
    unawaited(syncPlanningData().catchError((Object _) {}));
  }
  return row;
}

/// Uploads local planning changes, then refreshes the vault from the server.
Future<void> syncPlanningData() {
  final current = _planningSyncing;
  if (current != null) return current;
  late final Future<void> task;
  task =
      () async {
        await uploadPlanningChanges();
        await hydratePlanningVault();
      }().whenComplete(() {
        if (identical(_planningSyncing, task)) _planningSyncing = null;
      });
  _planningSyncing = task;
  return task;
}

/// Uploads planning records and linked money movements without hydrating.
Future<void> uploadPlanningChanges() async {
  final owner = offlineStore.owner;
  if (owner == null ||
      !offlineStore.ready ||
      isGuestOwner(owner) ||
      !signedIn.value) {
    return;
  }
  await _uploadPlanning(owner);
  if (offlineStore.owner != owner) return;
  await uploadLinkedTransactions();
}

Future<void> hydratePlanningVault() async {
  final owner = offlineStore.owner;
  if (owner == null ||
      !offlineStore.ready ||
      isGuestOwner(owner) ||
      !await offlineStore.initialized) {
    return;
  }
  final downloads = <String, List<Json>?>{
    'goals': await _fetchList('${ApiConfig.apiBase}/api/v1/goals'),
    'liabilities': await _fetchList('${ApiConfig.apiBase}/api/v1/liabilities'),
    'budgets': await _fetchPaged('${ApiConfig.apiBase}/api/v1/budgets'),
    'recurring': await _fetchPaged(
      '${ApiConfig.apiBase}/api/v1/recurring-schedules',
    ),
  };
  if (offlineStore.owner != owner) return;
  for (final entry in downloads.entries) {
    final rows = entry.value;
    if (rows == null) continue;
    await offlineStore.mergePlanningRecords(entry.key, rows);
  }
}

/// Uploads goal contributions and liability payments through the transaction API.
Future<void> uploadLinkedTransactions() async {
  final owner = offlineStore.owner;
  if (owner == null ||
      !offlineStore.ready ||
      isGuestOwner(owner) ||
      !signedIn.value) {
    return;
  }
  while (offlineStore.owner == owner) {
    final item = await offlineStore.exclusive<Json?>(() async {
      if (offlineStore.owner != owner) return null;
      final ledger = await offlineStore.pending(
        entities: const ['accounts', 'categories', 'transactions'],
      );
      if (ledger.any((row) => !isLinkedLedgerOperation(row))) return null;
      final linked = ledger.where(isLinkedLedgerOperation).toList();
      if (linked.isEmpty) return null;
      await offlineStore.markAttempted(linked.first['sequence'] as int);
      return linked.first;
    });
    if (item == null) return;
    final response = await _uploadLinkedTransaction(item);
    await offlineStore.exclusive(() async {
      if (offlineStore.owner != owner) return;
      await offlineStore.acknowledge(item, response);
    });
  }
}

Future<Json> _uploadLinkedTransaction(Json item) async {
  final action = item['action'] as String;
  final recordId = item['record_id'] as int;
  final payload = Map<String, dynamic>.from(
    jsonDecode(item['payload'] as String) as Map,
  );
  if (action == 'delete') {
    await apiDelete('${ApiConfig.apiBase}/api/v1/transactions/$recordId');
    return {'id': recordId};
  }
  final body = {
    for (final entry in payload.entries)
      if (_linkedTransactionKeys.contains(entry.key) && entry.value != null)
        entry.key: entry.value,
  };
  if (action == 'create') {
    final data = unwrapApiData(
      await apiPost('${ApiConfig.apiBase}/api/v1/transactions', body),
    );
    return _asRecord(data, recordId);
  }
  final data = unwrapApiData(
    await apiPatch('${ApiConfig.apiBase}/api/v1/transactions/$recordId', body),
  );
  return _asRecord(data, recordId);
}

Future<void> _uploadPlanning(String owner) async {
  // Each refused change is tried once per pass, so it cannot block the rest.
  final refused = <int>{};
  while (offlineStore.owner == owner) {
    final item = await offlineStore.exclusive<Json?>(() async {
      if (offlineStore.owner != owner) return null;
      final queue = (await offlineStore.pending(entities: planningEntities))
          .where((row) => !refused.contains(row['sequence']))
          .toList();
      if (queue.isEmpty) return null;
      await offlineStore.markAttempted(queue.first['sequence'] as int);
      return queue.first;
    });
    if (item == null) return;
    final sequence = item['sequence'] as int;
    final operationId = item['operation_id'] as String;
    _rejectedOperations.remove(operationId);
    try {
      final response = await _uploadPlanningOperation(item);
      if (response == null) {
        await offlineStore.dropOutbox(sequence);
        continue;
      }
      await offlineStore.exclusive(() async {
        if (offlineStore.owner != owner) return;
        await offlineStore.acknowledge(item, response);
      });
    } catch (error) {
      if (offlineStore.owner != owner) rethrow;
      if (!_isRejection(error)) {
        await offlineStore.markError(sequence, error.toString());
        rethrow;
      }
      refused.add(sequence);
      _rejectedOperations.add(operationId);
      await offlineStore.markRejected(sequence, error.toString());
    }
  }
}

Future<Json?> _uploadPlanningOperation(Json item) async {
  final entity = item['entity'] as String;
  final action = item['action'] as String;
  final recordId = item['record_id'] as int;
  final payload = Map<String, dynamic>.from(
    jsonDecode(item['payload'] as String) as Map,
  );
  if (entity == 'recurring' &&
      action == 'create' &&
      payload['_upload_transaction'] is Map) {
    final body = Map<String, dynamic>.from(
      payload['_upload_transaction'] as Map,
    );
    await apiPost('${ApiConfig.apiBase}/api/v1/transactions', body);
    final localTransactionId = int.tryParse(
      '${payload['_local_transaction_id']}',
    );
    if (localTransactionId != null) {
      await offlineStore.removeLocalRecord('transactions', localTransactionId);
    }
    await offlineStore.removeLocalRecord('recurring', recordId);
    return null;
  }

  if (action == 'delete') {
    await apiDelete(_planningUrl(entity, recordId));
    return {'id': recordId};
  }

  if (entity == 'liabilities' && payload['_action'] == 'close') {
    final data = unwrapApiData(
      await apiPost(
        '${ApiConfig.apiBase}/api/v1/liabilities/$recordId/close',
        null,
      ),
    );
    return _asRecord(data, recordId);
  }

  final scheduleAction = payload['_schedule_action']?.toString();
  if (entity == 'recurring' && scheduleAction != null) {
    final data = unwrapApiData(
      await apiPost(
        '${ApiConfig.apiBase}/api/v1/recurring-schedules/$recordId/$scheduleAction',
        null,
      ),
    );
    return _asRecord(data, recordId);
  }

  final body = _serverPayload(payload);
  if (action == 'create') {
    // The budgets API accepts a missing end date, but not an empty one.
    if (entity == 'budgets' && body['end_date'] == null) {
      body.remove('end_date');
    }
    final data = unwrapApiData(
      await apiPost(_planningCollectionUrl(entity), body),
    );
    return _asRecord(data, recordId);
  }
  final data = unwrapApiData(
    await apiPatch(_planningUrl(entity, recordId), body),
  );
  return _asRecord(data, recordId);
}

String _planningCollectionUrl(String entity) => switch (entity) {
  'budgets' => '${ApiConfig.apiBase}/api/v1/budgets',
  'goals' => '${ApiConfig.apiBase}/api/v1/goals',
  'liabilities' => '${ApiConfig.apiBase}/api/v1/liabilities',
  _ => throw ArgumentError.value(entity),
};

String _planningUrl(String entity, int id) => switch (entity) {
  'recurring' => '${ApiConfig.apiBase}/api/v1/recurring-schedules/$id',
  _ => '${_planningCollectionUrl(entity)}/$id',
};

Map<String, dynamic> _serverPayload(Json payload) {
  return {
    for (final entry in payload.entries)
      if (!_localOnlyKeys.contains(entry.key) &&
          !entry.key.startsWith('_') &&
          entry.key != 'id')
        entry.key: entry.value,
  };
}

Json _asRecord(dynamic data, int fallbackId) {
  if (data is Map<String, dynamic>) {
    return {...data, 'id': data['id'] ?? fallbackId};
  }
  if (data is Map) {
    return {...Map<String, dynamic>.from(data), 'id': data['id'] ?? fallbackId};
  }
  return {'id': fallbackId};
}

Future<List<Json>?> _fetchList(String url) async {
  try {
    return coerceList(await apiGet(url))
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  } catch (_) {
    return null;
  }
}

Future<List<Json>?> _fetchPaged(String url) async {
  final rows = <Json>[];
  var offset = 0;
  try {
    while (true) {
      final payload = await apiGet(
        '$url?limit=$_planningPageSize&offset=$offset',
      );
      final page = coerceList(payload)
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      rows.addAll(page);
      final pagination = payload is Map ? payload['pagination'] : null;
      final total = pagination is Map
          ? int.tryParse('${pagination['total'] ?? ''}') ?? rows.length
          : rows.length;
      offset += page.length;
      if (page.isEmpty || offset >= total) break;
    }
  } catch (_) {
    return rows.isEmpty ? null : rows;
  }
  return rows;
}

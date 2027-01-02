import '../constants/api.dart';
import '../offline/offline_store.dart';
import '../offline/planning_sync.dart';
import '../utils/coercion.dart';
import '../utils/number_parsers.dart';
import 'auth_api.dart';

String? _dateString(dynamic value) {
  if (value == null) return null;
  if (value is num) {
    return DateTime.fromMillisecondsSinceEpoch(value.toInt()).toIso8601String();
  }
  final raw = value.toString().trim();
  if (raw.isEmpty) return null;
  final timestamp = int.tryParse(raw);
  if (timestamp != null) {
    return DateTime.fromMillisecondsSinceEpoch(timestamp).toIso8601String();
  }
  return raw;
}

class Goal {
  final int id;
  final String name;
  final double targetAmount;
  final double contributedAmount;
  final double progress;
  final String? targetDate;
  final String priority;
  final String status;
  final String icon;
  final String color;
  final String? notes;

  const Goal({
    required this.id,
    required this.name,
    required this.targetAmount,
    required this.contributedAmount,
    required this.progress,
    required this.targetDate,
    required this.priority,
    required this.status,
    required this.icon,
    required this.color,
    required this.notes,
  });

  double get remaining =>
      (targetAmount - contributedAmount).clamp(0, double.infinity);

  factory Goal.fromJson(Map<String, dynamic> json) {
    final target = parseDouble(json['target_amount'] ?? json['targetAmount']);
    final contributed = parseDouble(
      json['contributed_amount'] ?? json['contributedAmount'],
    );
    final serverProgress = parseDouble(
      json['achieved_contribution'] ?? json['achievedContribution'],
    );
    return Goal(
      id: parseInt(json['id'] ?? json['goal_id']),
      name: (json['name'] ?? '').toString(),
      targetAmount: target,
      contributedAmount: contributed,
      progress:
          (serverProgress > 0
                  ? serverProgress
                  : target > 0
                  ? contributed / target * 100
                  : 0)
              .clamp(0, 100)
              .toDouble(),
      targetDate: (json['target_date'] ?? json['targetDate'])?.toString(),
      priority: (json['priority'] ?? 'MEDIUM').toString().toUpperCase(),
      status: (json['status'] ?? 'ACTIVE').toString().toUpperCase(),
      icon: (json['icon'] ?? '🎯').toString(),
      color: (json['color'] ?? '#6C5CE7').toString(),
      notes: json['notes']?.toString(),
    );
  }
}

class GoalContribution {
  final int id;
  final double amount;
  final String sourceAccountName;
  final String? note;
  final String? description;
  final String? date;

  const GoalContribution({
    required this.id,
    required this.amount,
    required this.sourceAccountName,
    required this.note,
    required this.description,
    required this.date,
  });

  factory GoalContribution.fromJson(Map<String, dynamic> json) =>
      GoalContribution(
        id: parseInt(json['id']),
        amount: parseDouble(json['amount']),
        sourceAccountName:
            (json['source_account_name'] ??
                    json['sourceAccountName'] ??
                    'Account')
                .toString(),
        note: json['note']?.toString(),
        description: json['description']?.toString(),
        date: _dateString(json['date']),
      );
}

class GoalContributionsResult {
  final List<GoalContribution> items;
  final int total;

  const GoalContributionsResult({required this.items, required this.total});
}

Future<List<Goal>> getGoals() async {
  if (await useLocalPlanning()) {
    return (await localPlanningRows('goals'))
        .map(Goal.fromJson)
        .where((goal) => goal.id > 0)
        .toList();
  }
  final payload = await apiGet('${ApiConfig.apiBase}/api/v1/goals');
  final data = unwrapApiData(payload);
  final rows = data is List
      ? data
      : data is Map<String, dynamic> && data['items'] is List
      ? data['items'] as List
      : const [];
  return rows
      .whereType<Map<String, dynamic>>()
      .map(Goal.fromJson)
      .where((goal) => goal.id > 0)
      .toList();
}

Future<Goal> createGoal(Map<String, dynamic> values) async {
  if (await vaultReady()) {
    return Goal.fromJson(
      await writePlanning('goals', 'create', {
        ...values,
        'contributed_amount': values['contributed_amount'] ?? 0,
        'status': values['status'] ?? 'ACTIVE',
        'priority': values['priority'] ?? 'MEDIUM',
      }),
    );
  }
  final data = unwrapApiData(
    await apiPost('${ApiConfig.apiBase}/api/v1/goals', values),
  );
  if (data is! Map<String, dynamic>) {
    throw const ApiException('Goal creation failed', 500);
  }
  return Goal.fromJson(data);
}

Future<Goal> updateGoal(int id, Map<String, dynamic> values) async {
  if (await vaultReady()) {
    return Goal.fromJson(
      await writePlanning('goals', 'update', values, id: id),
    );
  }
  final data = unwrapApiData(
    await apiPatch('${ApiConfig.apiBase}/api/v1/goals/$id', values),
  );
  if (data is! Map<String, dynamic>) {
    throw const ApiException('Goal update failed', 500);
  }
  return Goal.fromJson(data);
}

Future<void> deleteGoal(int id) async {
  if (await vaultReady()) {
    await writePlanning('goals', 'delete', const {}, id: id);
    return;
  }
  await apiDelete('${ApiConfig.apiBase}/api/v1/goals/$id');
}

Future<GoalContributionsResult> getGoalContributions(
  int id, {
  int limit = 20,
  int offset = 0,
}) async {
  if (await vaultReady()) {
    final rows =
        (await offlineStore.rows('transactions'))
            .where(
              (row) =>
                  row['type'] == 'transfer' &&
                  '${row['destination_type']}' == goalDestination &&
                  '${row['destination_id']}' == '$id',
            )
            .toList()
          ..sort((a, b) {
            final dateA = int.tryParse('${a['date']}') ?? 0;
            final dateB = int.tryParse('${b['date']}') ?? 0;
            return dateB != dateA
                ? dateB.compareTo(dateA)
                : '${b['id']}'.compareTo('${a['id']}');
          });
    return GoalContributionsResult(
      items: rows
          .skip(offset)
          .take(limit)
          .map(GoalContribution.fromJson)
          .toList(),
      total: rows.length,
    );
  }
  final query = Uri(queryParameters: {'limit': '$limit', 'offset': '$offset'})
      .query;
  final payload = await apiGet(
    '${ApiConfig.apiBase}/api/v1/goals/$id/transactions?$query',
  );
  final data = unwrapApiData(payload);
  final rows = data is List
      ? data
      : payload is Map<String, dynamic> && payload['items'] is List
      ? payload['items'] as List
      : const [];
  var total = rows.length;
  if (payload is Map<String, dynamic> && payload['pagination'] is Map) {
    total = parseInt((payload['pagination'] as Map)['total']);
  }
  return GoalContributionsResult(
    items: rows
        .whereType<Map<String, dynamic>>()
        .map(GoalContribution.fromJson)
        .toList(),
    total: total,
  );
}

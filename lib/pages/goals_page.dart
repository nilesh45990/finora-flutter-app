import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../utils/haptics.dart';
import '../constants/goals.dart';
import '../services/dashboard_api.dart' show formatCurrency;
import '../services/goals_api.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/goal_editor.dart' show goalColor;

enum _GoalsStatus { loading, ready, error }

const _presetCardHeight = 66.0;

class GoalsPage extends StatefulWidget {
  final int? initialGoalId;

  const GoalsPage({super.key, this.initialGoalId});

  @override
  State<GoalsPage> createState() => _GoalsPageState();
}

class _GoalsPageState extends State<GoalsPage> {
  _GoalsStatus _status = _GoalsStatus.loading;
  List<Goal> _goals = const [];
  String? _error;
  int _generation = 0;
  bool _initialGoalHandled = false;
  final _presetController = PageController();
  int _presetIndex = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _presetController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _status = _GoalsStatus.loading;
      _error = null;
    });
    try {
      final goals = await getGoals();
      if (!mounted || generation != _generation) return;
      setState(() {
        _goals = goals;
        _status = _GoalsStatus.ready;
      });
      _openInitialGoal(goals);
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = '$error';
        _status = _GoalsStatus.error;
      });
    }
  }

  void _openInitialGoal(List<Goal> goals) {
    final goalId = widget.initialGoalId;
    if (_initialGoalHandled || goalId == null) return;
    _initialGoalHandled = true;

    final matchingGoals = goals.where((goal) => goal.id == goalId);
    if (matchingGoals.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showGoal(matchingGoals.first);
    });
  }

  Future<void> _openAdd({String? presetId}) async {
    final changed = await Navigator.of(context).pushNamed(
      '/goal-add',
      arguments: presetId == null ? null : {'presetId': presetId},
    );
    if (changed == true && mounted) _load();
  }

  Future<void> _openEdit(Goal goal) async {
    final changed = await Navigator.of(context)
        .pushNamed('/goal-edit', arguments: goal);
    if (changed == true && mounted) _load();
  }

  Future<void> _confirmDelete(Goal goal) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete goal?'),
        content: Text(
          'Delete “${goal.name}”? This cannot be undone.',
          style: ink(AppTextSizes.label, color: AppColors.bodyText),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await deleteGoal(goal.id);
      if (!mounted) return;
      setState(
        () => _goals = _goals.where((item) => item.id != goal.id).toList(),
      );
      AppHaptics.destructive();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('${goal.name} deleted.')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error'), backgroundColor: AppColors.danger),
      );
    }
  }

  List<GoalPreset> get _availablePresets => goalPresets.where((preset) {
    final words = preset.name.toLowerCase().split(' ');
    return !_goals.any((goal) {
      final name = goal.name.toLowerCase();
      return words.any((word) => word.length > 3 && name.contains(word));
    });
  }).toList();

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: 'Goals',
      sub: 'Build savings with clear targets',
      selectedId: 'goals',
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: _load,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 0, 12),
                  sliver: SliverToBoxAdapter(child: _summary()),
                ),
                if (_status == _GoalsStatus.ready &&
                    _availablePresets.isNotEmpty)
                  SliverToBoxAdapter(child: _presets()),
                ..._content(),
                const SliverToBoxAdapter(child: SizedBox(height: 104)),
              ],
            ),
          ),
          Positioned(
            right: 20,
            bottom: 20,
            child: FloatingActionButton(
              onPressed: _openAdd,
              backgroundColor: AppColors.primary,
              tooltip: 'Create goal',
              child: const Icon(Icons.add_rounded, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  Widget _summary() {
    // Completed, paused and cancelled goals are no longer being funded.
    final activeGoals = _goals.where((goal) => goal.status == 'ACTIVE');
    final target = activeGoals.fold<double>(
      0,
      (sum, goal) => sum + goal.targetAmount,
    );
    final contributed = activeGoals.fold<double>(
      0,
      (sum, goal) => sum + goal.contributedAmount,
    );
    final remaining = activeGoals.fold<double>(
      0,
      (sum, goal) => sum + goal.remaining,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 19),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadowSubtle,
            blurRadius: 20,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: Row(
        children: [
          _total('Active target', target),
          const _Divider(),
          _total('Saved', contributed, color: AppColors.successInk),
          const _Divider(),
          _total('Remaining', remaining),
        ],
      ),
    );
  }

  Widget _total(String label, double value, {Color? color}) => Expanded(
    child: Column(
      children: [
        Text(
          label,
          style: ink(
            AppTextSizes.small,
            weight: FontWeight.w600,
            color: AppColors.muted,
          ),
        ),
        const SizedBox(height: 5),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _status == _GoalsStatus.loading ? '—' : formatCurrency(value),
            style: ink(
              AppTextSizes.label,
              weight: FontWeight.w700,
              color: color ?? AppColors.ink,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _presets() {
    final presets = _availablePresets;
    final index = _presetIndex.clamp(0, presets.length - 1);
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
        decoration: BoxDecoration(
          color: AppColors.upgradeCardBackground,
          borderRadius: AppRadii.card,
          border: Border.all(color: AppColors.upgradeCardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('QUICK START', style: _eyebrow()),
                      const SizedBox(height: 3),
                      Text(
                        'Choose your next goal',
                        style: ink(
                          AppTextSizes.bodyLarge,
                          weight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                if (presets.length > 1) _presetDots(presets, index),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: _presetCardHeight,
              child: PageView.builder(
                controller: _presetController,
                clipBehavior: Clip.none,
                itemCount: presets.length,
                onPageChanged: (page) => setState(() => _presetIndex = page),
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: _presetCard(presets[i]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _presetDots(List<GoalPreset> presets, int index) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < presets.length; i++)
        GestureDetector(
          onTap: () => _presetController.animateToPage(
            i,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          ),
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2.5, vertical: 6),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: i == index ? 16 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: i == index
                    ? goalColor(presets[i].color)
                    : AppColors.upgradeCardBorder,
                borderRadius: AppRadii.pill,
              ),
            ),
          ),
        ),
    ],
  );

  Widget _presetCard(GoalPreset preset) {
    final color = goalColor(preset.color);
    return Semantics(
      button: true,
      label: 'Use ${preset.name} preset',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _openAdd(presetId: preset.id),
          borderRadius: AppRadii.card,
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [color.withValues(alpha: .1), AppColors.card],
                stops: const [0, .7],
              ),
              borderRadius: AppRadii.card,
              border: Border.all(color: color.withValues(alpha: .18)),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.card.withValues(alpha: .9),
                    borderRadius: AppRadii.card,
                    border: Border.all(color: color.withValues(alpha: .14)),
                  ),
                  child: Text(
                    preset.icon,
                    style: const TextStyle(fontSize: AppTextSizes.titleLarge),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        preset.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ink(AppTextSizes.body, weight: FontWeight.w700),
                      ),
                      const SizedBox(height: 3),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: formatCurrency(preset.targetAmount),
                              style: ink(
                                AppTextSizes.small,
                                weight: FontWeight.w700,
                                color: color,
                              ),
                            ),
                            TextSpan(
                              text:
                                  ' · ${formatCurrency(preset.targetAmount / preset.months)}/mo · ${preset.months} mo',
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ink(
                          AppTextSizes.caption,
                          weight: FontWeight.w600,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.arrow_forward_rounded,
                    size: 17,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _content() {
    if (_status == _GoalsStatus.loading) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: CircularProgressIndicator(color: AppColors.primary),
          ),
        ),
      ];
    }
    if (_status == _GoalsStatus.error) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _Message(
            icon: Icons.cloud_off_rounded,
            title: 'Could not load goals',
            message: _error ?? 'Please try again.',
            action: 'Try again',
            onAction: _load,
          ),
        ),
      ];
    }
    if (_goals.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _Message(
            icon: Icons.flag_outlined,
            title: 'No savings goals yet',
            message: 'Choose a preset above or create a custom savings target.',
            action: 'Create custom goal',
            onAction: _openAdd,
          ),
        ),
      ];
    }
    return [
      SliverToBoxAdapter(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Savings targets',
              style: ink(AppTextSizes.title, weight: FontWeight.w700),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: AppRadii.pill,
              ),
              child: Text(
                '${_goals.length} goal${_goals.length == 1 ? '' : 's'}',
                style: ink(
                  AppTextSizes.caption,
                  weight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
            ),
          ],
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.only(top: 10),
        sliver: SliverList.separated(
          itemCount: _goals.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) => _goalCard(_goals[index]),
        ),
      ),
    ];
  }

  Widget _goalCard(Goal goal) {
    final color = goalColor(goal.color);
    return Material(
      color: AppColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadii.card,
        side: const BorderSide(color: AppColors.cardBorder),
      ),
      child: InkWell(
        onTap: () => _showGoal(goal),
        borderRadius: AppRadii.card,
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 47,
                    height: 47,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .1),
                      borderRadius: AppRadii.card,
                    ),
                    child: Text(
                      goal.icon,
                      style: const TextStyle(fontSize: AppTextSizes.headline),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          goal.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ink(
                            AppTextSizes.body,
                            weight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _targetDate(goal.targetDate),
                          style: ink(
                            AppTextSizes.small,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _statusPill(goal.status),
                  PopupMenuButton<String>(
                    padding: EdgeInsets.zero,
                    tooltip: 'Goal actions',
                    onSelected: (value) => value == 'edit'
                        ? _openEdit(goal)
                        : _confirmDelete(goal),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${formatCurrency(goal.contributedAmount)} saved',
                    style: ink(AppTextSizes.small, weight: FontWeight.w600),
                  ),
                  Text(
                    '${goal.progress.toStringAsFixed(0)}%',
                    style: ink(
                      AppTextSizes.small,
                      weight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: AppRadii.pill,
                child: LinearProgressIndicator(
                  value: goal.progress / 100,
                  minHeight: 8,
                  backgroundColor: AppColors.trackBackground,
                  valueColor: AlwaysStoppedAnimation(color),
                ),
              ),
              const SizedBox(height: 9),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Target ${formatCurrency(goal.targetAmount)}',
                    style: ink(AppTextSizes.small, color: AppColors.muted),
                  ),
                  Text(
                    '${formatCurrency(goal.remaining)} left',
                    style: ink(AppTextSizes.small, color: AppColors.muted),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showGoal(Goal goal) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.pageBackground,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppRadii.sheetRadius),
      ),
      builder: (context) => _GoalDetailsSheet(
        goal: goal,
        onEdit: () async {
          Navigator.pop(context);
          await _openEdit(goal);
        },
        onDelete: () {
          Navigator.pop(context);
          _confirmDelete(goal);
        },
      ),
    );
    if (changed == true && mounted) _load();
  }

  Widget _statusPill(String status) {
    final normalized = status.toUpperCase();
    final (color, background) = switch (normalized) {
      'COMPLETED' => (AppColors.successInk, AppColors.successSoft),
      'PAUSED' => (AppColors.warningInk, AppColors.warningSoft),
      'CANCELLED' => (AppColors.muted, AppColors.statBackground),
      _ => (AppColors.primary, AppColors.primarySoft),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(color: background, borderRadius: AppRadii.pill),
      child: Text(
        normalized[0] + normalized.substring(1).toLowerCase(),
        style: ink(AppTextSizes.small, weight: FontWeight.w700, color: color),
      ),
    );
  }

  String _targetDate(String? value) {
    final date = value == null ? null : DateTime.tryParse(value);
    return date == null
        ? 'No target date'
        : 'Target ${DateFormat('d MMM yyyy').format(date)}';
  }

  TextStyle _eyebrow() => ink(
    AppTextSizes.caption,
    weight: FontWeight.w700,
    color: AppColors.primary,
  ).copyWith(letterSpacing: 1.15);
}

class _GoalDetailsSheet extends StatefulWidget {
  final Goal goal;
  final Future<void> Function() onEdit;
  final VoidCallback onDelete;

  const _GoalDetailsSheet({
    required this.goal,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  State<_GoalDetailsSheet> createState() => _GoalDetailsSheetState();
}

class _GoalDetailsSheetState extends State<_GoalDetailsSheet> {
  late Future<GoalContributionsResult> _contributions;

  @override
  void initState() {
    super.initState();
    _contributions = getGoalContributions(widget.goal.id);
  }

  @override
  Widget build(BuildContext context) {
    final goal = widget.goal;
    final color = goalColor(goal.color);
    return FractionallySizedBox(
      heightFactor: .9,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 2, 18, 36),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .1),
                  borderRadius: AppRadii.card,
                ),
                child: Text(
                  goal.icon,
                  style: const TextStyle(fontSize: AppTextSizes.headlineLarge),
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      goal.name,
                      style: ink(
                        AppTextSizes.titleLarge,
                        weight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      goal.targetDate == null
                          ? 'No target date'
                          : 'Target ${DateFormat('d MMM yyyy').format(DateTime.tryParse(goal.targetDate!) ?? DateTime.now())}',
                      style: ink(AppTextSizes.small, color: AppColors.muted),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _detailBadge(goal.status),
                        _detailBadge('${goal.priority} PRIORITY'),
                      ],
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Goal actions',
                icon: const Icon(Icons.more_horiz_rounded),
                onSelected: (value) {
                  if (value == 'edit') {
                    widget.onEdit();
                  } else {
                    widget.onDelete();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'edit',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.edit_outlined),
                      title: Text('Edit goal'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.delete_outline_rounded,
                        color: AppColors.danger,
                      ),
                      title: Text(
                        'Delete goal',
                        style: TextStyle(color: AppColors.dangerInk),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: AppRadii.card,
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Goal progress',
                      style: ink(AppTextSizes.small, weight: FontWeight.w600),
                    ),
                    Text(
                      '${goal.progress.toStringAsFixed(0)}%',
                      style: ink(
                        AppTextSizes.bodyLarge,
                        weight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: AppRadii.pill,
                  child: LinearProgressIndicator(
                    value: goal.progress / 100,
                    minHeight: 9,
                    backgroundColor: AppColors.trackBackground,
                    valueColor: AlwaysStoppedAnimation(color),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    _metric('Target', goal.targetAmount),
                    const _MetricDivider(),
                    _metric('Saved', goal.contributedAmount),
                    const _MetricDivider(),
                    _metric('Remaining', goal.remaining),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () async {
              final changed = await Navigator.of(context).pushNamed(
                '/transaction-add',
                arguments: {
                  'type': 'transfer',
                  'destinationType': 'GOAL',
                  'destinationId': goal.id,
                },
              );
              if (changed == true && context.mounted) {
                Navigator.pop(context, true);
              }
            },
            icon: const Icon(Icons.add_rounded),
            label: const Text('Update goal progress'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
            ),
          ),
          if (goal.notes?.trim().isNotEmpty == true) ...[
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: AppRadii.card,
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: AppRadii.control,
                    ),
                    child: const Icon(
                      Icons.notes_rounded,
                      size: 18,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Notes',
                          style: ink(
                            AppTextSizes.small,
                            weight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          goal.notes!,
                          style: ink(
                            AppTextSizes.small,
                            color: AppColors.bodyText,
                          ).copyWith(height: 1.45),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 26),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'CONTRIBUTIONS',
                    style: ink(
                      AppTextSizes.caption,
                      weight: FontWeight.w700,
                      color: AppColors.primary,
                    ).copyWith(letterSpacing: 1.1),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Goal activity',
                    style: ink(AppTextSizes.title, weight: FontWeight.w700),
                  ),
                ],
              ),
              FutureBuilder<GoalContributionsResult>(
                future: _contributions,
                builder: (context, snapshot) => snapshot.hasData
                    ? Text(
                        '${snapshot.data!.total} transaction${snapshot.data!.total == 1 ? '' : 's'}',
                        style: ink(AppTextSizes.small, color: AppColors.muted),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FutureBuilder<GoalContributionsResult>(
            future: _contributions,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: CircularProgressIndicator(color: AppColors.primary),
                  ),
                );
              }
              if (snapshot.hasError) {
                return _activityMessage(
                  '${snapshot.error}',
                  action: 'Retry',
                  onTap: () => setState(() {
                    _contributions = getGoalContributions(goal.id);
                  }),
                );
              }
              final items = snapshot.data?.items ?? const [];
              if (items.isEmpty) {
                return _activityMessage(
                  'No contributions found for this goal.',
                );
              }
              return Column(
                children: [
                  for (final item in items) _contribution(item, color),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _metric(String label, double value) => Expanded(
    child: Column(
      children: [
        Text(
          label.toUpperCase(),
          style: ink(
            AppTextSizes.caption,
            weight: FontWeight.w600,
            color: AppColors.muted,
          ).copyWith(letterSpacing: .45),
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            formatCurrency(value),
            style: ink(AppTextSizes.small, weight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );

  Widget _detailBadge(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: AppColors.statBackground,
      borderRadius: AppRadii.pill,
      border: Border.all(color: AppColors.line),
    ),
    child: Text(
      text.replaceAll('_', ' '),
      style: ink(
        AppTextSizes.small,
        weight: FontWeight.w700,
        color: AppColors.bodyText,
      ),
    ),
  );

  Widget _contribution(GoalContribution item, Color color) {
    final date = item.date == null ? null : DateTime.tryParse(item.date!);
    final dateLabel = date == null
        ? 'Date unavailable'
        : DateFormat('d MMM yyyy').format(date.toLocal());
    final title = item.note?.trim().isNotEmpty == true
        ? item.note!
        : item.description?.trim().isNotEmpty == true
        ? item.description!
        : 'Goal contribution';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: color.withValues(alpha: .1),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.south_west_rounded, size: 19, color: color),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ink(AppTextSizes.small, weight: FontWeight.w600),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    const Icon(
                      Icons.calendar_today_outlined,
                      size: 11,
                      color: AppColors.muted,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      dateLabel,
                      style: ink(AppTextSizes.small, color: AppColors.muted),
                    ),
                    Container(
                      width: 3,
                      height: 3,
                      margin: const EdgeInsets.symmetric(horizontal: 7),
                      decoration: const BoxDecoration(
                        color: AppColors.muted,
                        shape: BoxShape.circle,
                      ),
                    ),
                    Flexible(
                      child: Text(
                        item.sourceAccountName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ink(AppTextSizes.small, color: AppColors.muted),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Text(
            '+${formatCurrency(item.amount)}',
            style: ink(
              AppTextSizes.small,
              weight: FontWeight.w700,
              color: AppColors.successInk,
            ),
          ),
        ],
      ),
    );
  }

  Widget _activityMessage(
    String message, {
    String? action,
    VoidCallback? onTap,
  }) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: AppColors.card,
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.cardBorder),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            message,
            style: ink(AppTextSizes.small, color: AppColors.muted),
          ),
        ),
        if (action != null) TextButton(onPressed: onTap, child: Text(action)),
      ],
    ),
  );
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) =>
      Container(width: 1, height: 34, color: AppColors.line);
}

class _MetricDivider extends StatelessWidget {
  const _MetricDivider();

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 34,
    margin: const EdgeInsets.symmetric(horizontal: 8),
    color: AppColors.line,
  );
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String action;
  final VoidCallback onAction;

  const _Message({
    required this.icon,
    required this.title,
    required this.message,
    required this.action,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 46, color: AppColors.primary),
          const SizedBox(height: 14),
          Text(
            title,
            style: textStyle(AppTextSizes.title, weight: FontWeight.w700),
          ),
          const SizedBox(height: 7),
          Text(
            message,
            textAlign: TextAlign.center,
            style: textStyle(AppTextSizes.small, color: AppColors.muted),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: onAction, child: Text(action)),
        ],
      ),
    ),
  );
}

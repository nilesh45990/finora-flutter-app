import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../constants/branding.dart';
import '../services/dashboard_api.dart';
import '../state/period.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';

const int _insightsPageSize = 12;

enum _InsightsStatus { loading, ready, empty, error }

class InsightsPage extends StatefulWidget {
  const InsightsPage({super.key});

  @override
  State<InsightsPage> createState() => _InsightsPageState();
}

class _InsightsPageState extends State<InsightsPage> {
  final ScrollController _scrollController = ScrollController();
  _InsightsStatus _status = _InsightsStatus.loading;
  DashboardSummary? _summary;
  CategoryData? _categories;
  List<BudgetRow> _budgets = const [];
  List<GoalRow> _goals = const [];
  HealthScore? _health;
  List<InsightItem> _insights = const [];
  String? _error;
  String? _interactionError;
  int _total = 0;
  int _generation = 0;
  bool _hasMore = false;
  bool _loadingMore = false;
  String _filter = 'all';
  final Set<String> _busyInsights = {};

  List<InsightItem> get _visibleInsights {
    return switch (_filter) {
      'priority' => _insights.where((item) => item.tone == 'red').toList(),
      'unread' => _insights.where((item) => !item.isRead).toList(),
      _ => _insights,
    };
  }

  @override
  void initState() {
    super.initState();
    periodStore.addListener(_onPeriodChanged);
    _scrollController.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    periodStore.removeListener(_onPeriodChanged);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onPeriodChanged() => _load();

  void _onScroll() {
    if (_scrollController.position.pixels >=
            _scrollController.position.maxScrollExtent - 240 &&
        _hasMore &&
        !_loadingMore &&
        _status == _InsightsStatus.ready) {
      _loadMore();
    }
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final period = periodStore.value;
    setState(() {
      _status = _InsightsStatus.loading;
      _summary = null;
      _categories = null;
      _budgets = const [];
      _goals = const [];
      _health = null;
      _insights = const [];
      _total = 0;
      _hasMore = false;
      _error = null;
      _interactionError = null;
    });

    try {
      Future<Object?> capture(Future<Object?> request) async {
        try {
          return await request;
        } catch (error) {
          return error;
        }
      }

      final results = await Future.wait<Object?>([
        capture(fetchSummary(period: period)),
        capture(fetchInsightFeed(period: period, limit: _insightsPageSize)),
        capture(fetchExpenseCategories(period: period)),
        capture(fetchBudgets(period: period)),
        capture(fetchGoals()),
        capture(fetchHealthScore(period: period)),
      ]);
      if (!mounted || generation != _generation) return;
      final summary = results[0];
      final feed = results[1];
      if (summary is! DashboardSummary || feed is! InsightFeedPage) {
        final failure = feed is Error || feed is Exception ? feed : summary;
        throw failure ?? StateError('Unable to load financial insights');
      }
      setState(() {
        _summary = summary;
        _categories = results[2] is CategoryData
            ? results[2] as CategoryData
            : null;
        _budgets = results[3] is List<BudgetRow>
            ? results[3] as List<BudgetRow>
            : const [];
        _goals = results[4] is List<GoalRow>
            ? results[4] as List<GoalRow>
            : const [];
        _health = results[5] is HealthScore ? results[5] as HealthScore : null;
        _insights = feed.items;
        _total = feed.total;
        _hasMore = feed.hasMore;
        _status = feed.items.isEmpty
            ? _InsightsStatus.empty
            : _InsightsStatus.ready;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = '$error';
        _status = _InsightsStatus.error;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    final generation = _generation;
    final period = periodStore.value;
    setState(() {
      _loadingMore = true;
      _interactionError = null;
    });
    try {
      final feed = await fetchInsightFeed(
        period: period,
        limit: _insightsPageSize,
        offset: _insights.length,
      );
      if (!mounted || generation != _generation) return;
      final known = _insights.map((item) => item.id).toSet();
      setState(() {
        _insights = [
          ..._insights,
          ...feed.items.where((item) => !known.contains(item.id)),
        ];
        _total = feed.total;
        _hasMore = feed.hasMore;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() => _interactionError = '$error');
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loadingMore = false);
      }
    }
  }

  Future<void> _markRead(InsightItem insight) async {
    if (_busyInsights.contains(insight.id)) return;
    setState(() {
      _busyInsights.add(insight.id);
      _interactionError = null;
    });
    try {
      await markInsightRead(insight.id);
      if (!mounted) return;
      setState(() {
        _insights = _insights
            .map(
              (item) =>
                  item.id == insight.id ? item.copyWith(isRead: true) : item,
            )
            .toList();
      });
    } catch (error) {
      if (mounted) setState(() => _interactionError = '$error');
    } finally {
      if (mounted) setState(() => _busyInsights.remove(insight.id));
    }
  }

  Future<void> _dismiss(InsightItem insight) async {
    if (_busyInsights.contains(insight.id)) return;
    setState(() {
      _busyInsights.add(insight.id);
      _interactionError = null;
    });
    try {
      await dismissInsight(insight.id);
      if (!mounted) return;
      setState(() {
        _insights = _insights.where((item) => item.id != insight.id).toList();
        _total = math.max(0, _total - 1);
        if (_insights.isEmpty) _status = _InsightsStatus.empty;
      });
    } catch (error) {
      if (mounted) setState(() => _interactionError = '$error');
    } finally {
      if (mounted) setState(() => _busyInsights.remove(insight.id));
    }
  }

  void _upgrade() {
    Navigator.of(context).pushNamed('/premium');
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: 'AI Insights',
      sub: 'Your financial picture, priorities, and next best moves',
      selectedId: 'insights',
      mobileCoachDestinationId: 'insights',
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: _status == _InsightsStatus.loading
            ? _loadingView()
            : _coachContent(),
      ),
    );
  }

  Widget _loadingView() {
    return const Center(
      key: ValueKey('coach-loading'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(
              strokeWidth: 2.6,
              color: AppColors.primary,
            ),
          ),
          SizedBox(height: 14),
          Text(
            'Preparing your coaching view…',
            style: TextStyle(color: AppColors.muted),
          ),
        ],
      ),
    );
  }

  Widget _coachContent() {
    return RefreshIndicator(
      key: const ValueKey('coach-content'),
      onRefresh: _load,
      child: CustomScrollView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 24),
            sliver: SliverToBoxAdapter(child: _overview()),
          ),
          SliverToBoxAdapter(child: _sectionHeading()),
          if (_interactionError != null)
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 12),
              sliver: SliverToBoxAdapter(child: _inlineError()),
            ),
          ..._content(),
          SliverToBoxAdapter(child: _loadMoreFooter()),
          const SliverToBoxAdapter(child: SizedBox(height: 104)),
        ],
      ),
    );
  }

  Widget _overview() {
    final summary = _summary;
    final metrics =
        <
          ({
            String label,
            double? value,
            double? change,
            Color color,
            IconData icon,
            bool percent,
          })
        >[
          (
            label: 'Available balance',
            value: summary?.totalBalance.value,
            change: summary?.totalBalance.changePercent,
            color: AppColors.primary,
            icon: Icons.account_balance_wallet_outlined,
            percent: false,
          ),
          (
            label: 'Cash-flow change',
            value: summary?.netCashFlow.value,
            change: summary?.netCashFlow.changePercent,
            color: (summary?.netCashFlow.value ?? 0) < 0
                ? AppColors.danger
                : AppColors.success,
            icon: Icons.swap_vert_rounded,
            percent: false,
          ),
          (
            label: 'Savings rate',
            value: summary?.savingsRate.value,
            change: summary?.savingsRate.changePercent,
            color: AppColors.info,
            icon: Icons.percent_rounded,
            percent: true,
          ),
          (
            label: 'Debt still owed',
            value: summary?.totalLiabilities.value,
            change: summary?.totalLiabilities.changePercent,
            color: AppColors.warning,
            icon: Icons.credit_card_outlined,
            percent: false,
          ),
        ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _coachHero(),
        const SizedBox(height: 18),
        _sectionLabel('Money snapshot', periodStore.value.label),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 12.0;
            final columns = constraints.maxWidth >= 960
                ? 4
                : constraints.maxWidth >= 340
                ? 2
                : 1;
            final cardWidth =
                (constraints.maxWidth - (columns - 1) * gap) / columns;
            final compact = cardWidth < 260;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: metrics
                  .map(
                    (metric) => SizedBox(
                      width: cardWidth,
                      child: _MetricCard(
                        metric: metric,
                        loading: _status == _InsightsStatus.loading,
                        compact: compact,
                      ),
                    ),
                  )
                  .toList(),
            );
          },
        ),
        if (_status != _InsightsStatus.loading && summary != null) ...[
          const SizedBox(height: 18),
          _coachingDashboard(),
        ],
      ],
    );
  }

  Widget _coachHero() {
    final summary = _summary;
    final score = _health?.value?.clamp(0, 100).toDouble();
    final savingsRate = summary?.savingsRate.value ?? 0;
    final expenses = summary?.totalExpenses.value ?? 0;
    final income = summary?.totalIncome.value ?? 0;
    final spendingRate = income > 0 ? (expenses / income * 100) : null;
    final priority = _insights
        .where((item) => !item.isRead && item.tone == 'red')
        .firstOrNull;
    final fallback = _insights.where((item) => !item.isRead).firstOrNull;
    final focus = priority ?? fallback;

    String headline;
    String body;
    if (_status == _InsightsStatus.loading) {
      headline = 'Building your financial picture';
      body = 'Reviewing cash flow, habits, budgets, and goals for this period.';
    } else if (summary == null) {
      headline = 'Your coaching view will grow with your activity';
      body = 'Add transactions and categories to unlock tailored patterns, forecasts, and next steps.';
    } else if ((score ?? savingsRate) >= 75 || savingsRate >= 20) {
      headline = 'Your money is moving in the right direction';
      body = 'Protect the progress by keeping spending intentional and giving every saved rupee a job.';
    } else if ((score ?? 50) >= 50 || savingsRate >= 10) {
      headline = 'You have a solid base to build on';
      body = 'A few focused adjustments can create more room for savings and goals.';
    } else {
      headline = 'Let’s create more breathing room';
      body = 'Start with the highest-impact action below, then review progress next period.';
    }

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: AppRadii.card,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primarySoft, AppColors.card],
        ),
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D211D35),
            blurRadius: 20,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 660;
          final intro = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.08),
                  borderRadius: AppRadii.pill,
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.12),
                  ),
                ),
                child: Text(
                  'FINANCIAL COACH · ${periodStore.value.label.toUpperCase()}',
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                    color: AppColors.primaryStrong,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                headline,
                style: GoogleFonts.dmSans(
                  fontSize: compact ? 22 : 27,
                  height: 1.12,
                  letterSpacing: -0.7,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                body,
                style: GoogleFonts.dmSans(
                  fontSize: 12.5,
                  height: 1.55,
                  color: AppColors.bodyText,
                ),
              ),
              if (focus?.action?.isNotEmpty == true) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: AppRadii.card,
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.bolt_rounded,
                        size: 18,
                        color: AppColors.warning,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'BEST NEXT MOVE',
                              style: GoogleFonts.dmSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.7,
                                color: AppColors.warning,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              focus!.action!,
                              style: GoogleFonts.dmSans(
                                fontSize: 12,
                                height: 1.45,
                                fontWeight: FontWeight.w600,
                                color: AppColors.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          );
          final scoreCard = _CoachScore(
            score: score,
            balance: summary?.totalBalance.value,
            savingsRate: savingsRate,
            spendingRate: spendingRate,
            loading: _status == _InsightsStatus.loading,
          );
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [intro, const SizedBox(height: 18), scoreCard],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(flex: 3, child: intro),
              const SizedBox(width: 28),
              Expanded(flex: 2, child: scoreCard),
            ],
          );
        },
      ),
    );
  }

  Widget _sectionLabel(String title, String subtitle) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Text(
            title,
            style: GoogleFonts.dmSans(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
        ),
        Text(subtitle, style: muted(12)),
      ],
    );
  }

  Widget _coachingDashboard() {
    final categoryItems =
        _categories?.items.take(4).toList() ?? const <CategoryItem>[];
    final atRisk = _budgets.where((budget) => budget.progress >= 80).length;
    final activeGoals = _goals
        .where((goal) => goal.status.toUpperCase() == 'ACTIVE')
        .toList();
    final goalProgress = activeGoals.isEmpty
        ? null
        : activeGoals.fold<double>(0, (sum, goal) => sum + goal.progress) /
              activeGoals.length;
    final cards = <Widget>[
      _DetailCard(
        icon: Icons.donut_large_rounded,
        title: 'Where your money went',
        subtitle: categoryItems.isEmpty
            ? 'Add categorized expenses to reveal patterns.'
            : '${categoryItems.length} leading categories this period',
        actionLabel: 'View transactions',
        onAction: () => Navigator.of(context).pushNamed('/transactions'),
        child: categoryItems.isEmpty
            ? const _CompactEmpty(label: 'No category breakdown yet')
            : Column(
                children: categoryItems.map((category) {
                  final total = _categories?.total ?? 0;
                  final share = category.percentage > 0
                      ? category.percentage
                      : total > 0
                      ? category.amount / total * 100
                      : 0.0;
                  return _CategoryRow(category: category, share: share);
                }).toList(),
              ),
      ),
      _DetailCard(
        icon: Icons.track_changes_rounded,
        title: 'Plans & progress',
        subtitle: 'Stay ahead of limits and milestones.',
        actionLabel: 'Manage plans',
        onAction: () => Navigator.of(context).pushNamed('/budget'),
        child: Column(
          children: [
            _PlanStat(
              label: 'Active budgets',
              value: '${_budgets.length}',
              detail: atRisk == 0
                  ? 'All tracked budgets look safe'
                  : '$atRisk need attention',
              color: atRisk == 0 ? AppColors.success : AppColors.warning,
            ),
            const SizedBox(height: 12),
            _PlanStat(
              label: 'Active goals',
              value: '${activeGoals.length}',
              detail: goalProgress == null
                  ? 'Create a goal for your next milestone'
                  : '${goalProgress.toStringAsFixed(0)}% average progress',
              color: AppColors.primary,
            ),
          ],
        ),
      ),
      _DetailCard(
        icon: Icons.monitor_heart_outlined,
        title: 'Health drivers',
        subtitle: 'The habits shaping your overall score.',
        actionLabel: 'Improve with insights',
        onAction: () => _scrollController.animateTo(
          math.min(780, _scrollController.position.maxScrollExtent),
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
        ),
        child: _health == null
            ? const _CompactEmpty(
                label: 'Keep tracking to unlock your health score',
              )
            : Column(
                children: [
                  _HealthDriver(
                    label: 'Savings rate',
                    value: _health!.savingsRate,
                    max: 30,
                  ),
                  _HealthDriver(
                    label: 'Budget discipline',
                    value: _health!.budgetDiscipline,
                    max: 25,
                  ),
                  _HealthDriver(
                    label: 'Goal progress',
                    value: _health!.goalProgress,
                    max: 20,
                  ),
                  _HealthDriver(
                    label: 'Spending stability',
                    value: _health!.spendingStability,
                    max: 15,
                  ),
                  _HealthDriver(
                    label: 'Financial habits',
                    value: _health!.financialHabits,
                    max: 10,
                  ),
                ],
              ),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionLabel(
          'Your coaching dashboard',
          'Built from your real activity',
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 1050
                ? 3
                : constraints.maxWidth >= 680
                ? 2
                : 1;
            final width = columns == 1
                ? constraints.maxWidth
                : (constraints.maxWidth - (columns - 1) * 14) / columns;
            return Wrap(
              spacing: 14,
              runSpacing: 14,
              children: cards
                  .map((card) => SizedBox(width: width, child: card))
                  .toList(),
            );
          },
        ),
      ],
    );
  }

  Widget _sectionHeading() {
    final isRange = periodStore.value.mode == PeriodMode.range;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Personalized guidance',
                      style: GoogleFonts.dmSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    if (isRange) ...[
                      const SizedBox(height: 5),
                      Text(
                        'Compared with the preceding period of equal length. Choose a month for monthly forecasts.',
                        style: muted(12),
                      ),
                    ],
                    const SizedBox(height: 5),
                    Text(
                      'Signals are ranked by urgency, with a practical next step for each.',
                      style: muted(12),
                    ),
                  ],
                ),
              ),
              if (_summary != null) ...[
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: AppRadii.control,
                    border: Border.all(color: AppColors.line),
                  ),
                  child: Text(
                    '$_total insights',
                    style: GoogleFonts.dmSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.bodyText,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (_status == _InsightsStatus.ready) ...[
            const SizedBox(height: 13),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _InsightFilterChip(
                  label: 'All',
                  count: _insights.length,
                  selected: _filter == 'all',
                  onTap: () => setState(() => _filter = 'all'),
                ),
                _InsightFilterChip(
                  label: 'Priority',
                  count: _insights.where((item) => item.tone == 'red').length,
                  selected: _filter == 'priority',
                  onTap: () => setState(() => _filter = 'priority'),
                ),
                _InsightFilterChip(
                  label: 'Unread',
                  count: _insights.where((item) => !item.isRead).length,
                  selected: _filter == 'unread',
                  onTap: () => setState(() => _filter = 'unread'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _content() {
    if (_status == _InsightsStatus.loading) {
      return [
        SliverToBoxAdapter(
          child: FinCard(
            child: Row(
              children: [
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Text('Reviewing this period…', style: muted(13)),
              ],
            ),
          ),
        ),
      ];
    }

    if (_status == _InsightsStatus.error) {
      return [
        SliverToBoxAdapter(
          child: FinCard(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 42),
            child: DashboardEmpty(
              icon: Icons.lightbulb_outline_rounded,
              title: 'Insights unavailable',
              description: _error ?? 'We could not review this period.',
              actionLabel: 'Try again',
              onAction: _load,
            ),
          ),
        ),
      ];
    }

    if (_status == _InsightsStatus.empty) {
      return [
        SliverToBoxAdapter(
          child: FinCard(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 42),
            child: DashboardEmpty(
              icon: Icons.lightbulb_outline_rounded,
              title: 'No insights yet',
              description:
                  'Keep recording transactions so ${Branding.productName} can identify meaningful changes and useful trends.',
              actionLabel: 'Add transaction',
              onAction: () =>
                  Navigator.of(context).pushNamed('/transaction-add'),
            ),
          ),
        ),
      ];
    }

    if (_visibleInsights.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: FinCard(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
            child: DashboardEmpty(
              compact: true,
              icon: Icons.check_circle_outline_rounded,
              title: 'Nothing in this view',
              description: _filter == 'priority'
                  ? 'No urgent signals right now. That’s a good thing.'
                  : 'You have reviewed every visible insight.',
              actionLabel: 'Show all',
              onAction: () => setState(() => _filter = 'all'),
            ),
          ),
        ),
      ];
    }

    return [
      SliverLayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.crossAxisExtent >= 1050
              ? 3
              : constraints.crossAxisExtent >= 680
              ? 2
              : 1;
          final width = columns == 1
              ? constraints.crossAxisExtent
              : (constraints.crossAxisExtent - (columns - 1) * 14) / columns;
          return SliverToBoxAdapter(
            child: Wrap(
              spacing: 14,
              runSpacing: 14,
              crossAxisAlignment: WrapCrossAlignment.start,
              children: _visibleInsights.map((insight) {
                return SizedBox(
                  width: width,
                  child: _InsightCard(
                    insight: insight,
                    busy: _busyInsights.contains(insight.id),
                    onRead: () => _markRead(insight),
                    onDismiss: () => _dismiss(insight),
                    onUpgrade: _upgrade,
                  ),
                );
              }).toList(),
            ),
          );
        },
      ),
    ];
  }

  Widget _inlineError() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: AppColors.dangerSoft,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, size: 18, color: AppColors.danger),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              _interactionError!,
              style: GoogleFonts.dmSans(
                fontSize: 12,
                color: AppColors.dangerInk,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _loadMoreFooter() {
    if (_status != _InsightsStatus.ready) return const SizedBox.shrink();
    return SizedBox(
      height: 58,
      child: Center(
        child: _loadingMore
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: AppColors.primary,
                ),
              )
            : Text(
                _hasMore ? 'Scroll for more' : 'You’re all caught up',
                style: muted(12),
              ),
      ),
    );
  }
}

class _CoachScore extends StatelessWidget {
  final double? score;
  final double? balance;
  final double savingsRate;
  final double? spendingRate;
  final bool loading;

  const _CoachScore({
    required this.score,
    required this.balance,
    required this.savingsRate,
    required this.spendingRate,
    required this.loading,
  });

  @override
  Widget build(BuildContext context) {
    final value = score ?? savingsRate.clamp(0, 100).toDouble();
    final hasScore = score != null;
    final scoreColor = !hasScore
        ? AppColors.primary
        : value >= 75
        ? AppColors.success
        : value >= 50
        ? AppColors.warning
        : AppColors.danger;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: .08),
            blurRadius: 18,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            height: 78,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: loading ? null : value / 100,
                    strokeWidth: 7,
                    strokeCap: StrokeCap.round,
                    color: scoreColor,
                    backgroundColor: AppColors.trackBackground,
                  ),
                ),
                Text(
                  loading ? '…' : value.toStringAsFixed(0),
                  style: GoogleFonts.dmSans(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasScore ? 'Financial health' : 'Savings pulse',
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 7),
                _HeroStat(
                  label: 'Balance',
                  value: loading ? '—' : formatCurrency(balance),
                ),
                const SizedBox(height: 4),
                _HeroStat(
                  label: 'Saved',
                  value: '${savingsRate.toStringAsFixed(1)}%',
                ),
                const SizedBox(height: 4),
                _HeroStat(
                  label: 'Spent',
                  value: spendingRate == null
                      ? '—'
                      : '${spendingRate!.toStringAsFixed(1)}%',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  final String label;
  final String value;

  const _HeroStat({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
        ),
      ),
      Text(
        value,
        style: GoogleFonts.dmSans(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
        ),
      ),
    ],
  );
}

class _MetricCard extends StatelessWidget {
  final ({
    String label,
    double? value,
    double? change,
    Color color,
    IconData icon,
    bool percent,
  })
  metric;
  final bool loading;
  final bool compact;

  const _MetricCard({
    required this.metric,
    required this.loading,
    required this.compact,
  });

  @override
  Widget build(BuildContext context) {
    final change = metric.change;
    return FinCard(
      showShadow: false,
      padding: EdgeInsets.all(compact ? 10 : 15),
      child: compact
          ? _compactContent(change)
          : Row(
              children: [
                _icon(38, 19),
                const SizedBox(width: 11),
                Expanded(child: _details(change)),
              ],
            ),
    );
  }

  Widget _compactContent(double? change) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _icon(32, 17),
        const SizedBox(height: 9),
        Text(
          metric.label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: muted(12),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 20,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(_value, style: _valueStyle(15)),
          ),
        ),
        const SizedBox(height: 3),
        SizedBox(
          height: 17,
          child: !loading && change != null
              ? Text(
                  formatSignedPercent(change),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    color: AppColors.muted,
                  ),
                )
              : null,
        ),
      ],
    );
  }

  Widget _details(double? change) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(metric.label, style: muted(12)),
        const SizedBox(height: 4),
        Text(
          _value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _valueStyle(17),
        ),
        if (!loading && change != null) ...[
          const SizedBox(height: 3),
          Text(
            '${formatSignedPercent(change)} vs previous period',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
          ),
        ],
      ],
    );
  }

  Widget _icon(double size, double iconSize) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: metric.color.withValues(alpha: 0.1),
        borderRadius: compact ? AppRadii.control : AppRadii.card,
      ),
      child: Icon(metric.icon, size: iconSize, color: metric.color),
    );
  }

  String get _value => loading
      ? 'Loading…'
      : metric.value == null
      ? '—'
      : metric.percent
      ? formatPercent(metric.value)
      : formatCurrency(metric.value);

  TextStyle _valueStyle(double size) {
    return GoogleFonts.dmSans(
      fontSize: size,
      fontWeight: FontWeight.w800,
      color: AppColors.ink,
    );
  }
}

class _DetailCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onAction;
  final Widget child;

  const _DetailCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onAction,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => FinCard(
    showShadow: false,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: AppRadii.control,
              ),
              child: Icon(icon, size: 18, color: AppColors.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.dmSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: muted(12),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        child,
        const SizedBox(height: 12),
        InkWell(
          onTap: onAction,
          borderRadius: AppRadii.compact,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Text(
                  actionLabel,
                  style: GoogleFonts.dmSans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.arrow_forward_rounded,
                  size: 14,
                  color: AppColors.primary,
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _CategoryRow extends StatelessWidget {
  final CategoryItem category;
  final double share;

  const _CategoryRow({required this.category, required this.share});

  @override
  Widget build(BuildContext context) {
    final color = Color(category.colorValue);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  category.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.dmSans(
                    fontSize: 10.5,
                    color: AppColors.bodyText,
                  ),
                ),
              ),
              Text(
                formatCurrency(category.amount),
                style: GoogleFonts.dmSans(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(width: 7),
              SizedBox(
                width: 32,
                child: Text(
                  '${share.toStringAsFixed(0)}%',
                  textAlign: TextAlign.end,
                  style: muted(12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ProgressTrack(fraction: share / 100, fill: color, height: 5),
        ],
      ),
    );
  }
}

class _PlanStat extends StatelessWidget {
  final String label;
  final String value;
  final String detail;
  final Color color;

  const _PlanStat({
    required this.label,
    required this.value,
    required this.detail,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.07),
      borderRadius: AppRadii.card,
      border: Border.all(color: color.withValues(alpha: 0.12)),
    ),
    child: Row(
      children: [
        Text(
          value,
          style: GoogleFonts.dmSans(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: GoogleFonts.dmSans(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: muted(12),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _HealthDriver extends StatelessWidget {
  final String label;
  final double? value;
  final double max;

  const _HealthDriver({
    required this.label,
    required this.value,
    required this.max,
  });

  @override
  Widget build(BuildContext context) {
    final amount = value ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        children: [
          SizedBox(
            width: 92,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: muted(12),
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: ProgressTrack(
              fraction: max == 0 ? 0 : amount / max,
              fill: AppColors.primary,
              height: 6,
            ),
          ),
          const SizedBox(width: 7),
          SizedBox(
            width: 37,
            child: Text(
              '${amount.toStringAsFixed(0)}/${max.toStringAsFixed(0)}',
              textAlign: TextAlign.end,
              style: muted(12),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactEmpty extends StatelessWidget {
  final String label;

  const _CompactEmpty({required this.label});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.shellBackground,
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.line),
    ),
    child: Text(label, textAlign: TextAlign.center, style: muted(10.5)),
  );
}

class _InsightFilterChip extends StatelessWidget {
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  const _InsightFilterChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? AppColors.primary : Colors.white,
    borderRadius: AppRadii.pill,
    child: InkWell(
      onTap: onTap,
      borderRadius: AppRadii.pill,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: AppRadii.pill,
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.line,
          ),
        ),
        child: Text(
          '$label  $count',
          style: GoogleFonts.dmSans(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.bodyText,
          ),
        ),
      ),
    ),
  );
}

class _InsightCard extends StatelessWidget {
  final InsightItem insight;
  final bool busy;
  final VoidCallback onRead;
  final VoidCallback onDismiss;
  final VoidCallback onUpgrade;

  const _InsightCard({
    required this.insight,
    required this.busy,
    required this.onRead,
    required this.onDismiss,
    required this.onUpgrade,
  });

  bool get _partiallyLocked =>
      !insight.access.locked && insight.access.lockedFields.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final color = toneColor(insight.tone);
    final soft = toneSoft(insight.tone);
    return Opacity(
      opacity: insight.isRead ? 0.78 : 1,
      child: FinCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: soft,
                    borderRadius: AppRadii.card,
                  ),
                  child: Icon(_toneIcon(), size: 19, color: color),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 7,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            _typeLabel(insight.type).toUpperCase(),
                            style: GoogleFonts.dmSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.7,
                              color: AppColors.muted,
                            ),
                          ),
                          if (insight.access.tier == 'premium')
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primarySoft,
                                borderRadius: AppRadii.pill,
                              ),
                              child: Text(
                                'PREMIUM',
                                style: GoogleFonts.dmSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        insight.title,
                        style: GoogleFonts.dmSans(
                          fontSize: 15,
                          height: 1.3,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 13),
            Text(
              insight.message,
              style: GoogleFonts.dmSans(
                fontSize: 12.5,
                height: 1.55,
                color: AppColors.bodyText,
              ),
            ),
            if (insight.metrics.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: insight.metrics.map((metric) {
                  return Container(
                    constraints: const BoxConstraints(minWidth: 94),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.shellBackground,
                      borderRadius: AppRadii.control,
                      border: Border.all(color: AppColors.line),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(metric.label, style: muted(12)),
                        const SizedBox(height: 3),
                        Text(
                          _formatMetric(metric),
                          style: GoogleFonts.dmSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ],
            if (insight.chart.isNotEmpty) ...[
              const SizedBox(height: 14),
              _miniChart(),
            ],
            ..._premiumDetails(),
            const SizedBox(height: 14),
            if (insight.access.locked || _partiallyLocked)
              Material(
                color: AppColors.primarySoft,
                borderRadius: AppRadii.card,
                child: InkWell(
                  onTap: onUpgrade,
                  borderRadius: AppRadii.card,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.lock_outline_rounded,
                          size: 19,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                insight.access.locked
                                    ? 'Unlock this insight'
                                    : 'Unlock the full analysis',
                                style: GoogleFonts.dmSans(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.primaryStrong,
                                ),
                              ),
                              if (insight.action?.isNotEmpty == true) ...[
                                const SizedBox(height: 2),
                                Text(insight.action!, style: muted(12)),
                              ],
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 13,
                          color: AppColors.primary,
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else if (insight.action?.isNotEmpty == true)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: AppRadii.card,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'NEXT STEP',
                      style: GoogleFonts.dmSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      insight.action!,
                      style: GoogleFonts.dmSans(
                        fontSize: 12,
                        height: 1.4,
                        color: AppColors.primaryStrong,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 13),
            Container(
              padding: const EdgeInsets.only(top: 10),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.line)),
              ),
              child: Row(
                children: [
                  if (busy)
                    const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.primary,
                      ),
                    )
                  else if (insight.isRead)
                    Text('Read', style: muted(12))
                  else
                    TextButton(
                      onPressed: onRead,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 34),
                      ),
                      child: const Text('Mark as read'),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: busy ? null : onDismiss,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.muted,
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 34),
                    ),
                    child: const Text('Dismiss'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniChart() {
    final maxValue = insight.chart.fold<double>(
      1,
      (max, item) => math.max(max, item.value),
    );
    return Column(
      children: insight.chart.map((item) {
        final fraction = math.max(0.04, item.value / maxValue);
        return Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: Row(
            children: [
              SizedBox(width: 58, child: Text(item.label, style: muted(12))),
              Expanded(
                child: ClipRRect(
                  borderRadius: AppRadii.pill,
                  child: LinearProgressIndicator(
                    value: fraction,
                    minHeight: 7,
                    color: AppColors.primary,
                    backgroundColor: AppColors.primarySoft,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 65,
                child: Text(
                  formatCurrency(item.value),
                  textAlign: TextAlign.end,
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  List<Widget> _premiumDetails() {
    final details = insight.premiumDetails;
    if (details == null) return const [];
    final rows = <Widget>[];
    final exhaustion = details.projectedExhaustionDate;
    if (exhaustion?.isNotEmpty == true) {
      final parsed = DateTime.tryParse('${exhaustion!}T00:00:00');
      final date = parsed == null
          ? exhaustion
          : DateFormat('d MMM').format(parsed);
      var text = 'Projected exhaustion: $date';
      if (details.recommendedDailyLimit != null) {
        text +=
            ' · Safe daily limit: ${formatCurrency(details.recommendedDailyLimit)}';
      }
      rows.add(_detailCallout(text));
    }
    for (final hike in details.priceHikes) {
      rows.add(
        _detailCallout(
          '${hike.name} increased from ${formatCurrency(hike.previousAmount)} to ${formatCurrency(hike.currentAmount)}.',
        ),
      );
    }
    final goal = details.suggestedGoal;
    if (goal != null) {
      rows.add(
        _detailCallout(
          'Suggested allocation: ${formatCurrency(goal.amount)} to ${goal.name}.',
        ),
      );
    }
    if (details.advice?.isNotEmpty == true) {
      rows.add(_detailCallout(details.advice!));
    }
    return rows;
  }

  Widget _detailCallout(String text) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Container(
      width: double.infinity,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: AppColors.shellBackground,
        borderRadius: AppRadii.control,
        border: Border.all(color: AppColors.line),
      ),
      child: Text(
        text,
        style: GoogleFonts.dmSans(
          fontSize: 12,
          height: 1.45,
          color: AppColors.bodyText,
        ),
      ),
    ),
  );

  IconData _toneIcon() {
    if (insight.tone == 'red') return Icons.priority_high_rounded;
    if (insight.tone == 'green') return Icons.check_rounded;
    return Icons.info_outline_rounded;
  }
}

String _typeLabel(String type) {
  const labels = {
    'cash_flow': 'Cash flow',
    'category_overspend': 'Category alert',
    'spending_pace': 'Spending pace',
    'subscription_audit': 'Subscriptions',
    'burn_rate_runway': 'Budget forecast',
    'smart_goal_booster': 'Goal booster',
    'weekend_spike': 'Behavior',
    'category_change': 'Category change',
    'budget_risk': 'Budget risk',
    'upcoming_bills': 'Upcoming bills',
  };
  return labels[type] ?? 'Insight';
}

String _formatMetric(InsightMetric metric) {
  if (metric.format == 'currency') return formatCurrency(metric.value);
  if (metric.format == 'percentage') {
    return '${metric.value.toStringAsFixed(1)}%';
  }
  return NumberFormat.decimalPattern('en_IN').format(metric.value.round());
}

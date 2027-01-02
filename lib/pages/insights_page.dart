import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../constants/branding.dart';
import '../constants/api.dart';
import '../offline/offline_store.dart';
import '../services/auth_api.dart';
import '../services/dashboard_api.dart';
import '../services/payments_api.dart';
import '../state/period.dart';
import '../theme/app_colors.dart';
import '../widgets/loading_skeleton.dart';
import '../widgets/ai_consent_sheet.dart';
import '../widgets/app_shell.dart';
import '../widgets/cloud_feature_gate.dart';
import '../widgets/dashboard_widgets.dart';

const int _insightsPageSize = 12;
// Highest page size the budgets API accepts; enough to count every active budget.
const int _planBudgetPageSize = 100;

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
  int _activeBudgetCount = 0;
  List<GoalRow> _goals = const [];
  HealthScore? _health;
  List<InsightItem> _insights = const [];
  String _insightDisclaimer = '';
  String _insightDisclaimerVersion = '';
  String? _error;
  String? _interactionError;
  int _total = 0;
  int _generation = 0;
  bool _hasMore = false;
  bool _loadingMore = false;
  String _filter = 'all';
  final Set<String> _busyInsights = {};
  final Map<String, AiInsightNarrative> _aiExplanations = {};
  final Map<String, GlobalKey> _insightKeys = {};
  AiInsightNarrative? _aiSummary;
  String? _coachText;

  Future<String?> _loadCoach() async {
    final response = await apiPost(
      '${ApiConfig.apiBase}/api/v1/coach/explain',
      <String, dynamic>{},
    );
    final data = response is Map ? response['data'] : null;
    return data is Map ? data['responseText']?.toString() : null;
  }

  bool _isPaid = false;
  bool _aiSummaryLoading = false;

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
    offlineStore.refreshed.addListener(_onPeriodChanged);
    _scrollController.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    periodStore.removeListener(_onPeriodChanged);
    offlineStore.refreshed.removeListener(_onPeriodChanged);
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
      _activeBudgetCount = 0;
      _goals = const [];
      _health = null;
      _insights = const [];
      _insightDisclaimer = '';
      _insightDisclaimerVersion = '';
      _insightKeys.clear();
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
        capture(
          fetchBudgetPage(
            period: period,
            limit: _planBudgetPageSize,
            status: 'active',
          ),
        ),
        capture(fetchGoals()),
        capture(fetchHealthScore(period: period)),
        capture(getAccessSnapshot()),
        if (period.mode == PeriodMode.month &&
            period.month == currentMonthToken())
          capture(_loadCoach()),
      ]);
      if (!mounted || generation != _generation) return;
      final summary = results[0];
      final feed = results[1];
      if (summary is! DashboardSummary || feed is! InsightFeedPage) {
        final failure = feed is Error || feed is Exception ? feed : summary;
        throw failure ?? StateError('Unable to load financial insights');
      }
      final access = results[6] is AccessSnapshot
          ? results[6] as AccessSnapshot
          : null;
      AiInsightNarrative? aiSummary;
      if (access?.active == true) {
        try {
          aiSummary = await fetchLatestWeeklyAiSummary();
        } catch (_) {
          // The deterministic insights stay usable when the optional AI summary fails.
        }
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        _summary = summary;
        _categories = results[2] is CategoryData
            ? results[2] as CategoryData
            : null;
        final budgetPage = results[3] is BudgetPageResult
            ? results[3] as BudgetPageResult
            : null;
        _budgets = budgetPage?.items ?? const [];
        _activeBudgetCount = budgetPage?.total ?? _budgets.length;
        _goals = results[4] is List<GoalRow>
            ? results[4] as List<GoalRow>
            : const [];
        _health = results[5] is HealthScore ? results[5] as HealthScore : null;
        _isPaid = access?.active == true;
        _aiSummary = aiSummary;
        _coachText = results.length > 7 ? results[7] as String? : null;
        _insights = feed.items;
        _insightDisclaimer = feed.disclaimer;
        _insightDisclaimerVersion = feed.disclaimerVersion;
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

  Future<void> _generateAiSummary() async {
    if (!_isPaid) {
      _upgrade();
      return;
    }
    if (!_canGenerateAiBrief) return;
    setState(() {
      _aiSummaryLoading = true;
      _interactionError = null;
    });
    try {
      final summary = await withAiConsent(context, generateWeeklyAiSummary);
      if (mounted) setState(() => _aiSummary = summary);
    } catch (error) {
      if (mounted) setState(() => _interactionError = '$error');
    } finally {
      if (mounted) setState(() => _aiSummaryLoading = false);
    }
  }

  bool get _canGenerateAiBrief =>
      _insights
          .where((insight) => !insight.access.locked)
          .map((insight) => insight.type)
          .toSet()
          .length >=
      2;

  InsightItem? _insightById(String id) {
    for (final insight in _insights) {
      if (insight.id == id) return insight;
    }
    return null;
  }

  void _focusInsight(String id) {
    final targetContext = _insightKeys[id]?.currentContext;
    if (targetContext == null && _filter != 'all') {
      setState(() => _filter = 'all');
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusInsight(id));
      return;
    }
    if (targetContext == null) return;
    Scrollable.ensureVisible(
      targetContext,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
      alignment: .08,
    );
  }

  Future<void> _explain(InsightItem insight) async {
    if (!_isPaid) {
      _upgrade();
      return;
    }
    if (_busyInsights.contains(insight.id)) return;
    setState(() {
      _busyInsights.add(insight.id);
      _interactionError = null;
    });
    try {
      final explanation = await withAiConsent(
        context,
        () => explainInsightWithAi(insight.id),
      );
      if (mounted) {
        setState(() => _aiExplanations[insight.id] = explanation);
      }
    } catch (error) {
      if (mounted) setState(() => _interactionError = '$error');
    } finally {
      if (mounted) setState(() => _busyInsights.remove(insight.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!signedIn.value) {
      return AppShell(
        title: 'Financial Insights',
        sub: 'Your financial picture, priorities, and next best moves',
        selectedId: 'insights',
        body: const CloudFeatureGate(
          title: 'AI Financial Coach needs an account',
          message: 'Insights and coaching run in the cloud. Your local tracking still works offline. Sign in to use this feature.',
          guest: true,
        ),
      );
    }
    return AppShell(
      title: 'Financial Insights',
      sub: 'Your financial picture, priorities, and next best moves',
      selectedId: 'insights',
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        child: _status == _InsightsStatus.loading
            ? _loadingView()
            : _coachContent(),
      ),
    );
  }

  Widget _loadingView() =>
      LoadingSkeleton.insights(key: const ValueKey('coach-loading'));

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
            label: 'Net cash flow',
            value: summary?.netCashFlow.value,
            change: summary?.netCashFlow.changePercent,
            color: (summary?.netCashFlow.value ?? 0) < 0
                ? AppColors.dangerInk
                : AppColors.successInk,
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
            label: 'Credit-card outstanding',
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
        _aiSummaryCard(),
        if (_insightDisclaimer.isNotEmpty) ...[
          const SizedBox(height: 8),
          Semantics(
            label: 'AI guidance disclaimer version $_insightDisclaimerVersion',
            child: Text(_insightDisclaimer, style: muted(AppTextSizes.caption)),
          ),
        ],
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

  Widget _aiSummaryCard() {
    final summary = _aiSummary;
    final sources =
        summary?.sourceInsightIds
            .map(_insightById)
            .whereType<InsightItem>()
            .toList() ??
        const <InsightItem>[];
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'PREMIUM AI BRIEF',
            style: GoogleFonts.dmSans(
              fontSize: AppTextSizes.small,
              fontWeight: FontWeight.w700,
              letterSpacing: .8,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            summary?.headline ?? 'Your Weekly AI Brief',
            style: textStyle(
              AppTextSizes.title,
              weight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            summary?.summary ??
                (_isPaid
                    ? _canGenerateAiBrief
                          ? 'Your included brief connects and prioritizes your most important financial insights. Manual generation or refresh uses shared AI credits.'
                          : 'Your Weekly AI Brief appears after at least two different financial insights are available.'
                    : 'Premium connects and prioritizes advanced financial insights in one personalized weekly brief.'),
            style: muted(AppTextSizes.label),
          ),
          if (summary != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Based on ${summary.sourceInsightIds.length} financial insights',
                  style: muted(AppTextSizes.small),
                ),
                ...sources.map(
                  (insight) => ActionChip(
                    label: Text(_typeLabel(insight.type)),
                    onPressed: () => _focusInsight(insight.id),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ...summary.actions.map(
              (action) => Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text('• $action', style: muted(AppTextSizes.small)),
              ),
            ),
          ],
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _aiSummaryLoading || (_isPaid && !_canGenerateAiBrief)
                ? null
                : _generateAiSummary,
            child: Text(
              _aiSummaryLoading
                  ? 'Preparing…'
                  : !_isPaid
                  ? 'View Premium'
                  : !_canGenerateAiBrief
                  ? 'Needs 2 insights'
                  : summary == null
                  ? 'Generate brief · uses AI credits'
                  : 'Refresh brief · uses AI credits',
            ),
          ),
        ],
      ),
    );
  }

  Widget _coachHero() {
    final summary = _summary;
    final score = _health?.score;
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
    if (_coachText?.isNotEmpty == true) body = _coachText!;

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
            color: AppColors.shadowSubtle,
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
                    fontSize: AppTextSizes.small,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: AppColors.primaryStrong,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                headline,
                style: GoogleFonts.dmSans(
                  fontSize: compact
                      ? AppTextSizes.headline
                      : AppTextSizes.display,
                  height: 1.12,
                  letterSpacing: -0.7,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                body,
                style: GoogleFonts.dmSans(
                  fontSize: AppTextSizes.label,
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
                                fontSize: AppTextSizes.small,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.7,
                                color: AppColors.warningInk,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              focus!.action!,
                              style: GoogleFonts.dmSans(
                                fontSize: AppTextSizes.small,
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
            label: _health?.label,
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
            style: textStyle(
              AppTextSizes.bodyLarge,
              weight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
        ),
        Text(subtitle, style: muted(AppTextSizes.small)),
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
              value: '$_activeBudgetCount',
              detail: atRisk == 0
                  ? 'All tracked budgets look safe'
                  : '$atRisk need attention',
              color: atRisk == 0 ? AppColors.successInk : AppColors.warningInk,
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
                  for (final driver in _health!.drivers)
                    _HealthDriver(driver: driver),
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
                      style: textStyle(
                        AppTextSizes.bodyLarge,
                        weight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    if (isRange) ...[
                      const SizedBox(height: 5),
                      Text(
                        'Compared with the preceding period of equal length. Choose a month for monthly forecasts.',
                        style: muted(AppTextSizes.small),
                      ),
                    ],
                    const SizedBox(height: 5),
                    Text(
                      'Signals are ranked by urgency, with a practical next step for each.',
                      style: muted(AppTextSizes.small),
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
                    style: textStyle(
                      AppTextSizes.small,
                      weight: FontWeight.w600,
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
                Text(
                  'Reviewing this period…',
                  style: muted(AppTextSizes.label),
                ),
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
                  child: KeyedSubtree(
                    key: _insightKeys.putIfAbsent(insight.id, GlobalKey.new),
                    child: _InsightCard(
                      insight: insight,
                      busy: _busyInsights.contains(insight.id),
                      onRead: () => _markRead(insight),
                      onDismiss: () => _dismiss(insight),
                      onUpgrade: _upgrade,
                      onExplain: () => _explain(insight),
                      aiExplanation: _aiExplanations[insight.id],
                    ),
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
              style: textStyle(AppTextSizes.small, color: AppColors.dangerInk),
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
                style: muted(AppTextSizes.small),
              ),
      ),
    );
  }
}

class _CoachScore extends StatelessWidget {
  final double? score;
  final String? label;
  final double? balance;
  final double savingsRate;
  final double? spendingRate;
  final bool loading;

  const _CoachScore({
    required this.score,
    required this.label,
    required this.balance,
    required this.savingsRate,
    required this.spendingRate,
    required this.loading,
  });

  @override
  Widget build(BuildContext context) {
    final value = score ?? 0;
    final hasScore = score != null;
    final scoreColor = !hasScore
        ? AppColors.muted
        : value >= 75
        ? AppColors.successInk
        : value >= 50
        ? AppColors.warningInk
        : AppColors.dangerInk;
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
                  loading
                      ? '…'
                      : hasScore
                      ? value.toStringAsFixed(0)
                      : '—',
                  style: textStyle(
                    AppTextSizes.headline,
                    weight: FontWeight.w700,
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
                  hasScore
                      ? 'Financial health'
                      : (label?.isNotEmpty == true
                            ? label!
                            : 'Score unavailable'),
                  style: textStyle(
                    AppTextSizes.small,
                    weight: FontWeight.w600,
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
          style: textStyle(AppTextSizes.small, color: AppColors.muted),
        ),
      ),
      Text(
        value,
        style: textStyle(
          AppTextSizes.small,
          weight: FontWeight.w600,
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
          style: muted(AppTextSizes.small),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 20,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(_value, style: _valueStyle(AppTextSizes.bodyLarge)),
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
                  style: textStyle(AppTextSizes.small, color: AppColors.muted),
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
        Text(metric.label, style: muted(AppTextSizes.small)),
        const SizedBox(height: 4),
        Text(
          _value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _valueStyle(AppTextSizes.title),
        ),
        if (!loading && change != null) ...[
          const SizedBox(height: 3),
          Text(
            '${formatSignedPercent(change)} vs previous period',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textStyle(AppTextSizes.small, color: AppColors.muted),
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
    return textStyle(size, weight: FontWeight.w700, color: AppColors.ink);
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
                    style: textStyle(
                      AppTextSizes.label,
                      weight: FontWeight.w600,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: muted(AppTextSizes.small),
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
                  style: textStyle(
                    AppTextSizes.caption,
                    weight: FontWeight.w600,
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
                  style: textStyle(
                    AppTextSizes.caption,
                    color: AppColors.bodyText,
                  ),
                ),
              ),
              Text(
                formatCurrency(category.amount),
                style: textStyle(
                  AppTextSizes.caption,
                  weight: FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(width: 7),
              SizedBox(
                width: 32,
                child: Text(
                  '${share.toStringAsFixed(0)}%',
                  textAlign: TextAlign.end,
                  style: muted(AppTextSizes.small),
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
          style: textStyle(
            AppTextSizes.headlineLarge,
            weight: FontWeight.w700,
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
                style: textStyle(
                  AppTextSizes.caption,
                  weight: FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: muted(AppTextSizes.small),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _HealthDriver extends StatelessWidget {
  final HealthDriver driver;

  const _HealthDriver({required this.driver});

  @override
  Widget build(BuildContext context) {
    final amount = driver.points ?? 0;
    final max = driver.max;
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        children: [
          SizedBox(
            width: 92,
            child: Text(
              driver.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: muted(AppTextSizes.small),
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
              driver.excluded
                  ? '—'
                  : '${amount.toStringAsFixed(0)}/${max.toStringAsFixed(0)}',
              textAlign: TextAlign.end,
              style: muted(AppTextSizes.small),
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
    child: Text(
      label,
      textAlign: TextAlign.center,
      style: muted(AppTextSizes.caption),
    ),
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
          style: textStyle(
            AppTextSizes.caption,
            weight: FontWeight.w600,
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
  final VoidCallback onExplain;
  final AiInsightNarrative? aiExplanation;

  const _InsightCard({
    required this.insight,
    required this.busy,
    required this.onRead,
    required this.onDismiss,
    required this.onUpgrade,
    required this.onExplain,
    required this.aiExplanation,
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
                              fontSize: AppTextSizes.small,
                              fontWeight: FontWeight.w600,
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
                                'ADVANCED',
                                style: GoogleFonts.dmSans(
                                  fontSize: AppTextSizes.small,
                                  fontWeight: FontWeight.w700,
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
                          fontSize: AppTextSizes.bodyLarge,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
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
                fontSize: AppTextSizes.label,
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
                        Text(metric.label, style: muted(AppTextSizes.small)),
                        const SizedBox(height: 3),
                        Text(
                          _formatMetric(metric),
                          style: textStyle(
                            AppTextSizes.small,
                            weight: FontWeight.w600,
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
                                    ? 'Unlock Advanced Insights'
                                    : 'Unlock the full analysis',
                                style: textStyle(
                                  AppTextSizes.small,
                                  weight: FontWeight.w600,
                                  color: AppColors.primaryStrong,
                                ),
                              ),
                              if (!insight.access.locked &&
                                  insight.action?.isNotEmpty == true) ...[
                                const SizedBox(height: 2),
                                Text(
                                  insight.action!,
                                  style: muted(AppTextSizes.small),
                                ),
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
                        fontSize: AppTextSizes.small,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      insight.action!,
                      style: GoogleFonts.dmSans(
                        fontSize: AppTextSizes.small,
                        height: 1.4,
                        color: AppColors.primaryStrong,
                      ),
                    ),
                  ],
                ),
              ),
            if (aiExplanation != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: AppRadii.card,
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: .22),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      aiExplanation!.headline,
                      style: textStyle(
                        AppTextSizes.label,
                        weight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      aiExplanation!.summary,
                      style: muted(AppTextSizes.small),
                    ),
                    const SizedBox(height: 5),
                    ...aiExplanation!.actions.map(
                      (action) =>
                          Text('• $action', style: muted(AppTextSizes.small)),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      aiExplanation!.disclaimer,
                      style: muted(AppTextSizes.caption),
                    ),
                  ],
                ),
              ),
            ],
            if (!insight.access.locked) ...[
              const SizedBox(height: 13),
              Container(
                padding: const EdgeInsets.only(top: 10),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: AppColors.line)),
                ),
                child: Row(
                  children: [
                    TextButton(
                      onPressed: busy ? null : onExplain,
                      child: const Text('Explain with AI · uses credits'),
                    ),
                    const SizedBox(width: 8),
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
                      Text('Read', style: muted(AppTextSizes.small))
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
              SizedBox(
                width: 58,
                child: Text(item.label, style: muted(AppTextSizes.small)),
              ),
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
                  style: textStyle(
                    AppTextSizes.small,
                    weight: FontWeight.w600,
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
          fontSize: AppTextSizes.small,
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

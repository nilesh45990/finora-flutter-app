import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../utils/haptics.dart';
import '../constants/branding.dart';
import '../services/auth_api.dart';
import '../services/dashboard_api.dart';
import '../state/period.dart';
import '../offline/offline_store.dart';
import '../theme/app_colors.dart';
import '../widgets/loading_skeleton.dart';
import '../widgets/app_detail_dialog.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';
import '../widgets/home_dashboard.dart';
import 'transaction_view_sheet.dart';

/// Port of finora-web/src/pages/Dashboard.tsx (+ Dashboard.css).
///
/// Account existence gates the page (empty / error / ready), then summary,
/// recent transactions, categories, insights, bills,
/// budgets, goals and health load in parallel. Styling mirrors the web
/// design tokens (card, topbar, KPI, activity, category, insights).

enum _DashboardStatus { loading, ready, empty, error }

const List<({String value, String label})> _overviewPeriods = [
  (value: 'this_month', label: 'This Month'),
  (value: 'last_3_months', label: 'Last 3 Months'),
  (value: 'last_6_months', label: 'Last 6 Months'),
  (value: 'this_year', label: 'This Year'),
];

// Savings-rate bands (% of income kept) used for the dashboard caption.
const double _thinSavingsRateLimit = 10;
const double _healthySavingsRateLimit = 20;

const int _dashboardGoalPreviewCount = 3;

const Map<String, IconData> _healthDriverIcons = {
  'savings_rate': Icons.savings_outlined,
  'emergency_cushion': Icons.shield_outlined,
  'budget_adherence': Icons.account_balance_wallet_outlined,
  'debt_load': Icons.credit_card_outlined,
  'consistency': Icons.event_available_outlined,
};

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  _DashboardStatus _status = _DashboardStatus.loading;
  String? _gateError;
  String? _summaryError;
  String? _categoriesError;
  String? _insightsError;
  String? _billsError;
  String? _billsSummaryError;
  String? _budgetsError;
  String? _goalsError;

  DashboardSummary? _summary;
  CategoryData? _categories;
  List<InsightItem> _insights = const [];
  List<TxnItem> _recentTxns = const [];
  List<RecurringPaymentItem>? _bills;
  UpcomingPaymentsSummary? _billsSummary;
  List<BudgetRow> _budgets = const [];
  List<GoalRow> _goals = const [];
  HealthScore? _health;
  bool _hasAccounts = false;
  bool _hasTransactions = false;

  bool _budgetsLoading = true;
  bool _goalsLoading = true;
  bool _healthLoading = true;

  String _overviewPeriod = 'this_month';
  ExpenseOverview? _overview;
  String? _overviewError;
  bool _overviewLoading = false;

  /// Period key this state was loaded for (mirrors dashboardDataPeriodKey).
  String? _loadedPeriodKey;

  bool _alive = true;

  int _loadGeneration = 0;

  void _onOfflineRefreshed() {
    if (mounted) _load(quiet: _status == _DashboardStatus.ready);
  }

  @override
  void initState() {
    super.initState();
    offlineStore.refreshed.addListener(_onOfflineRefreshed);
    periodStore.addListener(_onPeriodChanged);
    _load();
  }

  @override
  void dispose() {
    _alive = false;
    periodStore.removeListener(_onPeriodChanged);
    offlineStore.refreshed.removeListener(_onOfflineRefreshed);
    super.dispose();
  }

  void _onPeriodChanged() {
    if (!_alive || periodStore.value.key == _loadedPeriodKey) return;
    _load();
  }

  /// Set [quiet] to keep the current figures visible until new ones arrive.
  Future<void> _load({bool quiet = false}) async {
    final period = periodStore.value;
    final generation = ++_loadGeneration;
    // Ignore results from an earlier load or a different period.
    bool superseded() =>
        !_alive ||
        generation != _loadGeneration ||
        periodStore.value.key != period.key;
    // A load of a new period always clears the previous period's figures.
    final reset = !quiet || _loadedPeriodKey != period.key;
    // Reset everything like the web effect does on period change.
    if (reset) {
      setState(() {
        _status = _DashboardStatus.loading;
        _gateError = null;
        _summary = null;
        _summaryError = null;
        _categories = null;
        _categoriesError = null;
        _insights = const [];
        _insightsError = null;
        _recentTxns = const [];
        _hasAccounts = false;
        _hasTransactions = false;
        _bills = null;
        _billsSummary = null;
        _billsError = null;
        _billsSummaryError = null;
        _budgets = const [];
        _budgetsError = null;
        _budgetsLoading = true;
        _goals = const [];
        _goalsLoading = true;
        _goalsError = null;
        _health = null;
        _healthLoading = true;
        _overview = null;
        _overviewError = null;
        _overviewLoading = false;
        _loadedPeriodKey = null;
      });
    }
    try {
      final gateResults = await Future.wait([
        fetchRecentTransactions(period: period),
        fetchAccounts(),
      ]);
      if (superseded()) return;
      final recent =
          gateResults[0] as ({List<TxnItem> items, int total, bool hasMore});
      final accounts = gateResults[1] as List<AccountOption>;
      final hasTxns = recent.total > 0 || recent.items.isNotEmpty;
      setState(() {
        _recentTxns = recent.items;
        _hasAccounts = accounts.isNotEmpty;
        _hasTransactions = hasTxns;
        _status = accounts.isEmpty
            ? _DashboardStatus.empty
            : _DashboardStatus.ready;
      });
      if (accounts.isEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_alive && mounted) {
            Navigator.of(context).pushReplacementNamed('/onboarding');
          }
        });
        return;
      }

      // Each section resolves independently like web: a failing card
      // must not wipe out the sections that succeeded.
      Future<Object?> capture(Future<Object?> future) async {
        try {
          return await future;
        } catch (err) {
          return err;
        }
      }

      String messageOf(Object err) =>
          err is ApiException && err.message.isNotEmpty
          ? err.message
          : 'Request failed';

      final results = await Future.wait([
        capture(fetchSummary(period: period)),
        capture(fetchExpenseCategories(period: period)),
        capture(fetchInsights(period: period)),
        capture(fetchUpcomingPayments()),
        capture(fetchUpcomingPaymentsSummary()),
        capture(fetchBudgets(period: period)),
        capture(fetchGoals()),
        capture(fetchHealthScore(period: period)),
      ]);
      if (superseded()) return;
      setState(() {
        _loadedPeriodKey = period.key;
        _summaryError = null;
        _categoriesError = null;
        _insightsError = null;
        _billsError = null;
        _billsSummaryError = null;
        _budgetsError = null;
        _goalsError = null;
        final summary = results[0];
        if (summary is DashboardSummary) {
          _summary = summary;
        } else if (summary != null) {
          _summaryError = messageOf(summary);
        }
        final categories = results[1];
        if (categories is CategoryData) {
          _categories = categories;
        } else if (categories != null) {
          _categoriesError = messageOf(categories);
        }
        final insights = results[2];
        if (insights is List<InsightItem>) {
          _insights = insights;
        } else if (insights != null) {
          _insightsError = messageOf(insights);
        }
        final bills = results[3];
        if (bills is List<RecurringPaymentItem>) {
          _bills = bills;
        } else if (bills != null) {
          _bills = const [];
          _billsError = messageOf(bills);
        }
        final billsSummary = results[4];
        if (billsSummary is UpcomingPaymentsSummary) {
          _billsSummary = billsSummary;
        } else if (billsSummary != null) {
          _billsSummaryError = messageOf(billsSummary);
        }
        final budgets = results[5];
        if (budgets is List<BudgetRow>) {
          _budgets = budgets;
        } else if (budgets != null) {
          _budgetsError = messageOf(budgets);
        }
        _budgetsLoading = false;
        final goals = results[6];
        if (goals is List<GoalRow>) {
          _goals = goals;
        } else if (goals != null) {
          _goalsError = messageOf(goals);
        }
        _goalsLoading = false;
        final health = results[7];
        if (health is HealthScore || health == null) {
          _health = health as HealthScore?;
        }
        _healthLoading = false;
      });
      await _loadOverview(quiet: !reset);
    } on ApiException catch (err) {
      if (superseded()) return;
      // Gate failure (transactions check) -> error gate like web.
      if (_status == _DashboardStatus.loading) {
        setState(() {
          _status = _DashboardStatus.error;
          _gateError = err.message;
          _budgetsLoading = false;
          _goalsLoading = false;
          _healthLoading = false;
        });
      } else {
        setState(() => _summaryError = err.message);
      }
    } catch (err) {
      if (superseded()) return;
      setState(() {
        _status = _DashboardStatus.error;
        _gateError = '$err';
        _budgetsLoading = false;
        _goalsLoading = false;
        _healthLoading = false;
      });
    }
  }

  Future<void> _loadOverview({bool quiet = false}) async {
    if (_status != _DashboardStatus.ready) return;
    final period = periodStore.value;
    final overviewPeriod = _overviewPeriod;
    setState(() {
      if (!quiet) {
        _overview = null;
        _overviewLoading = true;
      }
      _overviewError = null;
    });
    try {
      final data = await fetchExpenseOverview(
        period: period,
        overviewPeriod: overviewPeriod,
      );
      if (!_alive ||
          periodStore.value.key != period.key ||
          overviewPeriod != _overviewPeriod) {
        return;
      }
      setState(() {
        _overview = data;
        _overviewLoading = false;
      });
    } on ApiException catch (err) {
      if (!_alive) return;
      setState(() {
        _overview = null;
        _overviewError = err.message;
        _overviewLoading = false;
      });
    }
  }

  // -- derived -------------------------------------------------------------

  String get _previousLabel {
    final period = periodStore.value;
    if (period.mode == PeriodMode.range) return 'previous period';
    final label = previousMonthLabel(period.month);
    return label.isEmpty ? 'last month' : label;
  }

  bool get _isRange => periodStore.value.mode == PeriodMode.range;

  double get _totalIncome => _summary?.totalIncome.value ?? 0;
  double get _totalExpenses => _summary?.totalExpenses.value ?? 0;
  double get _netSavings =>
      _summary?.totalSavings.value ?? (_totalIncome - _totalExpenses);

  double? get _healthValue => _health?.score;

  String get _healthLabel {
    final label = _health?.label ?? '';
    return label.isEmpty ? 'Score unavailable' : label;
  }

  String _savingsRateCaption(double rate) {
    if (rate < 0) return 'Spending exceeded income';
    if (rate < _thinSavingsRateLimit) return 'Thin savings cushion';
    if (rate < _healthySavingsRateLimit) return 'Healthy savings rate';
    return 'Strong savings rate';
  }

  Future<void> _goPlaceholder(String id, String label) async {
    if (id == 'transactions/add' || id == 'transactions/transfer') {
      final saved = await Navigator.of(context).pushNamed(
        '/transaction-add',
        arguments: id == 'transactions/transfer' ? 'transfer' : 'expense',
      );
      if (saved == true && mounted) await _load();
      return;
    }
    if (id == 'transactions') {
      Navigator.of(context).pushNamed('/transactions');
      return;
    }
    if (id == 'goals') {
      Navigator.of(context).pushNamed('/goals');
      return;
    }
    if (id == 'goals/add' || id == 'budget/add') {
      final saved = await Navigator.of(context)
          .pushNamed(id == 'goals/add' ? '/goal-add' : '/budget-add');
      if (saved == true && mounted) await _load();
      return;
    }
    if (id == 'accounts') {
      await Navigator.of(context).pushNamed('/accounts');
      if (mounted) await _load();
      return;
    }
    if (id == 'liabilities') {
      Navigator.of(context).pushNamed('/liabilities');
      return;
    }
    if (id == 'budget') {
      Navigator.of(context).pushNamed('/budget');
      return;
    }
    if (id == 'recurring-payments') {
      Navigator.of(context).pushNamed('/recurring-payments');
      return;
    }
    if (id == 'insights') {
      Navigator.of(context).pushNamed('/insights');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ShellPlaceholder(title: label, selectedId: id),
      ),
    );
  }

  void _showHealthDetails() {
    final drivers = _health?.drivers ?? const <HealthDriver>[];

    final score = _healthValue;
    final scoreColor = score == null
        ? AppColors.muted
        : score >= 75
        ? AppColors.successInk
        : score >= 50
        ? AppColors.warningInk
        : AppColors.dangerInk;

    showAppDetailDialog<void>(
      context: context,
      builder: (context) => AppDetailDialog(
        eyebrow: 'Financial health',
        title: 'Your money, at a glance',
        summary: Row(
          children: [
            Container(
              width: 104,
              height: 104,
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.card,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: .12),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox.expand(
                    child: CircularProgressIndicator(
                      value: score == null ? 0 : score / 100,
                      strokeWidth: 7,
                      strokeCap: StrokeCap.round,
                      color: scoreColor,
                      backgroundColor: AppColors.trackBackground,
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        score == null ? '—' : '${score.round()}',
                        style: GoogleFonts.dmSans(
                          fontSize: AppTextSizes.displayLarge,
                          height: 1,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'OUT OF 100',
                        style: GoogleFonts.dmSans(
                          fontSize: AppTextSizes.small,
                          fontWeight: FontWeight.w600,
                          letterSpacing: .6,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _healthLoading ? 'Calculating your score…' : _healthLabel,
                    style: textStyle(
                      AppTextSizes.bodyLarge,
                      weight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    'A combined view of your savings rate, emergency cushion, budgets, debt load, and consistency.',
                    style: GoogleFonts.dmSans(
                      fontSize: AppTextSizes.small,
                      height: 1.45,
                      color: AppColors.bodyText,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: .08),
                      borderRadius: AppRadii.card,
                    ),
                    child: Text(
                      'Selected period',
                      style: textStyle(
                        AppTextSizes.small,
                        weight: FontWeight.w600,
                        color: AppColors.primaryStrong,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'What shapes your score',
              style: textStyle(
                AppTextSizes.bodyLarge,
                weight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Each driver contributes a different number of points.',
              style: textStyle(AppTextSizes.small, color: AppColors.muted),
            ),
            const SizedBox(height: 14),
            for (final driver in drivers) ...[
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: AppColors.statBackground,
                  borderRadius: AppRadii.card,
                  border: Border.all(color: AppColors.line),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: AppColors.primarySoft,
                            borderRadius: AppRadii.control,
                          ),
                          child: Icon(
                            _healthDriverIcons[driver.key] ??
                                Icons.insights_outlined,
                            size: 18,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                driver.name,
                                style: textStyle(
                                  AppTextSizes.small,
                                  weight: FontWeight.w600,
                                  color: AppColors.ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                driver.description,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.dmSans(
                                  fontSize: AppTextSizes.small,
                                  height: 1.35,
                                  color: AppColors.muted,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                driver.basis,
                                style: GoogleFonts.dmSans(
                                  fontSize: AppTextSizes.small,
                                  height: 1.35,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.bodyText,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: AppRadii.compact,
                            border: Border.all(color: AppColors.line),
                          ),
                          child: RichText(
                            text: TextSpan(
                              style: textStyle(
                                AppTextSizes.small,
                                weight: FontWeight.w700,
                                color: AppColors.ink,
                              ),
                              children: [
                                TextSpan(
                                  text: driver.points == null
                                      ? 'Not included'
                                      : driver.points!.toStringAsFixed(1),
                                ),
                                if (driver.points != null)
                                  TextSpan(
                                    text: ' / ${driver.max.round()}',
                                    style: textStyle(
                                      AppTextSizes.small,
                                      weight: FontWeight.w600,
                                      color: AppColors.muted,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 11),
                    ProgressTrack(
                      fraction: driver.points == null || driver.max <= 0
                          ? 0
                          : (driver.points! / driver.max),
                      fill: AppColors.primary,
                      height: 6,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 9),
            ],
            const SizedBox(height: 5),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: AppColors.primarySoft.withValues(alpha: .55),
                borderRadius: AppRadii.card,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 17,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Drivers without enough data are left out and their weight is shared across the others. The score needs income recorded for the period.',
                      style: GoogleFonts.dmSans(
                        fontSize: AppTextSizes.small,
                        height: 1.45,
                        color: AppColors.bodyText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Center(
              child: Text(
                'A financial wellness indicator — not a credit score.',
                style: textStyle(AppTextSizes.small, color: AppColors.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // -- build ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: 'Dashboard',
      sub: 'Your money at a glance',
      selectedId: 'dashboard',
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_status == _DashboardStatus.loading) {
      return LoadingSkeleton.dashboard();
    }

    if (_status == _DashboardStatus.empty) {
      return FinCard(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        child: DashboardEmpty(
          icon: Icons.bar_chart_outlined,
          title: 'Let’s set up your financial overview',
          description: 'Start by adding your main bank, cash, or wallet account and its current balance. Then record your first income or expense. Loans, budgets, and goals can be added whenever you are ready.',
          actionLabel: 'Add your first account',
          onAction: () => _goPlaceholder('accounts', 'Accounts'),
          secondaryActionLabel: 'I already added an account',
          onSecondaryAction: () =>
              _goPlaceholder('transactions/add', 'Add Transaction'),
        ),
      );
    }

    if (_status == _DashboardStatus.error) {
      return FinCard(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        child: DashboardEmpty(
          icon: Icons.show_chart,
          title: "We couldn't prepare your dashboard",
          description: _gateError ?? 'Transaction activity could not be checked. Please try again in a moment.',
          actionLabel: 'Try again',
          onAction: _load,
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth <= 640) return _mobileDashboard();
        return _desktopDashboard();
      },
    );
  }

  Widget _desktopDashboard() {
    final setupChecklist = _setupChecklist();
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_summaryError != null)
            Container(
              margin: const EdgeInsets.only(bottom: 16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: AppRadii.card,
                border: Border.all(
                  color: AppColors.danger.withValues(alpha: 0.25),
                ),
              ),
              child: Text(
                'Dashboard summary unavailable: $_summaryError',
                style: textStyle(
                  AppTextSizes.label,
                  color: AppColors.dangerInk,
                ),
              ),
            ),
          if (setupChecklist != null) ...[
            setupChecklist,
            const SizedBox(height: 16),
          ],
          _kpiGrid(),
          const SizedBox(height: 16),
          ResponsiveGrid(
            minItemWidth: 300,
            children: [
              _incomeVsExpensesCard(),
              _topInsightsCard(),
              _recentActivityCard(),
            ],
          ),
          const SizedBox(height: 16),
          ResponsiveGrid(
            minItemWidth: 320,
            children: [_categoryCard(), _goalsCard(), _budgetsCard()],
          ),
          const SizedBox(height: 16),
          ResponsiveGrid(
            minItemWidth: 300,
            maxColumns: 2,
            children: [
              _netWorthCard(),
              _focusCard(),
              _billsCard(),
              _quickActionsCard(),
            ],
          ),
        ],
      ),
    );
  }

  Widget _mobileDashboard() => HomeDashboard(
    summary: _summary,
    categories: _categories,
    insights: _insights,
    transactions: _recentTxns,
    budgets: _budgets,
    goals: _goals,
    upcomingPayments: _billsSummary,
    overview: _overview,
    healthScore: _healthValue,
    healthLabel: _healthLabel,
    healthLoading: _healthLoading,
    insightsLoading: _loadedPeriodKey == null,
    budgetsLoading: _budgetsLoading,
    goalsLoading: _goalsLoading,
    overviewLoading: _overviewLoading,
    summaryError: _summaryError,
    categoriesError: _categoriesError,
    insightsError: _insightsError,
    budgetsError: _budgetsError,
    goalsError: _goalsError,
    upcomingPaymentsError: _billsSummaryError,
    overviewError: _overviewError,
    setupChecklist: _setupChecklist(),
    onRefresh: _load,
    onHealth: _showHealthDetails,
    onNavigate: _goPlaceholder,
    onTransaction: _openTransaction,
  );

  Widget? _setupChecklist() {
    if (_budgetsLoading ||
        _goalsLoading ||
        (_budgets.isNotEmpty && _goals.isNotEmpty)) {
      return null;
    }
    final steps = [
      (
        title: 'Add your main account',
        detail: _hasAccounts ? 'Complete' : 'Start here',
        complete: _hasAccounts,
        id: 'accounts',
        pageTitle: 'Accounts',
      ),
      (
        title: 'Record income or an expense',
        detail: _hasTransactions
            ? 'Complete'
            : 'Build your first cash-flow view',
        complete: _hasTransactions,
        id: 'transactions',
        pageTitle: 'Transactions',
      ),
      (
        title: 'Create a budget',
        detail: 'Optional · set a comfortable spending target',
        complete: _budgets.isNotEmpty,
        id: 'budget/add',
        pageTitle: 'Add Budget',
      ),
      (
        title: 'Create a savings goal',
        detail: 'Optional · track something you want to achieve',
        complete: _goals.isNotEmpty,
        id: 'goals/add',
        pageTitle: 'Add Goal',
      ),
    ];
    final completed = steps.where((step) => step.complete).length;

    return FinCard(
      padding: const EdgeInsets.all(18),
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
                      'GETTING STARTED',
                      style: GoogleFonts.dmSans(
                        fontSize: AppTextSizes.small,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                        letterSpacing: .8,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Finish setting up your financial view',
                      style: ink(AppTextSizes.title, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'The essentials are ready. Add the optional planning tools whenever they are useful.',
                      style: GoogleFonts.dmSans(
                        fontSize: AppTextSizes.small,
                        height: 1.45,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Semantics(
                label: '$completed of ${steps.length} setup steps complete',
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$completed/${steps.length}',
                    style: textStyle(
                      AppTextSizes.small,
                      weight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          for (final step in steps) ...[
            Semantics(
              button: true,
              label:
                  '${step.title}. ${step.complete ? 'Complete' : step.detail}',
              child: Material(
                color: AppColors.pageBackground,
                borderRadius: AppRadii.card,
                child: InkWell(
                  onTap: () => _goPlaceholder(step.id, step.pageTitle),
                  borderRadius: AppRadii.card,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 56),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            step.complete
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            size: 23,
                            color: step.complete
                                ? AppColors.success
                                : AppColors.primary,
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  step.title,
                                  style: ink(
                                    AppTextSizes.label,
                                    weight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  step.complete ? 'Complete' : step.detail,
                                  style: textStyle(
                                    AppTextSizes.small,
                                    color: AppColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: AppColors.muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (step != steps.last) const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }

  // -- KPI row ---------------------------------------------------------------

  Color _deltaColor(double? delta) {
    if (delta == null || delta.isNaN) return AppColors.muted;
    if (delta < 0) return AppColors.dangerInk;
    return AppColors.successInk;
  }

  Widget _kpiGrid() {
    final hasIncome =
        (_summary?.totalIncome.value ?? 0) != 0 ||
        (_summary?.totalIncome.previousValue ?? 0) != 0;
    final hasExpenses =
        (_summary?.totalExpenses.value ?? 0) != 0 ||
        (_summary?.totalExpenses.previousValue ?? 0) != 0;
    final hasCashFlow = hasIncome || hasExpenses;
    final hasLiabilities =
        (_summary?.totalLiabilities.value ?? 0) != 0 ||
        (_summary?.totalLiabilities.previousValue ?? 0) != 0;
    final savingsRate = _summary?.savingsRate.value;

    return ResponsiveGrid(
      minItemWidth: 190,
      children: [
        FinCard(
          padding: const EdgeInsets.all(16),
          child: _kpiBody(
            label: 'Total Income',
            empty: _summary != null && !hasIncome,
            emptyIcon: Icons.account_balance_wallet_outlined,
            emptyTitle: 'No income yet',
            emptyDesc: 'Record income to start tracking cash flow.',
            value: _summary == null ? '—' : formatCurrency(_totalIncome),
            delta: _summary == null
                ? 'Loading summary…'
                : formatChangeLabel(
                    _summary?.totalIncome.changePercent,
                    'vs $_previousLabel',
                  ),
            deltaColor: _deltaColor(_summary?.totalIncome.changePercent),
            spark: Sparkline(
              values: _summary == null
                  ? const []
                  : [
                      _summary!.totalIncome.previousValue,
                      _summary!.totalIncome.value,
                    ],
              tone: 'green',
            ),
          ),
        ),
        FinCard(
          padding: const EdgeInsets.all(16),
          child: _kpiBody(
            label: 'Total Expenses',
            empty: _summary != null && !hasExpenses,
            emptyIcon: Icons.receipt_long_outlined,
            emptyTitle: 'No expenses yet',
            emptyDesc: 'Add an expense to see your spending here.',
            value: _summary == null ? '—' : formatCurrency(_totalExpenses),
            delta: _summary == null
                ? 'Loading summary…'
                : formatChangeLabel(
                    _summary?.totalExpenses.changePercent,
                    'vs $_previousLabel',
                  ),
            deltaColor: _deltaColor(
              (_summary?.totalExpenses.changePercent ?? 0) > 0 ? -1 : 1,
            ),
            spark: Sparkline(
              values: _summary == null
                  ? const []
                  : [
                      _summary!.totalExpenses.previousValue,
                      _summary!.totalExpenses.value,
                    ],
              tone: 'red',
            ),
          ),
        ),
        FinCard(
          padding: const EdgeInsets.all(16),
          child: _kpiBody(
            label: 'Net Savings',
            empty: _summary != null && !hasCashFlow,
            emptyIcon: Icons.bar_chart_outlined,
            emptyTitle: 'Savings will appear here',
            emptyDesc: 'Add income and expenses to calculate savings.',
            value: _summary == null ? '—' : formatCurrency(_netSavings),
            delta: _summary == null
                ? 'Loading summary…'
                : formatChangeLabel(
                    _summary?.totalSavings.changePercent,
                    'vs $_previousLabel',
                  ),
            deltaColor: _deltaColor(_summary?.totalSavings.changePercent),
            spark: Sparkline(
              values: _summary == null
                  ? const []
                  : [
                      _summary!.totalSavings.previousValue,
                      _summary!.totalSavings.value,
                    ],
              tone: 'blue',
            ),
          ),
        ),
        FinCard(
          padding: const EdgeInsets.all(16),
          child: _summary != null && !hasCashFlow
              ? DashboardEmpty(
                  compact: true,
                  icon: Icons.show_chart,
                  title: 'No rate to calculate',
                  description:
                      'Your savings rate appears after you add activity.',
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Savings Rate', style: muted(AppTextSizes.small)),
                    const SizedBox(height: 8),
                    Text(
                      _summary == null ? '—' : formatPercent(savingsRate),
                      style: ink(
                        AppTextSizes.headlineLarge,
                        weight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _summary == null
                          ? 'Loading summary…'
                          : _savingsRateCaption(savingsRate ?? 0),
                      style: textStyle(
                        AppTextSizes.small,
                        weight: FontWeight.w600,
                        color: _deltaColor(savingsRate),
                      ),
                    ),
                    const SizedBox(height: 10),
                    ProgressTrack(
                      fraction: ((savingsRate ?? 0).abs() / 100),
                      fill: (savingsRate ?? 0) < 0
                          ? AppColors.danger
                          : AppColors.primary,
                    ),
                  ],
                ),
        ),
        FinCard(
          padding: const EdgeInsets.all(16),
          child: _kpiBody(
            label: 'Credit-card outstanding',
            empty: _summary != null && !hasLiabilities,
            emptyIcon: Icons.credit_card_outlined,
            emptyTitle: 'No card outstanding',
            emptyDesc: 'Credit-card account balances will appear here.',
            emptyActionLabel: 'View accounts',
            onEmptyAction: () => _goPlaceholder('accounts', 'Accounts'),
            value: formatCurrency(_summary?.totalLiabilities.value),
            delta: _summary == null
                ? 'Loading summary…'
                : formatChangeLabel(
                    _summary?.totalLiabilities.changePercent,
                    'vs $_previousLabel',
                  ),
            deltaColor: _deltaColor(
              _summary?.totalLiabilities.changePercent == null
                  ? null
                  : -_summary!.totalLiabilities.changePercent!,
            ),
            spark: Sparkline(
              values: _summary == null
                  ? const []
                  : [
                      _summary!.totalLiabilities.previousValue,
                      _summary!.totalLiabilities.value,
                    ],
              tone: 'red',
            ),
          ),
        ),
        FinCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Financial Health Score', style: muted(AppTextSizes.small)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _healthLoading
                              ? '—'
                              : _healthValue != null
                              ? '${_healthValue!.round()}/100'
                              : '—',
                          style: ink(
                            AppTextSizes.headlineLarge,
                            weight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _healthLoading
                              ? 'Calculating your score…'
                              : _healthLabel,
                          style: textStyle(
                            AppTextSizes.small,
                            weight: FontWeight.w600,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  HealthRing(score: _healthValue),
                ],
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Based on the selected period',
                      style: muted(AppTextSizes.small),
                    ),
                  ),
                  TextButton(
                    onPressed: _showHealthDetails,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: Text(
                      'View breakdown',
                      style: textStyle(
                        AppTextSizes.small,
                        weight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _kpiBody({
    required String label,
    required bool empty,
    required IconData emptyIcon,
    required String emptyTitle,
    required String emptyDesc,
    String emptyActionLabel = 'Add transaction',
    VoidCallback? onEmptyAction,
    required String value,
    required String delta,
    required Color deltaColor,
    required Widget spark,
  }) {
    if (empty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: muted(AppTextSizes.small)),
          DashboardEmpty(
            compact: true,
            icon: emptyIcon,
            title: emptyTitle,
            description: emptyDesc,
            actionLabel: emptyActionLabel,
            onAction:
                onEmptyAction ??
                () => _goPlaceholder('transactions/add', 'Add Transaction'),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: muted(AppTextSizes.small)),
        const SizedBox(height: 8),
        Text(
          value,
          style: ink(AppTextSizes.headlineLarge, weight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          delta,
          style: textStyle(
            AppTextSizes.small,
            weight: FontWeight.w600,
            color: deltaColor,
          ),
        ),
        const SizedBox(height: 6),
        spark,
      ],
    );
  }

  // -- Income vs Expenses ----------------------------------------------------

  Widget _incomeVsExpensesCard() {
    final points = _overview?.points ?? [];
    final hasData = points.any((p) => p.income != 0 || p.expenses != 0);
    final last = points.isNotEmpty ? points.last : null;
    final chartIncome = last?.income ?? 0;
    final chartExpenses = last?.expenses ?? 0;
    final chartSavings = chartIncome - chartExpenses;

    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Income vs Expenses',
                      style: ink(
                        AppTextSizes.bodyLarge,
                        weight: FontWeight.w600,
                      ),
                    ),
                    if (_overview != null &&
                        formatChartRange(
                          _overview!.start,
                          _overview!.end,
                        ).isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          formatChartRange(_overview!.start, _overview!.end),
                          style: muted(AppTextSizes.small),
                        ),
                      ),
                  ],
                ),
              ),
              // In range mode the chart follows the selected date range
              // (mirrors the disabled "Selected date range" option in web).
              if (_isRange)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: AppRadii.compact,
                    border: Border.all(color: AppColors.line),
                  ),
                  child: Text(
                    'Selected date range',
                    style: textStyle(
                      AppTextSizes.small,
                      color: AppColors.bodyText,
                    ),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: AppRadii.compact,
                    border: Border.all(color: AppColors.line),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _overviewPeriod,
                      isDense: true,
                      style: textStyle(
                        AppTextSizes.small,
                        color: AppColors.bodyText,
                      ),
                      items: [
                        for (final p in _overviewPeriods)
                          DropdownMenuItem(
                            value: p.value,
                            child: Text(p.label),
                          ),
                      ],
                      onChanged: (v) {
                        if (v == null || v == _overviewPeriod) return;
                        setState(() => _overviewPeriod = v);
                        _loadOverview();
                      },
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _legendDot(AppColors.success, 'Income'),
              const SizedBox(width: 14),
              _legendDot(AppColors.danger, 'Expenses'),
            ],
          ),
          const SizedBox(height: 8),
          if (_overviewLoading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text('Updating chart…', style: muted(AppTextSizes.label)),
            )
          else if (_overviewError != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(_overviewError!, style: muted(AppTextSizes.label)),
            )
          else if (_overview != null && hasData) ...[
            ExpenseChart(points: points, monthly: _overview!.isMonthly),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _chartTotalBox(
                    'Income',
                    chartIncome,
                    'green',
                    'Received in this range',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _chartTotalBox(
                    'Expenses',
                    chartExpenses,
                    'red',
                    'Higher = more pressure',
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _chartTotalBox(
                    'Net Savings',
                    chartSavings,
                    'blue',
                    'Income minus expenses',
                  ),
                ),
              ],
            ),
          ] else if (_overview != null)
            DashboardEmpty(
              icon: Icons.bar_chart_outlined,
              title: 'No cash flow to chart',
              description: 'Add income or expenses for this period to see how they compare.',
              actionLabel: 'Add transaction',
              onAction: () =>
                  _goPlaceholder('transactions/add', 'Add Transaction'),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text('Loading…', style: muted(AppTextSizes.label)),
            ),
        ],
      ),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        const SizedBox(width: 6),
        Text(label, style: muted(AppTextSizes.small)),
      ],
    );
  }

  Widget _chartTotalBox(
    String label,
    double value,
    String tone,
    String caption,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: muted(AppTextSizes.small)),
          const SizedBox(height: 4),
          Text(
            formatCurrency(value),
            style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w700),
          ),
          const SizedBox(height: 2),
          Text(
            caption,
            style: textStyle(
              AppTextSizes.small,
              weight: FontWeight.w600,
              color: toneColor(tone),
            ),
          ),
        ],
      ),
    );
  }

  // -- Top insights ----------------------------------------------------------

  Widget _topInsightsCard() {
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitleRow(
            title: 'Top Insights',
            subtitle: 'Prioritized for the selected period',
            linkLabel: _insights.isNotEmpty ? 'View all' : null,
            onLink: () => _goPlaceholder('insights', 'Insights'),
          ),
          if (_insightsError != null && _insights.isEmpty)
            Text(_insightsError!, style: muted(AppTextSizes.label))
          else if (_insights.isNotEmpty)
            Column(
              children: [
                for (var i = 0; i < _insights.length; i++)
                  _insightItem(_insights[i], i),
              ],
            )
          else if (_insightsError == null && _summary != null)
            DashboardEmpty(
              icon: Icons.lightbulb_outline,
              title: 'No insights yet',
              description:
                  'Keep recording activity and ${Branding.productName} will surface useful patterns.',
              actionLabel: 'Add transaction',
              onAction: () =>
                  _goPlaceholder('transactions/add', 'Add Transaction'),
            )
          else
            Text('Loading insights…', style: muted(AppTextSizes.label)),
        ],
      ),
    );
  }

  Widget _insightItem(InsightItem insight, int index) {
    final color = toneColor(insight.tone);
    final soft = toneSoft(insight.tone);
    final icon = insight.tone == 'red'
        ? Icons.warning_amber_outlined
        : insight.tone == 'green'
        ? Icons.trending_up
        : Icons.lightbulb_outline;
    return Container(
      margin: EdgeInsets.only(bottom: index == _insights.length - 1 ? 0 : 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.line),
        color: soft.withValues(alpha: 0.35),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: AppRadii.control,
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  insight.title,
                  style: ink(AppTextSizes.label, weight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  insight.message,
                  style: GoogleFonts.dmSans(
                    fontSize: AppTextSizes.small,
                    height: 1.5,
                    color: AppColors.bodyText,
                  ),
                ),
                if (insight.action?.isNotEmpty == true) ...[
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: () =>
                        Navigator.of(context)
                            .pushNamed(insightActionRoute(insight)),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: Text(
                      '${insight.action} →',
                      style: textStyle(
                        AppTextSizes.small,
                        weight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // -- Recent activity -------------------------------------------------------

  Widget _recentActivityCard() {
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitleRow(
            title: 'Recent Activity',
            subtitle: 'Your latest money moves',
            linkLabel: _recentTxns.isNotEmpty ? 'View all →' : null,
            onLink: () => _goPlaceholder('transactions', 'Transactions'),
          ),
          if (_recentTxns.isEmpty)
            DashboardEmpty(
              icon: Icons.show_chart,
              title: 'No recent activity',
              description: 'Your latest income, expenses, and transfers will show up here.',
              actionLabel: 'Add transaction',
              onAction: () =>
                  _goPlaceholder('transactions/add', 'Add Transaction'),
            )
          else
            Column(
              children: [
                for (var i = 0; i < _recentTxns.length; i++)
                  _activityRow(_recentTxns[i], i),
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _openTransaction(TxnItem txn) async {
    final action = await showTransactionSheet(context, txn: txn);
    if (!mounted || action == TxnSheetAction.none) return;
    if (action == TxnSheetAction.deleted) {
      AppHaptics.destructive();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Transaction deleted'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => _undoDelete(txn.id),
          ),
        ),
      );
    }
    await _load();
  }

  Future<void> _undoDelete(String id) async {
    try {
      await restoreTransaction(id);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Undo failed: $e')));
    }
    if (mounted) await _load();
  }

  Widget _activityRow(TxnItem txn, int index) {
    final tone = txn.type == 'income'
        ? 'green'
        : txn.type == 'expense'
        ? 'red'
        : 'blue';
    final prefix = txn.type == 'income'
        ? '+'
        : txn.type == 'expense'
        ? '-'
        : '';
    final typeLabel = txn.type == 'income'
        ? 'Income'
        : txn.type == 'expense'
        ? 'Expense'
        : 'Transfer';
    final icon = txn.type == 'transfer'
        ? Icons.swap_horiz
        : txn.type == 'income'
        ? Icons.south_west
        : Icons.north_east;
    return InkWell(
      onTap: () => _openTransaction(txn),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          border: index == 0
              ? null
              : const Border(top: BorderSide(color: AppColors.line)),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: toneSoft(tone),
                borderRadius: AppRadii.card,
              ),
              child: Icon(icon, size: 20, color: toneColor(tone)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    txn.title,
                    overflow: TextOverflow.ellipsis,
                    style: textStyle(
                      AppTextSizes.body,
                      weight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    formatDateTime(txn.date),
                    style: muted(AppTextSizes.small),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '$prefix${formatCurrency(txn.amount)}',
                  style: textStyle(
                    AppTextSizes.body,
                    weight: FontWeight.w600,
                    color: toneColor(tone),
                  ),
                ),
                const SizedBox(height: 3),
                Text(typeLabel, style: muted(AppTextSizes.small)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // -- Category / goals / budgets --------------------------------------------

  Widget _categoryCard() {
    final rows = _categories?.items ?? [];
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitleRow(
            title: 'Spending by category',
            subtitle: 'Your biggest expense areas',
            linkLabel: rows.isNotEmpty ? 'View transactions' : null,
            onLink: () => _goPlaceholder('transactions', 'Transactions'),
          ),
          if (_categories != null && rows.isEmpty)
            DashboardEmpty(
              icon: Icons.bar_chart_outlined,
              title: 'No category spending yet',
              description: 'Add and categorize expenses to understand where your money goes.',
              actionLabel: 'Add expense',
              onAction: () =>
                  _goPlaceholder('transactions/add', 'Add Transaction'),
            )
          else if (_categories != null) ...[
            Center(
              child: CategoryDonut(items: rows, total: _categories!.total),
            ),
            const SizedBox(height: 12),
            if (_categoriesError != null)
              Text(_categoriesError!, style: muted(AppTextSizes.label))
            else
              Column(
                children: [
                  for (final item in rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Icon(
                                categoryIcon(item.icon),
                                size: 16,
                                color: Color(item.colorValue),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  item.name,
                                  overflow: TextOverflow.ellipsis,
                                  style: textStyle(AppTextSizes.small),
                                ),
                              ),
                              Text(
                                formatCurrency(item.amount),
                                style: textStyle(
                                  AppTextSizes.small,
                                  weight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 48,
                                child: Text(
                                  formatPercent(item.percentage),
                                  textAlign: TextAlign.right,
                                  style: muted(AppTextSizes.small),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          ProgressTrack(
                            fraction: item.percentage / 100,
                            fill: Color(item.colorValue),
                            height: 4,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
          ] else
            Text('Loading…', style: muted(AppTextSizes.label)),
        ],
      ),
    );
  }

  Widget _goalsCard() {
    final visibleGoals = _goals.take(_dashboardGoalPreviewCount).toList();
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitleRow(
            title: 'Goals Overview',
            linkLabel: !_goalsLoading && _goals.isNotEmpty ? 'View all' : null,
            onLink: () => _goPlaceholder('goals', 'Goals'),
          ),
          if (_goalsLoading)
            Text('Loading…', style: muted(AppTextSizes.label))
          else if (_goalsError != null)
            Text(_goalsError!, style: muted(AppTextSizes.label))
          else if (_goals.isEmpty)
            DashboardEmpty(
              icon: Icons.emoji_events_outlined,
              title: 'No goals yet',
              description: 'Create a goal and turn your next milestone into a simple plan.',
              actionLabel: 'Create goal',
              onAction: () => _goPlaceholder('goals/add', 'Add Goal'),
            )
          else
            Column(
              children: [
                for (var i = 0; i < visibleGoals.length; i++)
                  _goalRow(visibleGoals[i], i, visibleGoals.length),
              ],
            ),
        ],
      ),
    );
  }

  Widget _goalRow(GoalRow goal, int index, int visibleCount) {
    final color = Color(goal.colorValue ?? 0xFF6C5CE7);
    final priorityBg = goal.priority == 'HIGH'
        ? AppColors.dangerSoft
        : goal.priority == 'LOW'
        ? AppColors.infoSoft
        : AppColors.warningSoft;
    final priorityFg = goal.priority == 'HIGH'
        ? AppColors.dangerInk
        : goal.priority == 'LOW'
        ? AppColors.info
        : AppColors.warningInk;
    return Container(
      margin: EdgeInsets.only(bottom: index == visibleCount - 1 ? 0 : 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: AppRadii.card,
                  color: color.withValues(alpha: 0.09),
                ),
                child: Text(
                  goal.icon ?? '🎯',
                  style: const TextStyle(fontSize: AppTextSizes.bodyLarge),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      goal.name,
                      overflow: TextOverflow.ellipsis,
                      style: ink(AppTextSizes.label, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${formatCurrency(goal.target)}${goal.targetDate?.isNotEmpty == true ? ' · ${formatShortDate(goal.targetDate)}' : ''}',
                      style: muted(AppTextSizes.small),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: priorityBg,
                      borderRadius: AppRadii.compact,
                    ),
                    child: Text(
                      goal.priority.length >= 2
                          ? goal.priority.substring(0, 2)
                          : goal.priority,
                      style: textStyle(
                        AppTextSizes.small,
                        weight: FontWeight.w700,
                        color: priorityFg,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    goal.status.toLowerCase(),
                    style: muted(AppTextSizes.small),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          ProgressTrack(fraction: goal.progress / 100, fill: color),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${formatCurrency(goal.contributed)} contributed',
                style: muted(AppTextSizes.small),
              ),
              Text(
                '${formatPercent(goal.progress)} complete',
                style: muted(AppTextSizes.small),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _budgetsCard() {
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitleRow(
            title: 'Budget Overview',
            linkLabel: !_budgetsLoading && _budgets.isNotEmpty
                ? 'View all'
                : null,
            onLink: () => _goPlaceholder('budget', 'Budget'),
          ),
          // Mirrors the web range-mode note under the budgets title.
          if (_isRange)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Budgets overlapping this range. Spending and limits cover each budget’s full period.',
                style: muted(AppTextSizes.small),
              ),
            ),
          if (_budgetsLoading)
            Text('Loading budgets…', style: muted(AppTextSizes.label))
          else if (_budgetsError != null)
            Text(_budgetsError!, style: muted(AppTextSizes.label))
          else if (_budgets.isNotEmpty)
            Column(
              children: [
                for (var i = 0; i < _budgets.length; i++)
                  _budgetRow(_budgets[i], i),
              ],
            )
          else
            DashboardEmpty(
              icon: Icons.account_balance_wallet_outlined,
              title: 'No budget set',
              description: 'Create a monthly budget to track spending before it gets off course.',
              actionLabel: 'Set a budget',
              onAction: () => _goPlaceholder('budget/add', 'Add Budget'),
            ),
        ],
      ),
    );
  }

  Widget _budgetRow(BudgetRow row, int index) {
    final color = toneColor(row.tone);
    final over = row.progress >= 90;
    return Container(
      margin: EdgeInsets.only(bottom: index == _budgets.length - 1 ? 0 : 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: AppRadii.control,
                  color: toneSoft(row.tone),
                ),
                child: Text(
                  row.icon,
                  style: GoogleFonts.dmSans(
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.name,
                      overflow: TextOverflow.ellipsis,
                      style: ink(AppTextSizes.label, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${formatCurrency(row.used)} of ${formatCurrency(row.limit)}',
                      style: muted(AppTextSizes.small),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatPercent(row.progress),
                    style: GoogleFonts.dmSans(
                      fontWeight: FontWeight.w700,
                      color: over ? AppColors.dangerInk : AppColors.ink,
                    ),
                  ),
                  Text(
                    row.remaining < 0
                        ? '${formatCurrency(row.remaining.abs())} over'
                        : '${formatCurrency(row.remaining)} left',
                    style: row.remaining < 0
                        ? textStyle(
                            AppTextSizes.small,
                            weight: FontWeight.w600,
                            color: AppColors.dangerInk,
                          )
                        : muted(AppTextSizes.small),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          ProgressTrack(
            fraction: row.progress / 100,
            fill: over ? AppColors.danger : color,
          ),
        ],
      ),
    );
  }

  // -- support grid ----------------------------------------------------------

  Widget _netWorthCard() {
    final balance = _summary?.totalBalance.value;
    final hasData =
        (balance ?? 0) != 0 || (_summary?.totalBalance.previousValue ?? 0) != 0;
    return FinCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Available balance trend',
            style: ink(AppTextSizes.body, weight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          if (_summary != null && !hasData)
            DashboardEmpty(
              compact: true,
              icon: Icons.account_balance_wallet_outlined,
              title: 'No balance history yet',
              description: 'Account activity will build your balance trend.',
              actionLabel: 'Add transaction',
              onAction: () =>
                  _goPlaceholder('transactions/add', 'Add Transaction'),
            )
          else ...[
            Text(
              _summary == null ? '—' : formatCurrency(balance),
              style: ink(AppTextSizes.headline, weight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              _summary == null
                  ? 'Loading summary…'
                  : formatChangeLabel(
                      _summary?.totalBalance.changePercent,
                      'vs $_previousLabel',
                    ),
              style: textStyle(
                AppTextSizes.small,
                weight: FontWeight.w600,
                color: _deltaColor(_summary?.totalBalance.changePercent),
              ),
            ),
            const SizedBox(height: 8),
            Sparkline(
              values: _summary == null
                  ? const []
                  : [
                      _summary!.totalBalance.previousValue,
                      _summary!.totalBalance.value,
                    ],
              tone: 'blue',
            ),
          ],
        ],
      ),
    );
  }

  Widget _focusCard() {
    final top = _insights.isNotEmpty ? _insights.first : null;
    return FinCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Your Focus',
            style: ink(AppTextSizes.body, weight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          if (top != null)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    top.title,
                    style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    top.message,
                    style: GoogleFonts.dmSans(
                      fontSize: AppTextSizes.small,
                      height: 1.6,
                      color: AppColors.muted,
                    ),
                  ),
                  const Spacer(),
                  if (top.action?.isNotEmpty == true)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: AppRadii.control,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Suggested next step',
                            style: textStyle(
                              AppTextSizes.small,
                              weight: FontWeight.w600,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(top.action!, style: ink(AppTextSizes.small)),
                        ],
                      ),
                    ),
                ],
              ),
            )
          else
            DashboardEmpty(
              compact: true,
              icon: Icons.lightbulb_outline,
              title: 'No focus yet',
              description:
                  'Add a little activity and ${Branding.productName} will suggest what deserves attention.',
            ),
        ],
      ),
    );
  }

  Widget _billsCard() {
    return FinCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitleRow(
            title: 'Upcoming Payments',
            linkLabel: (_bills?.isNotEmpty == true) ? 'View all' : null,
            onLink: () =>
                _goPlaceholder('recurring-payments', 'Recurring Payments'),
          ),
          if (_billsError != null)
            Text(
              _billsError!,
              style: textStyle(AppTextSizes.label, color: AppColors.dangerInk),
            )
          else if (_bills == null)
            Text('Loading upcoming payments…', style: muted(AppTextSizes.label))
          else if (_bills!.isEmpty)
            DashboardEmpty(
              compact: true,
              icon: Icons.receipt_long_outlined,
              title: 'No upcoming payments',
              description: 'Add a recurring payment to keep due dates and automatic entries in view.',
              actionLabel: 'Add recurring payment',
              onAction: () =>
                  _goPlaceholder('recurring-payments', 'Recurring Payments'),
            )
          else
            Column(
              children: [
                for (final bill in _bills!.take(4))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Icon(
                          bill.paymentKind == 'LOAN_EMI'
                              ? Icons.account_balance_outlined
                              : _billIcon(bill.categoryIcon),
                          size: 20,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                bill.name,
                                overflow: TextOverflow.ellipsis,
                                style: ink(
                                  AppTextSizes.label,
                                  weight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${formatBillDueLabel(bill.daysUntilDue)} · ${formatShortDate(bill.dueDate)} · ${bill.paymentKind == 'LOAN_EMI' ? 'Loan EMI' : bill.category}',
                                overflow: TextOverflow.ellipsis,
                                style: muted(AppTextSizes.small),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatCurrency(bill.amount),
                          style: GoogleFonts.dmSans(
                            fontWeight: FontWeight.w700,
                            color: AppColors.dangerInk,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// Mirrors UpcomingBillIcon: maps the bill category icon name to a
  /// Material icon, defaulting to receipt like web.
  IconData _billIcon(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'budget':
        return Icons.account_balance_wallet_outlined;
      case 'goal':
        return Icons.emoji_events_outlined;
      case 'insight':
        return Icons.lightbulb_outline;
      case 'chart':
        return Icons.bar_chart_outlined;
      case 'activity':
        return Icons.show_chart;
      case 'wallet':
        return Icons.account_balance_wallet_outlined;
      default:
        return Icons.receipt_outlined;
    }
  }

  Widget _quickActionsCard() {
    // Glyphs mirror the web quick actions exactly (＋/🎯/⌁/↔).
    final actions = [
      (
        '＋',
        'Add Transaction',
        'transactions/add',
        'Add Transaction',
        AppColors.successSoft,
        AppColors.success,
      ),
      (
        '🎯',
        'Add Goal',
        'goals/add',
        'Add Goal',
        AppColors.primarySoft,
        AppColors.primary,
      ),
      (
        '⌁',
        'Add Budget',
        'budget/add',
        'Add Budget',
        AppColors.warningSoft,
        AppColors.warning,
      ),
      (
        '↔',
        'Transfer Money',
        'transactions/transfer',
        'Transfer Money',
        AppColors.infoSoft,
        AppColors.info,
      ),
    ];
    return FinCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Quick Actions',
            style: ink(AppTextSizes.body, weight: FontWeight.w600),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.35,
              children: [
                for (final a in actions)
                  InkWell(
                    onTap: () => _goPlaceholder(a.$3, a.$4),
                    borderRadius: AppRadii.card,
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        borderRadius: AppRadii.card,
                        border: Border.all(color: AppColors.line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: a.$5,
                              borderRadius: AppRadii.control,
                            ),
                            child: Text(
                              a.$1,
                              style: textStyle(
                                AppTextSizes.title,
                                weight: FontWeight.w700,
                                color: a.$6,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            a.$2,
                            style: textStyle(
                              AppTextSizes.label,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

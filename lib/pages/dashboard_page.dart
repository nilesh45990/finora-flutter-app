import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/branding.dart';
import '../services/auth_api.dart';
import '../services/dashboard_api.dart';
import '../state/period.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';

/// Port of finora-web/src/pages/Dashboard.tsx (+ Dashboard.css).
///
/// Same data flow as web: recent transactions gate the page
/// (empty / error / ready), then summary, categories, insights, bills,
/// budgets, goals and health load in parallel. Styling mirrors the web
/// design tokens (card, topbar, KPI, activity, category, insights).

enum _DashboardStatus { loading, ready, empty, error }

const List<({String value, String label})> _overviewPeriods = [
  (value: 'this_month', label: 'This Month'),
  (value: 'last_3_months', label: 'Last 3 Months'),
  (value: 'last_6_months', label: 'Last 6 Months'),
  (value: 'this_year', label: 'This Year'),
];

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
  String? _goalsError;

  DashboardSummary? _summary;
  CategoryData? _categories;
  List<InsightItem> _insights = const [];
  List<TxnItem> _recentTxns = const [];
  List<BillItem>? _bills;
  List<BudgetRow> _budgets = const [];
  List<GoalRow> _goals = const [];
  HealthScore? _health;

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
  bool _showBalance = true;

  @override
  void initState() {
    super.initState();
    periodStore.addListener(_onPeriodChanged);
    _load();
  }

  @override
  void dispose() {
    _alive = false;
    periodStore.removeListener(_onPeriodChanged);
    super.dispose();
  }

  void _onPeriodChanged() {
    if (!_alive || periodStore.value.key == _loadedPeriodKey) return;
    _load();
  }

  Future<void> _load() async {
    final period = periodStore.value;
    // Reset everything like the web effect does on period change.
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
      _bills = null;
      _billsError = null;
      _budgets = const [];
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
    try {
      final recent = await fetchRecentTransactions(period: period);
      if (!_alive) return;
      final hasTxns = recent.total > 0 || recent.items.isNotEmpty;
      setState(() {
        _recentTxns = recent.items;
        if (!hasTxns) _status = _DashboardStatus.empty;
      });
      if (!hasTxns) return;
      setState(() => _status = _DashboardStatus.ready);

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
        capture(fetchUpcomingBills()),
        capture(fetchBudgets(period: period)),
        capture(fetchGoals()),
        capture(fetchHealthScore(period: period)),
      ]);
      if (!_alive) return;
      // Ignore stale responses from a superseded period load.
      if (periodStore.value.key != period.key) return;
      setState(() {
        _loadedPeriodKey = period.key;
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
        if (bills is List<BillItem>) {
          _bills = bills;
        } else if (bills != null) {
          _bills = const [];
          _billsError = messageOf(bills);
        }
        final budgets = results[4];
        if (budgets is List<BudgetRow>) {
          _budgets = budgets;
        }
        _budgetsLoading = false;
        final goals = results[5];
        if (goals is List<GoalRow>) {
          _goals = goals;
        } else if (goals != null) {
          _goalsError = messageOf(goals);
        }
        _goalsLoading = false;
        final health = results[6];
        if (health is HealthScore || health == null) {
          _health = health as HealthScore?;
        }
        _healthLoading = false;
      });
      await _loadOverview();
    } on ApiException catch (err) {
      if (!_alive) return;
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
      if (!_alive) return;
      setState(() {
        _status = _DashboardStatus.error;
        _gateError = '$err';
        _budgetsLoading = false;
        _goalsLoading = false;
        _healthLoading = false;
      });
    }
  }

  Future<void> _loadOverview() async {
    if (_status != _DashboardStatus.ready) return;
    final period = periodStore.value;
    setState(() {
      _overview = null;
      _overviewLoading = true;
      _overviewError = null;
    });
    try {
      final data = await fetchExpenseOverview(
        period: period,
        overviewPeriod: _overviewPeriod,
      );
      if (!_alive) return;
      if (periodStore.value.key != period.key) return;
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

  double? get _healthValue {
    final v = _health?.value;
    if (v == null) return null;
    return v.clamp(0, 100).toDouble();
  }

  String get _healthLabel {
    final v = _healthValue;
    if (v == null) return 'Score unavailable';
    if (v >= 75) return 'Strong financial position';
    if (v >= 50) return 'Room to improve';
    return 'Needs attention';
  }

  String get _proTip =>
      _insights.isNotEmpty && (_insights.first.action?.isNotEmpty == true)
          ? _insights.first.action!
          : 'Keep recording transactions so ${Branding.productName} can identify meaningful changes.';

  void _goPlaceholder(String id, String label) {
    if (id == 'transactions') {
      Navigator.of(context).pushNamed('/transactions');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ShellPlaceholder(title: label, selectedId: id),
      ),
    );
  }

  void _showHealthDetails() {
    final components = [
      ('Savings rate', 'How much of your income remains after expenses.',
          _health?.savingsRate, 30),
      ('Budget discipline',
          'How consistently your spending stays within active budgets.',
          _health?.budgetDiscipline, 25),
      ('Goal progress', 'How regularly you contribute toward active goals.',
          _health?.goalProgress, 20),
      ('Spending stability',
          'How steady your spending is throughout the selected period.',
          _health?.spendingStability, 15),
      ('Financial habits', 'How consistently you record financial activity.',
          _health?.financialHabits, 10),
    ];
    showDialog(
      context: context,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 560),
          padding: const EdgeInsets.all(22),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'YOUR PERIOD SNAPSHOT',
                            style: GoogleFonts.inter(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.0,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Financial Health Score',
                            style: GoogleFonts.inter(
                              fontSize: 20,
                              color: AppColors.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                    InkWell(
                      onTap: () => Navigator.of(context).pop(),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 32,
                        height: 32,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.line),
                        ),
                        child: const Icon(Icons.close,
                            size: 20, color: AppColors.muted),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  'This score shows how your savings, budgets, goals, spending consistency, and financial habits work together. It is not a credit score.',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    height: 1.55,
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 15, vertical: 13),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.14),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        _healthValue == null
                            ? '—'
                            : '${_healthValue!.round()}',
                        style: GoogleFonts.inter(
                          fontSize: 28,
                          color: AppColors.ink,
                        ),
                      ),
                      Text('/100', style: muted(11)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _healthLoading
                              ? 'Calculating your score…'
                              : _healthLabel,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                for (final c in components) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(c.$1,
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: AppColors.ink,
                                )),
                            const SizedBox(height: 2),
                            Text(c.$2, style: muted(10)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      RichText(
                        text: TextSpan(
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            color: AppColors.ink,
                          ),
                          children: [
                            TextSpan(
                              text: c.$3 == null
                                  ? '—'
                                  : c.$3!.toStringAsFixed(1),
                            ),
                            TextSpan(
                              text: '/${c.$4}',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                color: AppColors.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ProgressTrack(
                    fraction: c.$3 == null ? 0 : (c.$3! / c.$4),
                    fill: AppColors.primary,
                    height: 6,
                  ),
                  const SizedBox(height: 15),
                ],
                Container(
                  padding: const EdgeInsets.only(top: 13),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: AppColors.line)),
                  ),
                  child: Text(
                    'Months without active budgets or goals are not penalized. Add more activity to make your score more representative.',
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      height: 1.5,
                      color: AppColors.muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // -- build ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<UserProfile>(
      future: getCurrentUserProfile(),
      builder: (context, snapshot) {
        final name = snapshot.data?.name ?? 'there';
        final firstName = name.trim().split(RegExp(r'\s+')).firstOrNull ?? 'there';
        return AppShell(
          title: 'Dashboard',
          sub: 'Welcome back, $firstName 👋',
          selectedId: 'dashboard',
          body: _buildBody(),
        );
      },
    );
  }

  Widget _buildBody() {
    if (_status == _DashboardStatus.loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 64),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: AppColors.primary),
              SizedBox(height: 16),
              Text('Preparing your dashboard…'),
            ],
          ),
        ),
      );
    }

    if (_status == _DashboardStatus.empty) {
      return FinCard(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        child: DashboardEmpty(
          icon: Icons.bar_chart_outlined,
          title: 'Not enough data to build your dashboard yet',
          description:
              'There are no transactions in the selected period. Add income or expenses first, and your dashboard analytics and insights will appear here.',
          actionLabel: 'Add transaction',
          onAction: () => _goPlaceholder('transactions/add', 'Add Transaction'),
        ),
      );
    }

    if (_status == _DashboardStatus.error) {
      return FinCard(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        child: DashboardEmpty(
          icon: Icons.show_chart,
          title: "We couldn't prepare your dashboard",
          description: _gateError ??
              'Transaction activity could not be checked. Please try again in a moment.',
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
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: AppColors.danger.withValues(alpha: 0.25),
                ),
              ),
              child: Text(
                'Dashboard summary unavailable: $_summaryError',
                style: GoogleFonts.inter(
                    fontSize: 13, color: AppColors.danger),
              ),
            ),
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
            children: [
              _categoryCard(),
              _goalsCard(),
              _budgetsCard(),
            ],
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
          const SizedBox(height: 16),
          _proTipBanner(),
        ],
      ),
    );
  }

  Widget _mobileDashboard() {
    final balance = _summary?.totalBalance.value;
    final savingsRate = _summary?.savingsRate.value ?? 0;
    final categoryRows = (_categories?.items ?? const <CategoryItem>[])
        .take(3)
        .toList();
    final recentRows = _recentTxns.take(4).toList();

    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 112),
        children: [
          if (_summaryError != null)
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                'Some totals are unavailable right now.',
                style: ink(12, weight: FontWeight.w600),
              ),
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF7968EE), Color(0xFF4E3CC5)],
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x386C5CE7),
                  blurRadius: 30,
                  offset: Offset(0, 16),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'TOTAL BALANCE',
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.w800,
                        color: Colors.white.withValues(alpha: .7),
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: () => setState(() => _showBalance = !_showBalance),
                      borderRadius: BorderRadius.circular(99),
                      child: Padding(
                        padding: const EdgeInsets.all(5),
                        child: Icon(
                          _showBalance
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          size: 19,
                          color: Colors.white.withValues(alpha: .82),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _showBalance
                      ? (_summary == null ? '—' : formatCurrency(balance))
                      : '••••••',
                  style: GoogleFonts.inter(
                    fontSize: 32,
                    height: 1.1,
                    letterSpacing: -1.2,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .14),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.trending_up,
                              size: 14, color: Color(0xFFBFF5D2)),
                          const SizedBox(width: 5),
                          Text(
                            '${formatPercent(savingsRate)} saved',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      'This period',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: Colors.white.withValues(alpha: .68),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _mobileStatTile(
                  icon: Icons.south_west_rounded,
                  label: 'Income',
                  value: formatCurrency(_totalIncome),
                  color: AppColors.success,
                  soft: AppColors.successSoft,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _mobileStatTile(
                  icon: Icons.north_east_rounded,
                  label: 'Spent',
                  value: formatCurrency(_totalExpenses),
                  color: AppColors.danger,
                  soft: AppColors.dangerSoft,
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          _mobileSectionTitle('Quick actions'),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _mobileAction(Icons.add_rounded, 'Add', 'transactions/add'),
              _mobileAction(Icons.swap_horiz_rounded, 'Transfer', 'transactions'),
              _mobileAction(Icons.savings_outlined, 'Budget', 'budget'),
              _mobileAction(Icons.chat_bubble_outline_rounded, 'Ask AI', 'chat-transactions'),
            ],
          ),
          const SizedBox(height: 24),
          FinCard(
            padding: const EdgeInsets.all(18),
            child: InkWell(
              onTap: _showHealthDetails,
              borderRadius: BorderRadius.circular(16),
              child: Row(
                children: [
                  HealthRing(score: _healthValue),
                  const SizedBox(width: 15),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Financial health',
                            style: ink(14, weight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text(_healthLoading ? 'Calculating your score…' : _healthLabel,
                            style: muted(11)),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded,
                      color: AppColors.muted),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
          _mobileSectionTitle(
            'Top spending',
            action: categoryRows.isEmpty ? null : 'See all',
            onAction: () => _goPlaceholder('transactions', 'Transactions'),
          ),
          const SizedBox(height: 12),
          FinCard(
            padding: const EdgeInsets.all(18),
            child: categoryRows.isEmpty
                ? const DashboardEmpty(
                    compact: true,
                    icon: Icons.donut_small_outlined,
                    title: 'No spending yet',
                    description: 'Categorised expenses will appear here.',
                  )
                : Column(
                    children: [
                      for (var i = 0; i < categoryRows.length; i++)
                        _mobileCategoryRow(categoryRows[i], i),
                    ],
                  ),
          ),
          const SizedBox(height: 22),
          _mobileSectionTitle('Coach insight'),
          const SizedBox(height: 12),
          _mobileCoachCard(),
          const SizedBox(height: 22),
          _mobileSectionTitle(
            'Recent activity',
            action: recentRows.isEmpty ? null : 'See all',
            onAction: () => _goPlaceholder('transactions', 'Transactions'),
          ),
          const SizedBox(height: 12),
          FinCard(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            child: recentRows.isEmpty
                ? const DashboardEmpty(
                    compact: true,
                    icon: Icons.receipt_long_outlined,
                    title: 'No recent activity',
                    description: 'Your latest money moves will appear here.',
                  )
                : Column(
                    children: [
                      for (var i = 0; i < recentRows.length; i++)
                        _activityRow(recentRows[i], i),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _mobileStatTile({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
    required Color soft,
  }) {
    return FinCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: muted(10)),
                const SizedBox(height: 3),
                Text(value, overflow: TextOverflow.ellipsis,
                    style: ink(13, weight: FontWeight.w800)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _mobileSectionTitle(String title, {String? action, VoidCallback? onAction}) {
    return Row(
      children: [
        Expanded(child: Text(title, style: ink(17, weight: FontWeight.w800))),
        if (action != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(action,
                style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700)),
          ),
      ],
    );
  }

  Widget _mobileAction(IconData icon, String label, String route) {
    return InkWell(
      onTap: () => _goPlaceholder(route, label),
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        width: 70,
        child: Column(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(icon, color: AppColors.primary, size: 23),
            ),
            const SizedBox(height: 8),
            Text(label, style: ink(11, weight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget _mobileCategoryRow(CategoryItem item, int index) {
    final color = Color(item.colorValue);
    return Padding(
      padding: EdgeInsets.only(bottom: index == 2 ? 0 : 16),
      child: Column(
        children: [
          Row(
            children: [
              Container(width: 9, height: 9,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 9),
              Expanded(child: Text(item.name, style: ink(12, weight: FontWeight.w600))),
              Text(formatCurrency(item.amount), style: ink(12, weight: FontWeight.w700)),
              const SizedBox(width: 8),
              Text(formatPercent(item.percentage), style: muted(10)),
            ],
          ),
          const SizedBox(height: 8),
          ProgressTrack(fraction: item.percentage / 100, fill: color, height: 6),
        ],
      ),
    );
  }

  Widget _mobileCoachCard() {
    final insight = _insights.firstOrNull;
    final title = insight?.title ?? 'Build a stronger money habit';
    final message = insight?.message ?? _proTip;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF211C3B),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.auto_awesome_rounded,
                size: 21, color: Color(0xFFC9C1FF)),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w800,
                        color: Colors.white)),
                const SizedBox(height: 5),
                Text(message,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(fontSize: 11, height: 1.5,
                        color: Colors.white.withValues(alpha: .65))),
              ],
            ),
          ),
          const Icon(Icons.arrow_forward_rounded, size: 18, color: Color(0xFFC9C1FF)),
        ],
      ),
    );
  }

  // -- KPI row ---------------------------------------------------------------

  Color _deltaColor(double? delta) {
    if (delta == null || delta.isNaN) return AppColors.muted;
    if (delta < 0) return AppColors.danger;
    return AppColors.success;
  }

  Widget _kpiGrid() {
    final hasIncome = (_summary?.totalIncome.value ?? 0) != 0 ||
        (_summary?.totalIncome.previousValue ?? 0) != 0;
    final hasExpenses = (_summary?.totalExpenses.value ?? 0) != 0 ||
        (_summary?.totalExpenses.previousValue ?? 0) != 0;
    final hasCashFlow = hasIncome || hasExpenses;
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
                    _summary?.totalIncome.changePercent, 'vs $_previousLabel'),
            deltaColor: _deltaColor(_summary?.totalIncome.changePercent),
            spark: Sparkline(
              values: _summary == null
                  ? const []
                  : [
                      _summary!.totalIncome.previousValue,
                      _summary!.totalIncome.value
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
                : formatChangeLabel(_summary?.totalExpenses.changePercent,
                    'vs $_previousLabel'),
            deltaColor: _deltaColor(
              (_summary?.totalExpenses.changePercent ?? 0) > 0 ? -1 : 1,
            ),
            spark: Sparkline(
              values: _summary == null
                  ? const []
                  : [
                      _summary!.totalExpenses.previousValue,
                      _summary!.totalExpenses.value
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
                : formatChangeLabel(_summary?.totalSavings.changePercent,
                    'vs $_previousLabel'),
            deltaColor: _deltaColor(_summary?.totalSavings.changePercent),
            spark: Sparkline(
              values: _summary == null
                  ? const []
                  : [
                      _summary!.totalSavings.previousValue,
                      _summary!.totalSavings.value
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
                    Text('Savings Rate', style: muted(12)),
                    const SizedBox(height: 8),
                    Text(
                      _summary == null
                          ? '—'
                          : formatPercent(savingsRate),
                      style: ink(24, weight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _summary == null
                          ? 'Loading summary…'
                          : (savingsRate ?? 0) >= 0
                              ? 'Healthy cash buffer'
                              : 'Spending exceeded income',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Financial Health Score', style: muted(12)),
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
                          style: ink(24, weight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _healthLoading
                              ? 'Calculating your score…'
                              : _healthLabel,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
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
                      style: muted(10),
                    ),
                  ),
                  GestureDetector(
                    onTap: _showHealthDetails,
                    child: Text(
                      'View breakdown',
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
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
    required String value,
    required String delta,
    required Color deltaColor,
    required Widget spark,
  }) {
    if (empty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: muted(12)),
          DashboardEmpty(
            compact: true,
            icon: emptyIcon,
            title: emptyTitle,
            description: emptyDesc,
            actionLabel: 'Add transaction',
            onAction: () =>
                _goPlaceholder('transactions/add', 'Add Transaction'),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: muted(12)),
        const SizedBox(height: 8),
        Text(value, style: ink(24, weight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(
          delta,
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w700,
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
                    Text('Income vs Expenses',
                        style: ink(15, weight: FontWeight.w600)),
                    if (_overview != null &&
                        formatChartRange(_overview!.start, _overview!.end)
                            .isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          formatChartRange(
                              _overview!.start, _overview!.end),
                          style: muted(11),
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
                      horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF7F8FC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: Text(
                    'Selected date range',
                    style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF4B4F62)),
                  ),
                )
              else
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF7F8FC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _overviewPeriod,
                      isDense: true,
                      style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF4B4F62)),
                      items: [
                        for (final p in _overviewPeriods)
                          DropdownMenuItem(
                              value: p.value,
                              child: Text(p.label)),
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
              child: Text('Updating chart…', style: muted(13)),
            )
          else if (_overviewError != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text(_overviewError!, style: muted(13)),
            )
          else if (_overview != null && hasData) ...[
            ExpenseChart(points: points),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                    child: _chartTotalBox('Income', chartIncome, 'green',
                        'Positive cash flow')),
                const SizedBox(width: 10),
                Expanded(
                    child: _chartTotalBox('Expenses', chartExpenses, 'red',
                        'Higher = more pressure')),
                const SizedBox(width: 10),
                Expanded(
                    child: _chartTotalBox('Net Savings', chartSavings,
                        'blue', 'Current balance')),
              ],
            ),
          ] else if (_overview != null)
            DashboardEmpty(
              icon: Icons.bar_chart_outlined,
              title: 'No cash flow to chart',
              description:
                  'Add income or expenses for this period to see how they compare.',
              actionLabel: 'Add transaction',
              onAction: () =>
                  _goPlaceholder('transactions/add', 'Add Transaction'),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text('Loading…', style: muted(13)),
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
        Text(label, style: muted(12)),
      ],
    );
  }

  Widget _chartTotalBox(
      String label, double value, String tone, String caption) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: muted(11)),
          const SizedBox(height: 4),
          Text(formatCurrency(value),
              style: ink(15, weight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(
            caption,
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w700,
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
            Text(_insightsError!, style: muted(13))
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
            Text('Loading insights…', style: muted(13)),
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
      margin: EdgeInsets.only(
          bottom: index == _insights.length - 1 ? 0 : 10),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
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
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(insight.title,
                    style: ink(13, weight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(insight.message,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      height: 1.5,
                      color: AppColors.bodyText,
                    )),
                if (insight.action?.isNotEmpty == true) ...[
                  const SizedBox(height: 6),
                  GestureDetector(
                    onTap: () =>
                        _goPlaceholder('insights', 'Insights'),
                    child: Text(
                      '${insight.action} →',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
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
            onLink: () =>
                _goPlaceholder('transactions', 'Transactions'),
          ),
          if (_recentTxns.isEmpty)
            DashboardEmpty(
              icon: Icons.show_chart,
              title: 'No recent activity',
              description:
                  'Your latest income, expenses, and transfers will show up here.',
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
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 15),
      decoration: BoxDecoration(
        border: index == 0
            ? null
            : const Border(top: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: toneSoft(tone),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, size: 20, color: toneColor(tone)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  txn.title,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                      fontSize: 13, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(formatDateTime(txn.date), style: muted(11)),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$prefix${formatCurrency(txn.amount)}',
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  color: toneColor(tone),
                ),
              ),
              const SizedBox(height: 4),
              Text(typeLabel, style: muted(11)),
            ],
          ),
        ],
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
            linkLabel:
                rows.isNotEmpty ? 'View transactions' : null,
            onLink: () =>
                _goPlaceholder('transactions', 'Transactions'),
          ),
          if (_categories != null && rows.isEmpty)
            DashboardEmpty(
              icon: Icons.bar_chart_outlined,
              title: 'No category spending yet',
              description:
                  'Add and categorize expenses to understand where your money goes.',
              actionLabel: 'Add expense',
              onAction: () =>
                  _goPlaceholder('transactions/add', 'Add Transaction'),
            )
          else if (_categories != null) ...[
            Center(
              child: CategoryDonut(
                  items: rows, total: _categories!.total),
            ),
            const SizedBox(height: 12),
            if (_categoriesError != null)
              Text(_categoriesError!, style: muted(13))
            else
              Column(
                children: [
                  for (final item in rows)
                    Padding(
                      padding:
                          const EdgeInsets.symmetric(vertical: 7),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Color(item.colorValue),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  item.name,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(fontSize: 12),
                                ),
                              ),
                              Text(
                                formatCurrency(item.amount),
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 10),
                              SizedBox(
                                width: 48,
                                child: Text(
                                  formatPercent(item.percentage),
                                  textAlign: TextAlign.right,
                                  style: muted(11),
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
            Text('Loading…', style: muted(13)),
        ],
      ),
    );
  }

  Widget _goalsCard() {
    return FinCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardTitleRow(
            title: 'Goals Overview',
            linkLabel: !_goalsLoading && _goals.isNotEmpty
                ? 'View all'
                : null,
            onLink: () => _goPlaceholder('goals', 'Goals'),
          ),
          if (_goalsLoading)
            Text('Loading…', style: muted(13))
          else if (_goalsError != null)
            Text(_goalsError!, style: muted(13))
          else if (_goals.isEmpty)
            DashboardEmpty(
              icon: Icons.emoji_events_outlined,
              title: 'No goals yet',
              description:
                  'Create a goal and turn your next milestone into a simple plan.',
              actionLabel: 'Create goal',
              onAction: () =>
                  _goPlaceholder('goals/add', 'Add Goal'),
            )
          else
            Column(
              children: [
                for (var i = 0; i < _goals.length; i++)
                  _goalRow(_goals[i], i),
              ],
            ),
        ],
      ),
    );
  }

  Widget _goalRow(GoalRow goal, int index) {
    final color = Color(goal.colorValue ?? 0xFF6C5CE7);
    final priorityBg = goal.priority == 'HIGH'
        ? AppColors.dangerSoft
        : goal.priority == 'LOW'
            ? AppColors.infoSoft
            : AppColors.warningSoft;
    final priorityFg = goal.priority == 'HIGH'
        ? AppColors.danger
        : goal.priority == 'LOW'
            ? AppColors.info
            : AppColors.warning;
    return Container(
      margin: EdgeInsets.only(
          bottom: index == _goals.length - 1 ? 0 : 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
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
                  borderRadius: BorderRadius.circular(12),
                  color: color.withValues(alpha: 0.09),
                ),
                child: Text(
                  goal.icon ?? '🎯',
                  style: const TextStyle(fontSize: 16),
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
                      style: ink(13, weight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${formatCurrency(goal.target)}${goal.targetDate?.isNotEmpty == true ? ' · ${formatShortDate(goal.targetDate)}' : ''}',
                      style: muted(12),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: priorityBg,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      goal.priority.length >= 2
                          ? goal.priority.substring(0, 2)
                          : goal.priority,
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: priorityFg,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    goal.status.toLowerCase(),
                    style: muted(11),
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
              Text('${formatCurrency(goal.contributed)} contributed',
                  style: muted(11)),
              Text('${formatPercent(goal.progress)} complete',
                  style: muted(11)),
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
            linkLabel:
                !_budgetsLoading && _budgets.isNotEmpty ? 'View all' : null,
            onLink: () => _goPlaceholder('budget', 'Budget'),
          ),
          // Mirrors the web range-mode note under the budgets title.
          if (_isRange)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Budgets overlapping this range. Spending and limits cover each budget’s full period.',
                style: muted(12),
              ),
            ),
          if (_budgetsLoading)
            Text('Loading budgets…', style: muted(13))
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
              description:
                  'Create a monthly budget to track spending before it gets off course.',
              actionLabel: 'Set a budget',
              onAction: () => _goPlaceholder('budget', 'Budget'),
            ),
        ],
      ),
    );
  }

  Widget _budgetRow(BudgetRow row, int index) {
    final color = toneColor(row.tone);
    final over = row.progress >= 90;
    return Container(
      margin: EdgeInsets.only(
          bottom: index == _budgets.length - 1 ? 0 : 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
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
                  borderRadius: BorderRadius.circular(10),
                  color: toneSoft(row.tone),
                ),
                child: Text(
                  row.icon,
                  style: GoogleFonts.inter(
                    fontWeight: FontWeight.w800,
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
                      style: ink(13, weight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${formatCurrency(row.used)} of ${formatCurrency(row.limit)}',
                      style: muted(12),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatPercent(row.progress),
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w800,
                      color: over ? AppColors.danger : AppColors.ink,
                    ),
                  ),
                  Text('${formatCurrency(row.remaining)} left',
                      style: muted(12)),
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
    final hasData = (balance ?? 0) != 0 ||
        (_summary?.totalBalance.previousValue ?? 0) != 0;
    return FinCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Net Worth Trend',
              style: ink(14, weight: FontWeight.w600)),
          const SizedBox(height: 16),
          if (_summary != null && !hasData)
            DashboardEmpty(
              compact: true,
              icon: Icons.account_balance_wallet_outlined,
              title: 'No balance history yet',
              description:
                  'Account activity will build your net worth trend.',
              actionLabel: 'Add transaction',
              onAction: () =>
                  _goPlaceholder('transactions/add', 'Add Transaction'),
            )
          else ...[
            Text(
              _summary == null ? '—' : formatCurrency(balance),
              style: ink(22, weight: FontWeight.w800),
            ),
            const SizedBox(height: 2),
            Text(
              _summary == null
                  ? 'Loading summary…'
                  : formatChangeLabel(
                      _summary?.totalBalance.changePercent,
                      'vs $_previousLabel'),
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: _deltaColor(
                    _summary?.totalBalance.changePercent),
              ),
            ),
            const SizedBox(height: 8),
            Sparkline(
              values: _summary == null
                  ? const []
                  : [
                      _summary!.totalBalance.previousValue,
                      _summary!.totalBalance.value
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
          Text("This Month's Focus",
              style: ink(14, weight: FontWeight.w600)),
          const SizedBox(height: 16),
          if (top != null)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(top.title,
                      style: ink(16, weight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Text(top.message,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        height: 1.6,
                        color: AppColors.muted,
                      )),
                  const Spacer(),
                  if (top.action?.isNotEmpty == true)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Suggested next step',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(top.action!,
                              style: ink(12)),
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
            title: 'Upcoming Bills',
            linkLabel: (_bills?.isNotEmpty == true) ? 'View all' : null,
            onLink: () => _goPlaceholder('bills', 'Bills'),
          ),
          if (_billsError != null)
            Text(_billsError!,
                style: GoogleFonts.inter(
                    fontSize: 13, color: AppColors.danger))
          else if (_bills == null)
            Text('Loading upcoming bills…', style: muted(13))
          else if (_bills!.isEmpty)
            DashboardEmpty(
              compact: true,
              icon: Icons.receipt_long_outlined,
              title: 'No upcoming bills',
              description:
                  'Add recurring bills to keep due dates and payments in view.',
              actionLabel: 'Add a bill',
              onAction: () => _goPlaceholder('bills', 'Bills'),
            )
          else
            Column(
              children: [
                for (final bill in _bills!)
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: 10),
                    child: Row(
                      children: [
                        Icon(_billIcon(bill.categoryIcon),
                            size: 20,
                            color: AppColors.primary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment.start,
                            children: [
                              Text(
                                bill.name,
                                overflow: TextOverflow.ellipsis,
                                style: ink(13,
                                    weight: FontWeight.w800),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${formatBillDueLabel(bill.daysUntilDue)} · ${formatShortDate(bill.dueDate)} · ${bill.category}',
                                overflow: TextOverflow.ellipsis,
                                style: muted(12),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatCurrency(bill.amount),
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w800,
                            color: AppColors.danger,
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
      ('＋', 'Add Transaction', 'transactions/add', 'Add Transaction',
          AppColors.successSoft, AppColors.success),
      ('🎯', 'Add Goal', 'goals/add', 'Add Goal',
          AppColors.primarySoft, AppColors.primary),
      ('⌁', 'Add Budget', 'budget', 'Budget',
          AppColors.warningSoft, AppColors.warning),
      ('↔', 'Transfer Money', 'transactions/add',
          'Add Transaction', AppColors.infoSoft, AppColors.info),
    ];
    return FinCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Quick Actions',
              style: ink(14, weight: FontWeight.w600)),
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
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.line),
                      ),
                      child: Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.start,
                        mainAxisAlignment:
                            MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: a.$5,
                              borderRadius:
                                  BorderRadius.circular(10),
                            ),
                            child: Text(
                              a.$1,
                              style: GoogleFonts.inter(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                                color: a.$6,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            a.$2,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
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

  Widget _proTipBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.line),
        gradient: LinearGradient(
          colors: [
            AppColors.primary.withValues(alpha: 0.07),
            AppColors.info.withValues(alpha: 0.05),
          ],
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Pro Tip', style: muted(12)),
                const SizedBox(height: 4),
                Text(_proTip,
                    style: ink(13, weight: FontWeight.w700)),
              ],
            ),
          ),
          const SizedBox(width: 16),
          GestureDetector(
            onTap: () => _goPlaceholder('insights', 'Insights'),
            child: Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFF7F8FC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.line),
              ),
              child: Text(
                'View Details →',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: const Color(0xFF4B4F62),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

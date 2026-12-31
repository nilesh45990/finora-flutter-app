import 'package:flutter/material.dart';

import '../services/dashboard_api.dart';
import '../theme/app_colors.dart';
import 'dashboard_widgets.dart';
import 'loading_skeleton.dart';
import '../constants/branding.dart';

const _categoryPreviewCount = 3;
const _activityPreviewCount = 4;

const _availableBalanceHelp =
    'Money currently held in bank, cash, and wallet accounts. Credit cards and loans are shown separately.';
const _spendingHelp =
    'Everyday spending in the selected period, including card purchases when they happened. Debt repayments and transfers are excluded.';
const _savingsRateHelp =
    'The share of recorded income left after everyday spending in the selected period.';
const _cardOutstandingHelp =
    'The amount currently owed across credit-card accounts. Loan balances are not included.';
const _healthScoreHelp =
    'A 0–100 wellness indicator based on savings, cash cushion, budgets, debt load, and consistency. It is not a credit score.';
const _budgetRiskHelp =
    'A budget is at risk when its server-calculated spending pace is over plan. Daily allowance is what remains per day in its current cycle.';
const _upcomingPaymentsHelp =
    'Recurring payments and debt commitments overdue, due today, or due within the next seven days.';
const _goalProgressHelp =
    'On-track status compares recent contributions with the monthly amount needed to reach each target date.';
const _incomeExpenseHelp =
    'Recorded income and everyday spending over the selected range. The chart is descriptive, not a forecast.';
const _safeToSpendHelp =
    'Available balance after upcoming recorded payments and a paced reserve for active spending budgets. It is an estimate, not a guarantee.';

class FinancialSnapshot extends StatefulWidget {
  final DashboardSummary? summary;
  final double? healthScore;
  final String healthLabel;
  final bool healthLoading;
  final bool wide;
  final VoidCallback onHealth;
  final void Function(String id, String title) onNavigate;

  const FinancialSnapshot({
    super.key,
    required this.summary,
    required this.healthScore,
    required this.healthLabel,
    required this.healthLoading,
    required this.onHealth,
    required this.onNavigate,
    this.wide = false,
  });

  @override
  State<FinancialSnapshot> createState() => _FinancialSnapshotState();
}

class _FinancialSnapshotState extends State<FinancialSnapshot> {
  bool _showMoneyMovement = false;

  DashboardSummary? get summary => widget.summary;
  double get _income => summary?.totalIncome.value ?? 0;
  double get _accountOutflow => summary?.accountOutflow.value ?? 0;
  double get _available => summary?.totalBalance.value ?? 0;
  double get _cashChange => summary?.netCashFlow.value ?? 0;
  double get _startingBalance =>
      summary?.openingBalance ?? (_available - _cashChange);
  double get _availableBalanceChange => _available - _startingBalance;
  double get _balanceAdjustment =>
      _available - (_startingBalance + _cashChange);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Financial overview',
                style: ink(
                  AppTextSizes.headline,
                  weight: FontWeight.w600,
                ).copyWith(letterSpacing: -.35),
              ),
              const SizedBox(height: 4),
              Text(
                'Your money at a glance',
                style: ink(AppTextSizes.small, color: AppColors.bodyText),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _availableCard(),
        if (summary?.safeToSpend != null) ...[
          const SizedBox(height: 10),
          _safeToSpendCard(summary!.safeToSpend!),
        ],
        if (_showMoneyMovement) ...[const SizedBox(height: 10), _moneyStory()],
        const SizedBox(height: 10),
        _debtCard(),
        const SizedBox(height: 10),
        _healthCard(),
      ],
    );
  }

  Widget _safeToSpendCard(SafeToSpend value) {
    final hasShortfall = value.shortfall > 0;
    final horizon = formatShortDate(value.horizonDate);
    final nextIncome = value.nextIncomeDate == null
        ? null
        : formatShortDate(value.nextIncomeDate);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: hasShortfall ? AppColors.dangerSoft : AppColors.successSoft,
        borderRadius: AppRadii.card,
        border: Border.all(
          color: hasShortfall
              ? AppColors.dangerBorder
              : AppColors.successBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Text(
                'Safe to spend',
                style: TextStyle(
                  fontSize: AppTextSizes.small,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(width: 4),
              _InfoTooltip(message: _safeToSpendHelp),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            formatCurrency(value.amount),
            style: ink(
              AppTextSizes.display,
              weight: FontWeight.w700,
              color: hasShortfall ? AppColors.dangerInk : AppColors.successInk,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            hasShortfall
                ? '${formatCurrency(value.shortfall)} more is reserved than your available balance.'
                : 'After planned payments and budget reserves through $horizon.',
            style: ink(
              AppTextSizes.caption,
              color: AppColors.bodyText,
            ).copyWith(height: 1.4),
          ),
          const SizedBox(height: 14),
          _safeToSpendLine('Available now', value.availableBalance),
          _safeToSpendLine('Upcoming payments', -value.upcomingCommitments),
          _safeToSpendLine('Budget reserve', -value.budgetReserve),
          const SizedBox(height: 8),
          Text(
            nextIncome != null
                ? 'Until your next scheduled income on $nextIncome'
                : 'No scheduled income found; estimated through $horizon',
            style: ink(AppTextSizes.caption, color: AppColors.bodyText),
          ),
        ],
      ),
    );
  }

  Widget _safeToSpendLine(String label, double value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: ink(AppTextSizes.caption, color: AppColors.bodyText),
            ),
          ),
          Text(
            '${value < 0 ? '−' : ''}${formatCurrency(value.abs())}',
            style: ink(AppTextSizes.caption, weight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _availableCard() {
    final positive = _availableBalanceChange >= 0;
    return Semantics(
      container: true,
      label:
          'Available balance, ${summary == null ? 'loading' : formatCurrency(_available)}',
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
        decoration: BoxDecoration(
          borderRadius: AppRadii.card,
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              AppColors.balanceGradientStart,
              AppColors.balanceGradientEnd,
            ],
          ),
          boxShadow: const [
            BoxShadow(
              color: AppColors.primaryShadow,
              blurRadius: 20,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Available balance',
                  style: ink(
                    AppTextSizes.small,
                    weight: FontWeight.w600,
                    color: AppColors.balanceSubtext,
                  ),
                ),
                const SizedBox(width: 4),
                const _InfoTooltip(
                  message: _availableBalanceHelp,
                  color: Colors.white,
                ),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              summary == null ? '—' : formatCurrency(_available),
              style: ink(
                AppTextSizes.displayLarge,
                weight: FontWeight.w700,
                color: Colors.white,
              ).copyWith(letterSpacing: -.7),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .14),
                borderRadius: AppRadii.pill,
                border: Border.all(color: Colors.white.withValues(alpha: .12)),
              ),
              child: Text(
                '${positive ? '↑' : '↓'} ${formatCurrency(_availableBalanceChange.abs())} ${positive ? 'added' : 'used'} this period',
                style: ink(
                  AppTextSizes.caption,
                  weight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
            if (summary != null && _startingBalance < 0) ...[
              const SizedBox(height: 9),
              InkWell(
                onTap: () => widget.onNavigate('accounts', 'Accounts'),
                child: Text(
                  'Your balance before this period’s activity is negative. Review opening balances if this looks wrong.',
                  style: ink(
                    AppTextSizes.caption,
                    weight: FontWeight.w600,
                    color: AppColors.balanceHighlight,
                  ).copyWith(height: 1.4),
                ),
              ),
            ],
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Divider(height: 1, color: AppColors.balanceDivider),
            ),
            Row(
              children: [
                Expanded(
                  child: _heroMetric(
                    label: 'Money in',
                    value: _income,
                    icon: Icons.south_west_rounded,
                  ),
                ),
                Container(
                  width: 1,
                  height: 38,
                  color: AppColors.balanceDivider,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _heroMetric(
                    label: 'Money out',
                    value: _accountOutflow,
                    icon: Icons.north_east_rounded,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Semantics(
              button: true,
              expanded: _showMoneyMovement,
              label: _showMoneyMovement
                  ? 'Hide how your balance changed'
                  : 'See how your balance changed',
              child: Material(
                color: Colors.white.withValues(alpha: .12),
                borderRadius: AppRadii.control,
                child: InkWell(
                  onTap: () =>
                      setState(() => _showMoneyMovement = !_showMoneyMovement),
                  borderRadius: AppRadii.control,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          _showMoneyMovement
                              ? 'Hide balance breakdown'
                              : 'See how this changed',
                          style: ink(
                            AppTextSizes.caption,
                            weight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Icon(
                          _showMoneyMovement
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: Colors.white,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _heroMetric({
    required String label,
    required double value,
    required IconData icon,
  }) {
    return Row(
      children: [
        Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: .14),
            borderRadius: AppRadii.control,
          ),
          child: Icon(icon, size: 16, color: Colors.white),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: ink(AppTextSizes.small, color: AppColors.balanceSubtext),
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  summary == null ? '—' : formatCurrency(value),
                  style: ink(
                    AppTextSizes.body,
                    weight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _debtCard() {
    final value = summary?.totalLiabilities.value ?? 0;
    return Material(
      color: Colors.white,
      borderRadius: AppRadii.card,
      child: InkWell(
        onTap: () => widget.onNavigate('liabilities', 'Loans & Debt'),
        borderRadius: AppRadii.card,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: AppRadii.card,
            border: Border.all(color: AppColors.line),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.warningSoft,
                  borderRadius: AppRadii.card,
                ),
                child: const Icon(
                  Icons.credit_card_outlined,
                  size: 20,
                  color: AppColors.warning,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            'Credit-card outstanding',
                            style: ink(
                              AppTextSizes.caption,
                              color: AppColors.bodyText,
                            ),
                          ),
                        ),
                        const SizedBox(width: 3),
                        const _InfoTooltip(message: _cardOutstandingHelp),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      summary == null ? '—' : formatCurrency(value),
                      style: ink(AppTextSizes.title, weight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              Text(
                'View details',
                style: ink(
                  AppTextSizes.caption,
                  weight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 3),
              const Icon(
                Icons.chevron_right_rounded,
                size: 19,
                color: AppColors.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _moneyStory() {
    final transferAmount = summary?.internalTransfers.value ?? 0;
    final creditSpending = summary?.creditSpending.value ?? 0;
    final hasNotes = transferAmount != 0 || creditSpending != 0;
    final rows = <(String, double, bool)>[
      ('Money received', _income, true),
      ('Paid for everyday spending', summary?.cashSpending.value ?? 0, false),
      ('Paid toward debt', summary?.debtPayments.value ?? 0, false),
      if ((summary?.otherOutflow.value ?? 0) > 0)
        ('Other money paid out', summary!.otherOutflow.value, false),
      if (_balanceAdjustment.abs() >= 0.005)
        (
          'Other balance changes',
          _balanceAdjustment.abs(),
          _balanceAdjustment > 0,
        ),
    ];
    final main = Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'BALANCE MOVEMENT',
            style: ink(
              AppTextSizes.caption,
              weight: FontWeight.w700,
              color: AppColors.primary,
            ).copyWith(letterSpacing: .8),
          ),
          const SizedBox(height: 4),
          Text(
            'How your available balance moved',
            style: ink(
              AppTextSizes.title,
              weight: FontWeight.w700,
            ).copyWith(letterSpacing: -.3),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Opening balance carried forward',
                    style: ink(AppTextSizes.small, color: AppColors.bodyText),
                  ),
                ),
                Text(
                  formatCurrency(_startingBalance),
                  style: ink(
                    AppTextSizes.small,
                    weight: FontWeight.w600,
                    color: _startingBalance < 0
                        ? AppColors.dangerInk
                        : AppColors.successInk,
                  ),
                ),
              ],
            ),
          ),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      row.$1,
                      style: ink(AppTextSizes.small, color: AppColors.bodyText),
                    ),
                  ),
                  Text(
                    '${row.$3 ? '+' : '−'}${formatCurrency(row.$2)}',
                    style: ink(
                      AppTextSizes.small,
                      weight: FontWeight.w600,
                      color: row.$3 ? AppColors.successInk : AppColors.ink,
                    ),
                  ),
                ],
              ),
            ),
          const Divider(height: 17, color: AppColors.line),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Available balance at period end',
                  style: ink(AppTextSizes.small, weight: FontWeight.w600),
                ),
              ),
              Text(
                formatCurrency(_available),
                style: ink(
                  AppTextSizes.small,
                  weight: FontWeight.w700,
                  color: _available < 0
                      ? AppColors.dangerInk
                      : AppColors.successInk,
                ),
              ),
            ],
          ),
        ],
      ),
    );
    final notes = Container(
      padding: const EdgeInsets.all(18),
      color: AppColors.surfaceSubtle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'WORTH KNOWING',
            style: ink(
              AppTextSizes.caption,
              weight: FontWeight.w600,
              color: AppColors.muted,
            ).copyWith(letterSpacing: .6),
          ),
          const SizedBox(height: 12),
          if (transferAmount != 0)
            _note(
              Icons.swap_horiz_rounded,
              '${formatCurrency(transferAmount.abs())} moved between your accounts',
              'This only changes where your money is kept, not how much you have.',
            ),
          if (transferAmount != 0 && creditSpending != 0)
            const SizedBox(height: 12),
          if (creditSpending != 0)
            _note(
              Icons.schedule_rounded,
              '${formatCurrency(creditSpending.abs())} spent on credit cards',
              'This is spending now, but cash leaves your bank when you record the card payment.',
            ),
        ],
      ),
    );
    return ClipRRect(
      borderRadius: AppRadii.card,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AppColors.line),
          borderRadius: AppRadii.card,
        ),
        child: widget.wide && hasNotes
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 5, child: main),
                  Expanded(flex: 4, child: notes),
                ],
              )
            : Column(
                children: [
                  main,
                  if (hasNotes) ...[
                    const Divider(height: 1, color: AppColors.line),
                    notes,
                  ],
                ],
              ),
      ),
    );
  }

  Widget _healthCard() {
    return Material(
      color: Colors.white,
      borderRadius: AppRadii.card,
      child: InkWell(
        onTap: widget.onHealth,
        borderRadius: AppRadii.card,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: AppRadii.card,
            border: Border.all(color: AppColors.line),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.successSoft,
                  borderRadius: AppRadii.card,
                ),
                child: const Icon(
                  Icons.monitor_heart_outlined,
                  size: 20,
                  color: AppColors.successInk,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Financial health',
                          style: ink(
                            AppTextSizes.caption,
                            color: AppColors.bodyText,
                          ),
                        ),
                        const SizedBox(width: 3),
                        const _InfoTooltip(message: _healthScoreHelp),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.healthLoading
                          ? 'Calculating…'
                          : widget.healthScore == null
                          ? widget.healthLabel
                          : '${widget.healthScore!.round()}/100 · ${widget.healthLabel}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ink(AppTextSizes.body, weight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.chevron_right_rounded,
                size: 19,
                color: AppColors.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _note(IconData icon, String title, String body) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 15,
          backgroundColor: AppColors.primarySoft,
          child: Icon(icon, size: 17, color: AppColors.primary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: ink(AppTextSizes.small, weight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                body,
                style: ink(
                  AppTextSizes.caption,
                  color: AppColors.bodyText,
                ).copyWith(height: 1.45),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Mobile home presentation. All amounts and insights come from the existing
/// dashboard response; the design reference's sample figures are never used.
class HomeDashboard extends StatelessWidget {
  final DashboardSummary? summary;
  final CategoryData? categories;
  final List<InsightItem> insights;
  final List<TxnItem> transactions;
  final List<BudgetRow> budgets;
  final List<GoalRow> goals;
  final UpcomingPaymentsSummary? upcomingPayments;
  final ExpenseOverview? overview;
  final double? healthScore;
  final String healthLabel;
  final bool healthLoading;
  final bool insightsLoading;
  final bool budgetsLoading;
  final bool goalsLoading;
  final bool overviewLoading;
  final String? summaryError;
  final String? categoriesError;
  final String? insightsError;
  final String? budgetsError;
  final String? goalsError;
  final String? upcomingPaymentsError;
  final String? overviewError;
  final Widget? setupChecklist;
  final Future<void> Function() onRefresh;
  final VoidCallback onHealth;
  final void Function(String id, String title) onNavigate;
  final void Function(TxnItem txn) onTransaction;

  const HomeDashboard({
    super.key,
    required this.summary,
    required this.categories,
    required this.insights,
    required this.transactions,
    required this.budgets,
    required this.goals,
    required this.upcomingPayments,
    required this.overview,
    required this.healthScore,
    required this.healthLabel,
    required this.healthLoading,
    required this.insightsLoading,
    required this.budgetsLoading,
    required this.goalsLoading,
    required this.overviewLoading,
    required this.onRefresh,
    required this.onHealth,
    required this.onNavigate,
    required this.onTransaction,
    this.summaryError,
    this.categoriesError,
    this.insightsError,
    this.budgetsError,
    this.goalsError,
    this.upcomingPaymentsError,
    this.overviewError,
    this.setupChecklist,
  });

  @override
  Widget build(BuildContext context) {
    // "Top spending" names real categories, so leave out the grouped long tail.
    final sortedCategories = [...?categories?.items]
      ..removeWhere((item) => item.id == otherCategoryId)
      ..sort((a, b) => b.amount.compareTo(a.amount));
    final rows = sortedCategories.take(_categoryPreviewCount).toList();
    final recent = transactions.take(_activityPreviewCount).toList();
    return RefreshIndicator(
      onRefresh: onRefresh,
      color: AppColors.primary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (summaryError != null) ...[
            _SectionMessage(
              message: 'Totals could not be loaded. Pull down to retry.',
              error: true,
            ),
            const SizedBox(height: 12),
          ],
          if (setupChecklist != null) ...[
            setupChecklist!,
            const SizedBox(height: 14),
          ],
          FinancialSnapshot(
            summary: summary,
            healthScore: healthScore,
            healthLabel: healthLabel,
            healthLoading: healthLoading,
            onHealth: onHealth,
            onNavigate: onNavigate,
          ),
          const SizedBox(height: 14),
          _periodMoneySummary(),
          const SizedBox(height: 14),
          _quickActions(),
          const SizedBox(height: 16),
          _planningSummary(),
          const SizedBox(height: 16),
          _incomeExpenseSummary(),
          const SizedBox(height: 16),
          _HomeCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SectionHeading(
                  'Top spending',
                  tooltip: _spendingHelp,
                  onTap: () => onNavigate('transactions', 'Transactions'),
                ),
                if (categoriesError != null)
                  const _SectionMessage(
                    message:
                        'Spending could not be loaded. Pull down to retry.',
                    error: true,
                  )
                else if (categories == null)
                  const _SectionSkeleton()
                else if (rows.isEmpty)
                  const _SectionMessage(
                    message: 'Your categorised expenses will appear here.',
                  )
                else ...[
                  const SizedBox(height: 10),
                  for (var i = 0; i < rows.length; i++) ...[
                    _categoryRow(rows[i]),
                    if (i < rows.length - 1) const SizedBox(height: 18),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          _coachCard(),
          const SizedBox(height: 16),
          _HomeCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SectionHeading(
                  'Recent activity',
                  actionLabel: 'See all',
                  onTap: () => onNavigate('transactions', 'Transactions'),
                ),
                if (recent.isEmpty)
                  const _SectionMessage(
                    message: 'Your latest money moves will appear here.',
                  )
                else
                  for (var i = 0; i < recent.length; i++) ...[
                    if (i > 0) const Divider(height: 1, color: AppColors.line),
                    _activityRow(recent[i]),
                  ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _periodMoneySummary() {
    final expenses = summary?.totalExpenses.value ?? 0;
    final savingsRate = summary?.savingsRate.value;
    final savingsCaption = savingsRate == null
        ? 'Loading…'
        : savingsRate < 0
        ? 'Spending exceeded income'
        : savingsRate < 10
        ? 'Thin savings cushion'
        : savingsRate < 20
        ? 'Healthy savings rate'
        : 'Strong savings rate';
    return _HomeCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _summaryMetric(
              label: 'Everyday spending',
              value: summary == null ? '—' : formatCurrency(expenses),
              caption: 'This selected period',
              tooltip: _spendingHelp,
            ),
          ),
          const SizedBox(
            height: 70,
            child: VerticalDivider(width: 25, color: AppColors.line),
          ),
          Expanded(
            child: _summaryMetric(
              label: 'Savings rate',
              value: summary == null ? '—' : formatPercent(savingsRate),
              caption: savingsCaption,
              tooltip: _savingsRateHelp,
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryMetric({
    required String label,
    required String value,
    required String caption,
    required String tooltip,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ink(AppTextSizes.caption, color: AppColors.bodyText),
              ),
            ),
            const SizedBox(width: 3),
            _InfoTooltip(message: tooltip),
          ],
        ),
        const SizedBox(height: 5),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: ink(AppTextSizes.title, weight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          caption,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: ink(
            AppTextSizes.caption,
            color: AppColors.muted,
          ).copyWith(height: 1.3),
        ),
      ],
    );
  }

  Widget _planningSummary() {
    final expenseBudgets = budgets
        .where((budget) => budget.budgetType == 'expense')
        .toList();
    final atRisk = expenseBudgets
        .where((budget) => budget.paceStatus == 'OVER_PACE')
        .toList();
    final featuredBudget = atRisk.isNotEmpty
        ? atRisk.first
        : expenseBudgets.isNotEmpty
        ? expenseBudgets.first
        : null;
    final onTrackGoals = goals.where((goal) => goal.isOnTrack == true).length;
    final requiredMonthly = goals.fold<double>(
      0,
      (total, goal) => total + (goal.requiredMonthlyContribution ?? 0),
    );
    final paymentSummary = upcomingPayments;

    String budgetValue;
    String budgetDetail;
    if (budgetsLoading) {
      budgetValue = 'Loading…';
      budgetDetail = 'Checking spending pace';
    } else if (budgetsError != null) {
      budgetValue = 'Unavailable';
      budgetDetail = 'Pull down to retry';
    } else if (expenseBudgets.isEmpty) {
      budgetValue = 'No budgets';
      budgetDetail = 'Set a spending target';
    } else {
      budgetValue = atRisk.isEmpty ? 'All on pace' : '${atRisk.length} at risk';
      budgetDetail = featuredBudget == null
          ? '${expenseBudgets.length} active budgets'
          : '${featuredBudget.name}: ${formatCurrency(featuredBudget.dailyAllowance)}/day left';
    }

    String goalValue;
    String goalDetail;
    if (goalsLoading) {
      goalValue = 'Loading…';
      goalDetail = 'Checking goal plans';
    } else if (goalsError != null) {
      goalValue = 'Unavailable';
      goalDetail = 'Pull down to retry';
    } else if (goals.isEmpty) {
      goalValue = 'No active goals';
      goalDetail = 'Create your first goal';
    } else {
      goalValue = '$onTrackGoals/${goals.length} on track';
      goalDetail = requiredMonthly > 0
          ? '${formatCurrency(requiredMonthly)}/month needed'
          : 'Add target dates for a monthly plan';
    }

    final paymentValue = paymentSummary != null
        ? formatCurrency(paymentSummary.totalAmount)
        : upcomingPaymentsError != null
        ? 'Unavailable'
        : 'Loading…';
    final paymentDetail = paymentSummary == null
        ? upcomingPaymentsError != null
              ? 'Pull down to retry'
              : 'Checking commitments'
        : paymentSummary.totalCount == 0
        ? 'Nothing due in seven days'
        : '${paymentSummary.totalCount} due · ${paymentSummary.overdueCount} overdue';

    return _HomeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SectionHeading(
            'Plan ahead',
            tooltip:
                'A compact view of budget pace, goal projections, and committed payments already calculated by ${Branding.productName}.',
          ),
          const SizedBox(height: 2),
          _planningRow(
            icon: Icons.speed_rounded,
            color: atRisk.isEmpty ? AppColors.successInk : AppColors.dangerInk,
            title: 'Budgets at risk',
            value: budgetValue,
            detail: budgetDetail,
            tooltip: _budgetRiskHelp,
            onTap: () => onNavigate('budget', 'Budget'),
          ),
          const Divider(height: 1, color: AppColors.line),
          _planningRow(
            icon: Icons.event_outlined,
            color: (paymentSummary?.overdueCount ?? 0) > 0
                ? AppColors.dangerInk
                : AppColors.warningInk,
            title: 'Due in 7 days',
            value: paymentValue,
            detail: paymentDetail,
            tooltip: _upcomingPaymentsHelp,
            onTap: () => onNavigate('recurring-payments', 'Recurring Payments'),
          ),
          const Divider(height: 1, color: AppColors.line),
          _planningRow(
            icon: Icons.flag_outlined,
            color: AppColors.primary,
            title: 'Goal plan',
            value: goalValue,
            detail: goalDetail,
            tooltip: _goalProgressHelp,
            onTap: () => onNavigate('goals', 'Goals'),
          ),
        ],
      ),
    );
  }

  Widget _planningRow({
    required IconData icon,
    required Color color,
    required String title,
    required String value,
    required String detail,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: AppRadii.control,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: .1),
                borderRadius: AppRadii.card,
              ),
              child: Icon(icon, size: 20, color: color),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          overflow: TextOverflow.ellipsis,
                          style: ink(
                            AppTextSizes.caption,
                            color: AppColors.bodyText,
                          ),
                        ),
                      ),
                      const SizedBox(width: 3),
                      _InfoTooltip(message: tooltip),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ink(AppTextSizes.caption, color: AppColors.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 112),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  value,
                  textAlign: TextAlign.right,
                  style: ink(
                    AppTextSizes.small,
                    weight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 2),
            const Icon(
              Icons.chevron_right_rounded,
              size: 18,
              color: AppColors.muted,
            ),
          ],
        ),
      ),
    );
  }

  Widget _incomeExpenseSummary() {
    final points = overview?.points ?? const <ExpenseOverviewPoint>[];
    final hasData = points.any(
      (point) => point.income != 0 || point.expenses != 0,
    );
    final last = points.isEmpty ? null : points.last;
    return _HomeCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SectionHeading(
            'Income vs spending',
            tooltip: _incomeExpenseHelp,
          ),
          if (overviewLoading)
            const _SectionSkeleton()
          else if (overviewError != null)
            const _SectionMessage(
              message: 'Cash-flow chart could not be loaded.',
              error: true,
            )
          else if (!hasData)
            const _SectionMessage(
              message: 'Add income or spending to see the comparison.',
            )
          else ...[
            const SizedBox(height: 8),
            ExpenseChart(points: points, monthly: overview!.isMonthly),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _chartTotal(
                    'Income',
                    last?.income ?? 0,
                    AppColors.successInk,
                  ),
                ),
                Expanded(
                  child: _chartTotal(
                    'Spending',
                    last?.expenses ?? 0,
                    AppColors.danger,
                  ),
                ),
                Expanded(
                  child: _chartTotal(
                    'Difference',
                    (last?.income ?? 0) - (last?.expenses ?? 0),
                    AppColors.primary,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _chartTotal(String label, double value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: ink(AppTextSizes.caption, color: AppColors.muted)),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            formatCurrency(value),
            style: ink(
              AppTextSizes.caption,
              weight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  Widget _quickActions() {
    const actions = [
      (Icons.add_rounded, 'Transaction', 'transactions/add', 'Add Transaction'),
      (Icons.swap_horiz, 'Transfer', 'transactions/transfer', 'Transfer'),
      (Icons.pie_chart_outline, 'Budget', 'budget/add', 'Add Budget'),
      (Icons.emoji_events_outlined, 'Goal', 'goals', 'Goals'),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            constraints.maxWidth < 300 ||
                MediaQuery.textScalerOf(context).scale(12) > 18
            ? 2
            : 4;
        final content = columns == 4
            ? Row(
                children: [
                  for (var i = 0; i < actions.length; i++) ...[
                    Expanded(child: _quickActionTile(actions[i])),
                    if (i < actions.length - 1)
                      const SizedBox(
                        height: 42,
                        child: VerticalDivider(width: 1, color: AppColors.line),
                      ),
                  ],
                ],
              )
            : Wrap(
                children: [
                  for (final action in actions)
                    SizedBox(
                      width: constraints.maxWidth / 2 - 1,
                      child: _quickActionTile(action),
                    ),
                ],
              );
        return Material(
          color: AppColors.card,
          borderRadius: AppRadii.card,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: AppRadii.card,
              border: Border.all(color: AppColors.line),
            ),
            child: content,
          ),
        );
      },
    );
  }

  Widget _quickActionTile((IconData, String, String, String) action) {
    final primary = action.$3 == 'transactions/add';
    return InkWell(
      onTap: () => onNavigate(action.$3, action.$4),
      borderRadius: AppRadii.card,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 3),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: primary ? AppColors.primary : AppColors.primarySoft,
                borderRadius: AppRadii.card,
              ),
              child: Icon(
                action.$1,
                size: 20,
                color: primary ? Colors.white : AppColors.primary,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              action.$2,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: ink(AppTextSizes.caption, weight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _categoryRow(CategoryItem item) {
    return Row(
      children: [
        CircleAvatar(
          radius: 20,
          backgroundColor: Color(item.colorValue).withValues(alpha: .12),
          child: Icon(
            categoryIcon(item.icon),
            size: 22,
            color: Color(item.colorValue),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(item.name, style: ink(AppTextSizes.label)),
                  Text(
                    formatCurrency(item.amount),
                    style: ink(AppTextSizes.label, weight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Semantics(
                label:
                    '${item.name}, ${formatPercent(item.percentage)} of spending',
                child: ProgressTrack(
                  fraction: item.percentage / 100,
                  fill: Color(item.colorValue),
                  height: 7,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _coachCard() {
    final insight = insights.firstOrNull;
    final message = insightsLoading
        ? 'Preparing your insights…'
        : insightsError != null
        ? 'Insights are unavailable right now. Pull down to try again.'
        : insight?.message ??
              'Keep recording your transactions to discover useful patterns in your spending.';
    return _HomeCard(
      color: AppColors.primarySoft,
      onTap: () => onNavigate('insights', 'Insights'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: AppColors.primary,
            child: const Icon(
              Icons.auto_awesome_rounded,
              size: 26,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Coach insight',
                  style: ink(
                    AppTextSizes.label,
                    weight: FontWeight.w600,
                    color: AppColors.primaryStrong,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  message,
                  style: ink(
                    AppTextSizes.label,
                    color: AppColors.bodyText,
                  ).copyWith(height: 1.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          const Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: AppColors.primary,
          ),
        ],
      ),
    );
  }

  Widget _activityRow(TxnItem txn) {
    final income = txn.type == 'income';
    final transfer = txn.type == 'transfer';
    final color = income
        ? AppColors.successInk
        : transfer
        ? AppColors.primary
        : AppColors.dangerInk;
    final icon = txn.type == 'transfer'
        ? Icons.swap_horiz
        : txn.type == 'income'
        ? Icons.south_west
        : Icons.north_east;
    return InkWell(
      onTap: () => onTransaction(txn),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            CircleAvatar(
              radius: 21,
              backgroundColor: income
                  ? AppColors.successSoft
                  : AppColors.primarySoft,
              child: Icon(
                icon,
                size: 22,
                color: income ? AppColors.successInk : AppColors.dangerInk,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      Text(
                        txn.title,
                        style: ink(AppTextSizes.label, weight: FontWeight.w500),
                      ),
                      Text(
                        '${income
                            ? '+'
                            : transfer
                            ? ''
                            : '−'}${formatCurrency(txn.amount)}',
                        style: ink(
                          AppTextSizes.label,
                          weight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    formatDateTime(txn.date),
                    style: ink(AppTextSizes.small, color: AppColors.bodyText),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HomeCard extends StatelessWidget {
  final Widget child;
  final Color color;
  final VoidCallback? onTap;

  const _HomeCard({
    required this.child,
    this.color = AppColors.card,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    elevation: color == AppColors.card ? 1 : 0,
    shadowColor: AppColors.shadowMedium,
    shape: RoundedRectangleBorder(
      borderRadius: AppRadii.card,
      side: BorderSide(
        color: color == AppColors.card
            ? AppColors.cardBorder
            : Colors.transparent,
      ),
    ),
    child: InkWell(
      onTap: onTap,
      borderRadius: AppRadii.card,
      child: Padding(padding: const EdgeInsets.all(18), child: child),
    ),
  );
}

class _SectionHeading extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final String? tooltip;
  final VoidCallback? onTap;

  const _SectionHeading(
    this.title, {
    this.actionLabel,
    this.tooltip,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Row(
          children: [
            Flexible(
              child: Text(
                title,
                style: ink(
                  AppTextSizes.bodyLarge,
                  weight: FontWeight.w600,
                ).copyWith(letterSpacing: -.3),
              ),
            ),
            if (tooltip != null) ...[
              const SizedBox(width: 4),
              _InfoTooltip(message: tooltip!),
            ],
          ],
        ),
      ),
      if (actionLabel != null)
        TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          child: Text(
            actionLabel!,
            style: ink(AppTextSizes.small, color: AppColors.primary),
          ),
        )
      else if (onTap != null)
        IconButton(
          onPressed: onTap,
          tooltip: 'View $title',
          icon: const Icon(
            Icons.chevron_right_rounded,
            color: AppColors.bodyText,
          ),
        ),
    ],
  );
}

class _InfoTooltip extends StatelessWidget {
  final String message;
  final Color color;

  const _InfoTooltip({required this.message, this.color = AppColors.muted});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: message,
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 6),
      margin: const EdgeInsets.symmetric(horizontal: 18),
      child: Semantics(
        button: true,
        label: 'Explanation: $message',
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Icon(Icons.info_outline_rounded, size: 15, color: color),
        ),
      ),
    );
  }
}

/// Placeholder bars for a home section whose data is still loading.
class _SectionSkeleton extends StatelessWidget {
  const _SectionSkeleton();

  @override
  Widget build(BuildContext context) => const LoadingSkeleton(
    padding: EdgeInsets.symmetric(vertical: 8),
    children: [
      SkeletonBlock(height: 14, borderRadius: AppRadii.compact),
      SizedBox(height: 10),
      SkeletonBlock(height: 14, borderRadius: AppRadii.compact),
      SizedBox(height: 10),
      FractionallySizedBox(
        widthFactor: .6,
        alignment: Alignment.centerLeft,
        child: SkeletonBlock(height: 14, borderRadius: AppRadii.compact),
      ),
    ],
  );
}

class _SectionMessage extends StatelessWidget {
  final String message;
  final bool error;
  const _SectionMessage({required this.message, this.error = false});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(
      message,
      style: ink(
        AppTextSizes.label,
        color: error ? AppColors.dangerInk : AppColors.bodyText,
      ).copyWith(height: 1.5),
    ),
  );
}

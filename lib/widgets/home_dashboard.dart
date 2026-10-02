import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/dashboard_api.dart';
import '../theme/app_colors.dart';
import 'dashboard_widgets.dart';

const _categoryPreviewCount = 3;
const _activityPreviewCount = 4;
const _strongHealthScore = 75;
const _moderateHealthScore = 50;

class FinancialSnapshot extends StatefulWidget {
  final DashboardSummary? summary;
  final double? healthScore;
  final bool healthLoading;
  final bool wide;
  final VoidCallback onHealth;
  final void Function(String id, String title) onNavigate;

  const FinancialSnapshot({
    super.key,
    required this.summary,
    required this.healthScore,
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
  double get _spending => summary?.totalExpenses.value ?? 0;
  double get _available => summary?.totalBalance.value ?? 0;
  double get _cashChange => summary?.netCashFlow.value ?? 0;
  double get _startingBalance => _available - _cashChange;

  String get _healthLabel {
    if (widget.healthLoading) return 'Calculating…';
    if (widget.healthScore == null) return 'Score unavailable';
    if (widget.healthScore! >= _strongHealthScore) {
      return 'Strong financial position';
    }
    if (widget.healthScore! >= _moderateHealthScore) return 'Room to improve';
    return 'Needs attention';
  }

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
                style: _text(
                  22,
                  weight: FontWeight.w700,
                ).copyWith(letterSpacing: -.35),
              ),
              const SizedBox(height: 4),
              Text(
                'Your money at a glance',
                style: _text(12, color: AppColors.bodyText),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _availableCard(),
        if (_showMoneyMovement) ...[const SizedBox(height: 10), _moneyStory()],
        const SizedBox(height: 10),
        _debtCard(),
        const SizedBox(height: 10),
        _healthCard(),
      ],
    );
  }

  Widget _availableCard() {
    final positive = _cashChange >= 0;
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
              color: Color(0x2607558F),
              blurRadius: 20,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Available balance',
              style: _text(
                12,
                weight: FontWeight.w700,
                color: const Color(0xFFD6ECFA),
              ),
            ),
            const SizedBox(height: 7),
            Text(
              summary == null ? '—' : formatCurrency(_available),
              style: _text(
                32,
                weight: FontWeight.w800,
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
                '${positive ? '↑' : '↓'} ${formatCurrency(_cashChange.abs())} ${positive ? 'added' : 'used'} this period',
                style: _text(
                  10.5,
                  weight: FontWeight.w700,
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
                  style: _text(
                    10,
                    weight: FontWeight.w600,
                    color: const Color(0xFFFFE9A8),
                  ).copyWith(height: 1.4),
                ),
              ),
            ],
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Divider(height: 1, color: Color(0x38FFFFFF)),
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
                Container(width: 1, height: 38, color: const Color(0x38FFFFFF)),
                const SizedBox(width: 16),
                Expanded(
                  child: _heroMetric(
                    label: 'Total spent',
                    value: _spending,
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
                          style: _text(
                            11,
                            weight: FontWeight.w700,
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
              Text(label, style: _text(12, color: const Color(0xFFD6ECFA))),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  summary == null ? '—' : formatCurrency(value),
                  style: _text(
                    14,
                    weight: FontWeight.w800,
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
                    Text(
                      'Debt still owed',
                      style: _text(10.5, color: AppColors.bodyText),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      summary == null ? '—' : formatCurrency(value),
                      style: _text(17, weight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
              Text(
                'View details',
                style: _text(
                  10.5,
                  weight: FontWeight.w700,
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
    ];
    final main = Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'BALANCE MOVEMENT',
            style: _text(
              9,
              weight: FontWeight.w800,
              color: AppColors.primary,
            ).copyWith(letterSpacing: .8),
          ),
          const SizedBox(height: 4),
          Text(
            'Cash in and cash out this period',
            style: _text(
              17,
              weight: FontWeight.w800,
            ).copyWith(letterSpacing: -.3),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Balance carried forward',
                    style: _text(12, color: AppColors.bodyText),
                  ),
                ),
                Text(
                  '${_startingBalance < 0 ? '−' : '+'}${formatCurrency(_startingBalance.abs())}',
                  style: _text(
                    12,
                    weight: FontWeight.w700,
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
                      style: _text(12, color: AppColors.bodyText),
                    ),
                  ),
                  Text(
                    '${row.$3 ? '+' : '−'}${formatCurrency(row.$2)}',
                    style: _text(
                      12,
                      weight: FontWeight.w700,
                      color: row.$3 ? AppColors.successInk : AppColors.ink,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    final notes = Container(
      padding: const EdgeInsets.all(18),
      color: const Color(0xFFFAFAFE),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'WORTH KNOWING',
            style: _text(
              9,
              weight: FontWeight.w700,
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
                    Text(
                      'Financial health',
                      style: _text(10.5, color: AppColors.bodyText),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.healthLoading
                          ? 'Calculating…'
                          : widget.healthScore == null
                          ? 'Score unavailable'
                          : '${widget.healthScore!.round()}/100 · $_healthLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _text(14, weight: FontWeight.w800),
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
              Text(title, style: _text(12, weight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                body,
                style: _text(
                  10,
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
  final double? healthScore;
  final bool healthLoading;
  final bool insightsLoading;
  final String? summaryError;
  final String? categoriesError;
  final String? insightsError;
  final Widget? setupChecklist;
  final Future<void> Function() onRefresh;
  final VoidCallback onHealth;
  final void Function(String id, String title) onNavigate;

  const HomeDashboard({
    super.key,
    required this.summary,
    required this.categories,
    required this.insights,
    required this.transactions,
    required this.healthScore,
    required this.healthLoading,
    required this.insightsLoading,
    required this.onRefresh,
    required this.onHealth,
    required this.onNavigate,
    this.summaryError,
    this.categoriesError,
    this.insightsError,
    this.setupChecklist,
  });

  @override
  Widget build(BuildContext context) {
    final sortedCategories = [...?categories?.items]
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
            healthLoading: healthLoading,
            onHealth: onHealth,
            onNavigate: onNavigate,
          ),
          const SizedBox(height: 14),
          _quickActions(),
          const SizedBox(height: 16),
          _HomeCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SectionHeading(
                  'Top spending',
                  onTap: () => onNavigate('transactions', 'Transactions'),
                ),
                if (categoriesError != null)
                  const _SectionMessage(
                    message:
                        'Spending could not be loaded. Pull down to retry.',
                    error: true,
                  )
                else if (categories == null)
                  const _SectionMessage(message: 'Loading spending…')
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

  Widget _quickActions() {
    const actions = [
      (Icons.add_rounded, 'Transaction', 'transactions/add', 'Add Transaction'),
      (Icons.emoji_events_outlined, 'Goal', 'goals', 'Goals'),
      (
        Icons.account_balance_wallet_outlined,
        'Account',
        'accounts',
        'Accounts',
      ),
      (
        Icons.credit_card_outlined,
        'Loans & Debt',
        'liabilities',
        'Loans & Debt',
      ),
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
              style: _text(10.5, weight: FontWeight.w600),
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
                  Text(item.name, style: _text(13)),
                  Text(
                    formatCurrency(item.amount),
                    style: _text(13, weight: FontWeight.w600),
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
                  style: _text(
                    13,
                    weight: FontWeight.w600,
                    color: AppColors.primaryStrong,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  message,
                  style: _text(
                    13,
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
    return Padding(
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
                    Text(txn.title, style: _text(13, weight: FontWeight.w500)),
                    Text(
                      '${income
                          ? '+'
                          : transfer
                          ? ''
                          : '−'}${formatCurrency(txn.amount)}',
                      style: _text(13, weight: FontWeight.w700, color: color),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  formatDateTime(txn.date),
                  style: _text(12, color: AppColors.bodyText),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

TextStyle _text(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = AppColors.ink,
}) => GoogleFonts.dmSans(fontSize: size, fontWeight: weight, color: color);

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
    shadowColor: const Color(0x1A102A43),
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
  final VoidCallback? onTap;

  const _SectionHeading(this.title, {this.actionLabel, this.onTap});

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          title,
          style: _text(
            16,
            weight: FontWeight.w700,
          ).copyWith(letterSpacing: -.3),
        ),
      ),
      if (actionLabel != null)
        TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          child: Text(actionLabel!, style: _text(12, color: AppColors.primary)),
        )
      else if (onTap != null)
        IconButton(
          onPressed: onTap,
          tooltip: 'View $title',
          icon: const Icon(
            Icons.chevron_right_rounded,
            color: AppColors.bodyText,
          ),
        )
      else
        const Icon(
          Icons.chevron_right_rounded,
          size: 22,
          color: AppColors.bodyText,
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
      style: _text(
        13,
        color: error ? AppColors.dangerInk : AppColors.bodyText,
      ).copyWith(height: 1.5),
    ),
  );
}

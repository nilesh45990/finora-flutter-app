import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/dashboard_api.dart';
import '../theme/app_colors.dart';
import 'dashboard_widgets.dart';

const _categoryPreviewCount = 3;
const _activityPreviewCount = 4;
const _strongHealthScore = 75;
const _moderateHealthScore = 50;
const _cardRadius = 24.0;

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
  final bool showBalance;
  final String previousLabel;
  final String? summaryError;
  final String? categoriesError;
  final String? insightsError;
  final Future<void> Function() onRefresh;
  final VoidCallback onToggleBalance;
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
    required this.showBalance,
    required this.previousLabel,
    required this.onRefresh,
    required this.onToggleBalance,
    required this.onHealth,
    required this.onNavigate,
    this.summaryError,
    this.categoriesError,
    this.insightsError,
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
          _balanceCard(),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final tiles = [
                _stat(
                  'Income',
                  summary?.totalIncome.value,
                  Icons.arrow_upward_rounded,
                  AppColors.successInk,
                  AppColors.successSoft,
                ),
                _stat(
                  'Spent',
                  summary?.totalExpenses.value,
                  Icons.arrow_downward_rounded,
                  AppColors.dangerInk,
                  AppColors.dangerSoft,
                ),
              ];
              if (constraints.maxWidth < 300 ||
                  MediaQuery.textScalerOf(context).scale(14) > 20) {
                return Column(
                  children: [tiles[0], const SizedBox(height: 12), tiles[1]],
                );
              }
              return Row(
                children: [
                  Expanded(child: tiles[0]),
                  const SizedBox(width: 12),
                  Expanded(child: tiles[1]),
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          _quickActions(),
          const SizedBox(height: 16),
          _healthCard(),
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

  Widget _balanceCard() {
    final change = summary?.totalBalance.changePercent;
    final decreased = change != null && change < 0;
    final changeColor = decreased
        ? AppColors.balanceNegative
        : AppColors.balancePositive;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_cardRadius),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: .12),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(_cardRadius),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppColors.balanceGradientStart,
                AppColors.balanceGradientEnd,
              ],
            ),
          ),
          child: CustomPaint(
            painter: const _BalanceWaves(),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 16, 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Total balance',
                          style: _text(15, color: Colors.white),
                        ),
                      ),
                      IconButton(
                        onPressed: onToggleBalance,
                        tooltip: showBalance ? 'Hide balance' : 'Show balance',
                        color: Colors.white,
                        icon: Icon(
                          showBalance
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    showBalance
                        ? formatCurrency(summary?.totalBalance.value)
                        : '••••••',
                    style: _text(
                      34,
                      weight: FontWeight.w800,
                      color: Colors.white,
                    ).copyWith(letterSpacing: -1, height: 1.2),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Icon(
                        decreased
                            ? Icons.trending_down_rounded
                            : Icons.trending_up_rounded,
                        color: changeColor,
                        size: 20,
                      ),
                      Text(
                        formatSignedPercent(change),
                        style: _text(
                          13,
                          weight: FontWeight.w700,
                          color: changeColor,
                        ),
                      ),
                      Text(
                        'vs $previousLabel',
                        style: _text(12, color: Colors.white),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _stat(
    String label,
    double? amount,
    IconData icon,
    Color color,
    Color soft,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(20),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final amountStyle = _text(16, weight: FontWeight.w800, color: color);
          final amountText = formatCurrency(amount);
          final measure = TextPainter(
            text: TextSpan(text: amountText, style: amountStyle),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          )..layout();
          const iconAndGapWidth = 48.0;
          final stackAmount =
              measure.width + iconAndGapWidth > constraints.maxWidth;
          measure.dispose();
          final symbol = CircleAvatar(
            radius: 18,
            backgroundColor: color,
            child: Icon(icon, color: Colors.white, size: 22),
          );
          final copy = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: _text(12)),
              const SizedBox(height: 4),
              Text(amountText, style: amountStyle),
            ],
          );
          // Preserve complete currency values on small phones and large font sizes.
          if (stackAmount) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    symbol,
                    const SizedBox(width: 8),
                    Expanded(child: Text(label, style: _text(12))),
                  ],
                ),
                const SizedBox(height: 10),
                Text(amountText, style: amountStyle),
              ],
            );
          }
          return Row(
            children: [
              symbol,
              const SizedBox(width: 12),
              Expanded(child: copy),
            ],
          );
        },
      ),
    );
  }

  Widget _quickActions() {
    const actions = [
      (Icons.add_rounded, 'Add', 'transactions/add', 'Add Transaction'),
      (
        Icons.swap_horiz_rounded,
        'Transfer',
        'transactions/transfer',
        'Transfer',
      ),
      (Icons.pie_chart_rounded, 'Budget', 'budget', 'Budget'),
      (Icons.auto_awesome_rounded, 'Ask AI', 'chat-transactions', 'Coach'),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            constraints.maxWidth < 300 ||
                MediaQuery.textScalerOf(context).scale(12) > 18
            ? 2
            : 4;
        const gap = 10.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final action in actions)
              SizedBox(
                width: width,
                child: Material(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    onTap: () => onNavigate(action.$3, action.$4),
                    borderRadius: BorderRadius.circular(20),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 16,
                        horizontal: 4,
                      ),
                      child: Column(
                        children: [
                          CircleAvatar(
                            radius: 22,
                            backgroundColor: action.$2 == 'Add'
                                ? AppColors.primary
                                : AppColors.primarySoft,
                            child: Icon(
                              action.$1,
                              size: 25,
                              color: action.$2 == 'Add'
                                  ? Colors.white
                                  : AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            action.$2,
                            textAlign: TextAlign.center,
                            style: _text(12, weight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _healthCard() {
    final strong = healthScore != null && healthScore! >= _strongHealthScore;
    final moderate =
        healthScore != null && healthScore! >= _moderateHealthScore;
    final label = healthLoading
        ? 'Calculating your score…'
        : healthScore == null
        ? 'Score unavailable'
        : strong
        ? 'Strong financial position'
        : moderate
        ? 'Room to improve'
        : 'Needs attention';
    final color = healthScore == null
        ? AppColors.bodyText
        : strong
        ? AppColors.successInk
        : moderate
        ? AppColors.bodyText
        : AppColors.dangerInk;
    return _HomeCard(
      onTap: onHealth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionHeading('Financial health'),
          const SizedBox(height: 16),
          Row(
            children: [
              HealthRing(
                score: healthScore,
                size: 82,
                color: strong
                    ? AppColors.success
                    : moderate
                    ? AppColors.warning
                    : AppColors.danger,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: _text(14, weight: FontWeight.w700, color: color),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      healthScore == null
                          ? 'Based on your recorded activity.'
                          : strong
                          ? 'You’re on track! Keep up the good habits.'
                          : 'View your breakdown for the next step.',
                      style: _text(
                        12,
                        color: AppColors.bodyText,
                      ).copyWith(height: 1.5),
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
      color: AppColors.showcaseStart,
      onTap: () => onNavigate('insights', 'Insights'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: AppColors.primary.withValues(alpha: .32),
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
                    color: AppColors.showcaseKicker,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  message,
                  style: _text(13, color: Colors.white).copyWith(height: 1.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          const Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: AppColors.showcaseKicker,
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
                  style: _text(11, color: AppColors.bodyText),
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
}) => GoogleFonts.inter(fontSize: size, fontWeight: weight, color: color);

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
    borderRadius: BorderRadius.circular(_cardRadius),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(_cardRadius),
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

class _BalanceWaves extends CustomPainter {
  const _BalanceWaves();

  @override
  void paint(Canvas canvas, Size size) {
    final wave = Path()
      ..moveTo(0, size.height * .65)
      ..cubicTo(
        size.width * .3,
        size.height * .05,
        size.width * .65,
        size.height * 1.05,
        size.width,
        size.height * .55,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      wave,
      Paint()..color = Colors.white.withValues(alpha: .045),
    );
    final lower = Path()
      ..moveTo(0, size.height)
      ..cubicTo(
        size.width * .45,
        size.height,
        size.width * .65,
        size.height * .3,
        size.width,
        size.height * .5,
      )
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(
      lower,
      Paint()..color = AppColors.primaryStrong.withValues(alpha: .3),
    );
  }

  @override
  bool shouldRepaint(covariant _BalanceWaves oldDelegate) => false;
}

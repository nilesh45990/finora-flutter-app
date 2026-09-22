import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../services/accounts_api.dart';
import '../state/period.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';

enum _AccountsStatus { loading, ready, error }

class _AccountGroup {
  final String type;
  final String label;
  final String singular;
  final String icon;
  final Color color;

  const _AccountGroup(
    this.type,
    this.label,
    this.singular,
    this.icon,
    this.color,
  );
}

const _groups = [
  _AccountGroup(
    'bank',
    'Bank accounts',
    'Bank account',
    '🏦',
    AppColors.primary,
  ),
  _AccountGroup('cash', 'Cash', 'Cash', '💵', AppColors.success),
  _AccountGroup('wallet', 'Wallets', 'Wallet', '👛', Color(0xFF3B82F6)),
  _AccountGroup(
    'credit_card',
    'Credit cards',
    'Credit card',
    '💳',
    Color(0xFFEF4444),
  ),
  _AccountGroup(
    'investment',
    'Investments',
    'Investment',
    '📈',
    Color(0xFFF59E0B),
  ),
];

class _PaymentMethod {
  final int id;
  final String name;

  const _PaymentMethod({required this.id, required this.name});
}

const _paymentMethods = [
  _PaymentMethod(id: 1, name: 'Card'),
  _PaymentMethod(id: 2, name: 'Bank Transfer'),
  _PaymentMethod(id: 3, name: 'Cash'),
  _PaymentMethod(id: 4, name: 'UPI'),
  _PaymentMethod(id: 5, name: 'Wallet'),
  _PaymentMethod(id: 6, name: 'Net Banking'),
];

const _icons = ['🏦', '💵', '👛', '💳', '📈', '💰', '🏧', '🪙'];
const _colors = [
  AppColors.primary,
  AppColors.success,
  Color(0xFF3B82F6),
  Color(0xFFEF4444),
  Color(0xFFF59E0B),
  Color(0xFFEC4899),
  Color(0xFF0F766E),
  Color(0xFF475569),
];

final _currency = NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: 0,
);
final _periodDate = DateFormat('d MMM y');

class AccountsPage extends StatefulWidget {
  const AccountsPage({super.key});

  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  _AccountsStatus _status = _AccountsStatus.loading;
  AccountsSummary? _summary;
  String? _error;
  String? _loadingEditId;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    periodStore.addListener(_onPeriodChanged);
    _load();
  }

  @override
  void dispose() {
    periodStore.removeListener(_onPeriodChanged);
    super.dispose();
  }

  void _onPeriodChanged() => _load();

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _status = _AccountsStatus.loading;
      _error = null;
    });
    try {
      final summary = await fetchAccountsSummary(periodStore.value);
      if (!mounted || generation != _generation) return;
      setState(() {
        _summary = summary;
        _status = _AccountsStatus.ready;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = '$error';
        _status = _AccountsStatus.error;
      });
    }
  }

  Future<void> _openAccountForm([AccountSummaryRow? account]) async {
    AccountDetail? detail;
    if (account != null) {
      setState(() => _loadingEditId = account.id);
      try {
        detail = await fetchAccount(account.id);
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not load the account: $error')),
          );
        }
        return;
      } finally {
        if (mounted) setState(() => _loadingEditId = null);
      }
    }
    if (!mounted) return;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _AccountEditor(
        account: account,
        detail: detail,
        summaryRows: _visibleRows,
      ),
    );
    if (saved == true && mounted) await _load();
  }

  List<AccountSummaryRow> get _visibleRows =>
      (_summary?.rows ?? const []).where((row) => row.isVisible).toList();

  double get _totalBalance =>
      _visibleRows.fold(0, (sum, row) => sum + row.currentBalance);

  @override
  Widget build(BuildContext context) {
    final count = _summary?.rows.length ?? 0;
    return AppShell(
      title: 'Accounts',
      sub:
          '$count ${count == 1 ? 'account' : 'accounts'} · ${_currency.format(_totalBalance)} net balance',
      selectedId: 'accounts',
      body: Stack(
        children: [
          _buildBody(),
          Positioned(
            right: 20,
            bottom: 20,
            child: FloatingActionButton(
              onPressed: _openAccountForm,
              tooltip: 'Add account',
              child: const Icon(Icons.add),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_status == _AccountsStatus.loading && _summary == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: AppColors.primary),
            SizedBox(height: 16),
            Text('Loading your accounts…'),
          ],
        ),
      );
    }

    if (_status == _AccountsStatus.error && _summary == null) {
      return FinCard(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        child: DashboardEmpty(
          icon: Icons.account_balance_wallet_outlined,
          title: "We couldn't load your accounts",
          description: _error ?? 'Something went wrong. Please try again.',
          actionLabel: 'Try again',
          onAction: _load,
        ),
      );
    }

    final rows = _visibleRows;
    return RefreshIndicator(
      color: AppColors.primary,
      onRefresh: _load,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 8, bottom: 96),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) _errorBanner(),
            _overview(rows),
            const SizedBox(height: 16),
            _periodSummary(rows),
            const SizedBox(height: 22),
            _sectionHeading(),
            const SizedBox(height: 12),
            if (rows.isEmpty)
              FinCard(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 42,
                ),
                child: DashboardEmpty(
                  icon: Icons.account_balance_outlined,
                  title: 'No accounts yet',
                  description:
                      'Add your first account to see balances grouped here.',
                  actionLabel: 'Add account',
                  onAction: _openAccountForm,
                ),
              )
            else
              ..._groups.expand(
                (group) => [
                  _groupCard(
                    group,
                    rows.where((row) => row.type == group.type).toList(),
                  ),
                  const SizedBox(height: 14),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _errorBanner() => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.dangerSoft,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.danger.withValues(alpha: .25)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            _error!,
            style: const TextStyle(color: AppColors.dangerInk),
          ),
        ),
        TextButton(onPressed: _load, child: const Text('Try again')),
      ],
    ),
  );

  Widget _overview(List<AccountSummaryRow> rows) {
    final totals = {
      for (final group in _groups)
        group.type: rows
            .where((row) => row.type == group.type)
            .fold<double>(0, (sum, row) => sum + row.currentBalance),
    };
    final total = totals.values.fold<double>(0, (sum, value) => sum + value);
    final assets = totals.values.fold<double>(
      0,
      (sum, value) => sum + (value > 0 ? value : 0),
    );
    final liabilities = totals.values.fold<double>(
      0,
      (sum, value) => sum + (value < 0 ? -value : 0),
    );
    final maxValue = totals.values.fold<double>(
      1,
      (max, value) => value.abs() > max ? value.abs() : max,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        return wide
            ? IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      flex: 5,
                      child: _netCard(total, assets, liabilities),
                    ),
                    const SizedBox(width: 16),
                    Expanded(flex: 8, child: _chartCard(totals, maxValue)),
                  ],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _netCard(total, assets, liabilities),
                  const SizedBox(height: 14),
                  _chartCard(totals, maxValue),
                ],
              );
      },
    );
  }

  Widget _netCard(double total, double assets, double liabilities) => FinCard(
    padding: EdgeInsets.zero,
    child: Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, Color(0xFFF0EDFF)],
          stops: [.38, 1],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _eyebrow('Net balance'),
              const SizedBox(height: 9),
              Text(
                _currency.format(total),
                style: GoogleFonts.inter(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'The combined balance across all of your accounts.',
                style: muted(11.5),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: _balancePart('Assets', assets, AppColors.success),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _balancePart(
                  'Liabilities',
                  liabilities,
                  AppColors.danger,
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _balancePart(String label, double value, Color color) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 8,
        height: 8,
        margin: const EdgeInsets.only(top: 3),
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 7),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: muted(10.5)),
            const SizedBox(height: 3),
            Text(
              _currency.format(value),
              style: ink(12, weight: FontWeight.w700),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _chartCard(Map<String, double> totals, double maxValue) => FinCard(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Balance by account type',
          style: ink(15, weight: FontWeight.w700),
        ),
        const SizedBox(height: 3),
        Text('Compare where your money is held', style: muted(11)),
        const SizedBox(height: 18),
        ..._groups.map((group) {
          final value = totals[group.type] ?? 0;
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 112,
                  child: Text(
                    '${group.icon}  ${group.label}',
                    overflow: TextOverflow.ellipsis,
                    style: ink(10.5, weight: FontWeight.w700),
                  ),
                ),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: value.abs() / maxValue,
                      minHeight: 8,
                      color: value < 0 ? AppColors.danger : group.color,
                      backgroundColor: const Color(0xFFF1F2F7),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 82,
                  child: Text(
                    _currency.format(value),
                    textAlign: TextAlign.right,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: value < 0 ? AppColors.danger : AppColors.ink,
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    ),
  );

  Widget _periodSummary(List<AccountSummaryRow> rows) {
    final currentBalance = rows.fold<double>(
      0,
      (sum, row) => sum + row.currentBalance,
    );
    final previousBalance = rows.fold<double>(
      0,
      (sum, row) => sum + row.previousBalance,
    );
    final currentIncome = rows.fold<double>(
      0,
      (sum, row) => sum + row.currentIncome,
    );
    final previousIncome = rows.fold<double>(
      0,
      (sum, row) => sum + row.previousIncome,
    );
    final currentExpense = rows.fold<double>(
      0,
      (sum, row) => sum + row.currentExpense,
    );
    final previousExpense = rows.fold<double>(
      0,
      (sum, row) => sum + row.previousExpense,
    );

    return Column(
      children: [
        FinCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 14,
            runSpacing: 8,
            children: [
              _periodRange('Current period', _summary?.period.current),
              Text(
                'compared with',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontStyle: FontStyle.italic,
                  color: AppColors.muted,
                ),
              ),
              _periodRange('Previous period', _summary?.period.previous),
            ],
          ),
        ),
        const SizedBox(height: 10),
        FinCard(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 16),
          showShadow: true,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _metricColumn(
                    _MetricData(
                      'Balance',
                      currentBalance,
                      previousBalance,
                      false,
                      Icons.account_balance_wallet_outlined,
                      AppColors.primary,
                      AppColors.primarySoft,
                    ),
                  ),
                ),
                const VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: AppColors.line,
                ),
                Expanded(
                  child: _metricColumn(
                    _MetricData(
                      'Income',
                      currentIncome,
                      previousIncome,
                      false,
                      Icons.south_west_rounded,
                      AppColors.successInk,
                      AppColors.successSoft,
                    ),
                  ),
                ),
                const VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: AppColors.line,
                ),
                Expanded(
                  child: _metricColumn(
                    _MetricData(
                      'Expenses',
                      currentExpense,
                      previousExpense,
                      true,
                      Icons.north_east_rounded,
                      AppColors.dangerInk,
                      AppColors.dangerSoft,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _periodRange(String label, AccountPeriodRange? range) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text('$label  ', style: ink(10.5, weight: FontWeight.w700)),
      Text(_formatRange(range), style: muted(10.5)),
    ],
  );

  String _formatRange(AccountPeriodRange? range) {
    if (range == null || range.from.isEmpty || range.to.isEmpty) return '—';
    final from = DateTime.tryParse(range.from);
    final to = DateTime.tryParse(range.to);
    if (from == null || to == null) return '—';
    return '${_periodDate.format(from)} – ${_periodDate.format(to)}';
  }

  Widget _metricColumn(_MetricData data) {
    final difference = data.current - data.previous;
    final direction = difference > 0
        ? 'up'
        : difference < 0
        ? 'down'
        : 'flat';
    final positive =
        direction == 'flat' ||
        (data.expense ? direction == 'down' : direction == 'up');
    final tone = direction == 'flat'
        ? AppColors.muted
        : positive
        ? AppColors.successInk
        : AppColors.dangerInk;
    final percent = data.previous == 0
        ? 'New'
        : '${(difference / data.previous * 100).abs().toStringAsFixed(1)}%';
    final directionIcon = direction == 'up'
        ? Icons.arrow_upward_rounded
        : direction == 'down'
        ? Icons.arrow_downward_rounded
        : Icons.remove_rounded;
    final signedDifference =
        '${difference > 0 ? '+' : ''}${_currency.format(difference)}';

    return Semantics(
      container: true,
      excludeSemantics: true,
      label:
          '${data.label}, ${_currency.format(data.current)}. Previous ${_currency.format(data.previous)}. Change $signedDifference, $percent.',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: data.iconBackground,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(data.icon, size: 17, color: data.iconColor),
            ),
            const SizedBox(height: 8),
            Text(
              data.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: muted(10, weight: FontWeight.w600),
            ),
            const SizedBox(height: 3),
            SizedBox(
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.center,
                child: Text(
                  _currency.format(data.current),
                  style: ink(17, weight: FontWeight.w800),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                color: tone.withValues(alpha: .09),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(directionIcon, size: 11, color: tone),
                  const SizedBox(width: 2),
                  Flexible(
                    child: Text(
                      percent,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 8.5,
                        fontWeight: FontWeight.w700,
                        color: tone,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 7),
            SizedBox(
              width: double.infinity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.center,
                child: Text(
                  'Previous ${_currency.format(data.previous)}',
                  style: muted(8.5, weight: FontWeight.w500),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeading() => Row(
    children: [
      Expanded(
        child: Text('Account groups', style: ink(18, weight: FontWeight.w800)),
      ),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          '${_visibleRows.length} ${_visibleRows.length == 1 ? 'account' : 'accounts'}',
          style: GoogleFonts.inter(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: AppColors.primary,
          ),
        ),
      ),
    ],
  );

  Widget _groupCard(_AccountGroup group, List<AccountSummaryRow> rows) {
    final total = rows.fold<double>(0, (sum, row) => sum + row.currentBalance);
    return FinCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: group.color.withValues(alpha: .1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(group.icon, style: const TextStyle(fontSize: 18)),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.label,
                        style: ink(14, weight: FontWeight.w700),
                      ),
                      if (group.type != 'cash')
                        Text(
                          '${rows.length} ${rows.length == 1 ? 'account' : 'accounts'}',
                          style: muted(10),
                        ),
                    ],
                  ),
                ),
                Text(
                  _currency.format(total),
                  style: ink(13, weight: FontWeight.w700),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.line),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.all(25),
              child: Text(
                'No ${group.label.toLowerCase()} added',
                style: muted(11.5),
              ),
            )
          else if (group.type == 'cash')
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
              child: _accountMetrics(rows.first),
            )
          else
            ...rows.map((row) => _accountItem(group, row)),
        ],
      ),
    );
  }

  Widget _accountItem(_AccountGroup group, AccountSummaryRow row) {
    final color = _parseColor(row.colorCode) ?? group.color;
    final icon = row.icon?.trim().isNotEmpty == true ? row.icon! : group.icon;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 0),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Text(icon, style: const TextStyle(fontSize: 17)),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 7,
                      children: [
                        Text(row.name, style: ink(12, weight: FontWeight.w700)),
                        if (row.isDefault)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.successSoft,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              'DEFAULT',
                              style: GoogleFonts.inter(
                                fontSize: 8,
                                fontWeight: FontWeight.w800,
                                color: AppColors.successInk,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${group.singular} · Updated ${row.updatedAtHumanized.isEmpty ? 'recently' : row.updatedAtHumanized}',
                      style: muted(9.5),
                    ),
                  ],
                ),
              ),
              if (row.canEdit)
                TextButton(
                  onPressed: _loadingEditId == row.id
                      ? null
                      : () => _openAccountForm(row),
                  child: Text(_loadingEditId == row.id ? 'Loading…' : 'Edit'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _accountMetrics(row),
          if (row.type == 'credit_card' && row.availableCredit != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${_currency.format(row.availableCredit)} available credit',
                  style: muted(10),
                ),
              ),
            ),
          const Divider(height: 16, color: AppColors.line),
        ],
      ),
    );
  }

  Widget _accountMetrics(AccountSummaryRow row) {
    final data = [
      _AccountMetricData(
        row.type == 'credit_card' ? 'Outstanding' : 'Balance',
        row.type == 'credit_card'
            ? (-row.currentBalance).clamp(0, double.infinity)
            : row.currentBalance,
        row.type == 'credit_card'
            ? (-row.previousBalance).clamp(0, double.infinity)
            : row.previousBalance,
        row.type == 'credit_card'
            ? (-row.currentBalance).clamp(0, double.infinity) -
                  (-row.previousBalance).clamp(0, double.infinity)
            : row.balanceDifference,
        row.balanceChangePercent,
        row.type == 'credit_card'
            ? row.balanceDirection == 'up'
                  ? 'down'
                  : row.balanceDirection == 'down'
                  ? 'up'
                  : 'flat'
            : row.balanceDirection,
        false,
      ),
      _AccountMetricData(
        'Income',
        row.currentIncome,
        row.previousIncome,
        row.incomeDifference,
        row.incomeChangePercent,
        row.incomeDirection,
        false,
      ),
      _AccountMetricData(
        'Expenses',
        row.currentExpense,
        row.previousExpense,
        row.expenseDifference,
        row.expenseChangePercent,
        row.expenseDirection,
        true,
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth >= 560
          ? Row(
              children: data
                  .map(
                    (metric) => Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: _smallMetric(metric),
                      ),
                    ),
                  )
                  .toList(),
            )
          : Column(
              children: data
                  .map(
                    (metric) => Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: _smallMetric(metric),
                    ),
                  )
                  .toList(),
            ),
    );
  }

  Widget _smallMetric(_AccountMetricData data) {
    final positive =
        data.direction == 'flat' ||
        (data.expense ? data.direction == 'down' : data.direction == 'up');
    final tone = data.direction == 'flat'
        ? AppColors.muted
        : positive
        ? AppColors.successInk
        : AppColors.dangerInk;
    final arrow = data.direction == 'up'
        ? '↑'
        : data.direction == 'down'
        ? '↓'
        : '→';
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: const Color(0xFFFAFAFC),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(data.label, style: muted(9.5)),
                const SizedBox(height: 2),
                Text(
                  _currency.format(data.current),
                  style: ink(12, weight: FontWeight.w700),
                ),
                Text(
                  'Previous ${_currency.format(data.previous)}',
                  style: muted(8.5),
                ),
              ],
            ),
          ),
          Text(
            '$arrow ${data.difference > 0 ? '+' : ''}${_currency.format(data.difference)}\n${data.percent == null ? 'New' : '${data.percent!.abs().toStringAsFixed(1)}%'}',
            textAlign: TextAlign.right,
            style: GoogleFonts.inter(
              fontSize: 8.5,
              height: 1.4,
              fontWeight: FontWeight.w700,
              color: tone,
            ),
          ),
        ],
      ),
    );
  }

  Widget _eyebrow(String text) => Text(
    text.toUpperCase(),
    style: GoogleFonts.inter(
      fontSize: 9.5,
      letterSpacing: 1.1,
      fontWeight: FontWeight.w800,
      color: AppColors.primary,
    ),
  );
}

class _MetricData {
  final String label;
  final double current;
  final double previous;
  final bool expense;
  final IconData icon;
  final Color iconColor;
  final Color iconBackground;

  const _MetricData(
    this.label,
    this.current,
    this.previous,
    this.expense,
    this.icon,
    this.iconColor,
    this.iconBackground,
  );
}

class _AccountMetricData {
  final String label;
  final double current;
  final double previous;
  final double difference;
  final double? percent;
  final String direction;
  final bool expense;
  const _AccountMetricData(
    this.label,
    this.current,
    this.previous,
    this.difference,
    this.percent,
    this.direction,
    this.expense,
  );
}

Color? _parseColor(String? value) {
  final hex = value?.trim().replaceFirst('#', '');
  if (hex == null || !RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
  return Color(int.parse('FF$hex', radix: 16));
}

String _colorHex(Color color) =>
    '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}';

class _AccountEditor extends StatefulWidget {
  final AccountSummaryRow? account;
  final AccountDetail? detail;
  final List<AccountSummaryRow> summaryRows;

  const _AccountEditor({this.account, this.detail, required this.summaryRows});

  @override
  State<_AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends State<_AccountEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _balanceController;
  late final TextEditingController _creditLimitController;
  late final TextEditingController _statementBalanceController;
  int? _statementBillingDay;
  int? _dueDay;
  late String _type;
  late String _icon;
  late Color _color;
  late bool _isDefault;
  int? _defaultPaymentMethodId;
  int? _linkedBankAccountId;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.account != null;

  List<AccountSummaryRow> get _savedBankAccounts => widget.summaryRows
      .where((r) => r.type == 'bank' || r.type == 'wallet' || r.type == 'cash')
      .toList();

  @override
  void initState() {
    super.initState();
    final detail = widget.detail;
    final fallbackGroup = _groups.firstWhere(
      (group) => group.type == (detail?.type ?? widget.account?.type ?? 'bank'),
      orElse: () => _groups.first,
    );
    _type = detail?.type ?? fallbackGroup.type;
    _nameController = TextEditingController(text: detail?.name ?? '');
    _balanceController = TextEditingController(
      text:
          '${_type == 'credit_card' ? (detail?.balance ?? widget.account?.currentBalance ?? 0).abs() : detail?.balance ?? widget.account?.currentBalance ?? 0}',
    );
    _creditLimitController = TextEditingController(
      text: detail?.creditLimit != null ? '${detail!.creditLimit}' : '',
    );
    _statementBalanceController = TextEditingController(
      text: detail?.lastStatementBalance != null
          ? '${detail!.lastStatementBalance}'
          : '',
    );
    _statementBillingDay = detail?.statementBillingDay;
    _dueDay = detail?.dueDay;
    _icon = detail?.icon?.trim().isNotEmpty == true
        ? detail!.icon!
        : (widget.account?.icon?.trim().isNotEmpty == true
              ? widget.account!.icon!
              : fallbackGroup.icon);
    _color =
        _parseColor(detail?.colorCode ?? widget.account?.colorCode) ??
        fallbackGroup.color;
    _isDefault = detail?.isDefault ?? widget.account?.isDefault ?? false;
    _defaultPaymentMethodId =
        detail?.defaultPaymentMethodId ??
        widget.account?.defaultPaymentMethodId;
    _linkedBankAccountId = detail?.linkedBankAccountId;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _balanceController.dispose();
    _creditLimitController.dispose();
    _statementBalanceController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final values = <String, dynamic>{
      'name': _nameController.text.trim(),
      'type': _type,
      'icon': _icon,
      'color_code': _colorHex(_color),
      'is_default': _isDefault,
    };
    if (_type != 'credit_card') {
      values['balance'] = double.parse(_balanceController.text.trim());
      values['default_payment_method_id'] = _defaultPaymentMethodId;
    } else {
      values['balance'] = -double.parse(_balanceController.text.trim()).abs();
      final creditLimit = double.tryParse(_creditLimitController.text.trim());
      if (creditLimit != null) values['credit_limit'] = creditLimit;
      final statementBalance = double.tryParse(
        _statementBalanceController.text.trim(),
      );
      if (statementBalance != null) {
        values['last_statement_balance'] = statementBalance;
      }
      values['statement_billing_day'] = _statementBillingDay;
      values['due_day'] = _dueDay;
      values['linked_bank_account_id'] = _linkedBankAccountId;
    }

    try {
      if (_editing) {
        await updateAccount(widget.account!.id, values);
      } else {
        await createAccount(values);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        10,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 42,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.line,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (_editing ? 'Custom account' : 'New account')
                              .toUpperCase(),
                          style: GoogleFonts.inter(
                            fontSize: 9.5,
                            letterSpacing: 1.1,
                            fontWeight: FontWeight.w800,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _editing ? 'Edit Account' : 'Add Account',
                          style: ink(21, weight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _editing
                              ? 'Update your account details and balance.'
                              : 'Enter the opening balance you have today.',
                          style: muted(11.5),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: _nameController,
                autofocus: !_editing,
                maxLength: 100,
                decoration: const InputDecoration(
                  labelText: 'Account name',
                  hintText: 'e.g. HDFC Savings',
                  counterText: '',
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Account name is required'
                    : null,
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: const InputDecoration(labelText: 'Account type'),
                items: _groups
                    .map(
                      (group) => DropdownMenuItem(
                        value: group.type,
                        child: Text('${group.icon}  ${group.label}'),
                      ),
                    )
                    .toList(),
                onChanged: _saving
                    ? null
                    : (value) {
                        if (value == null) return;
                        final group = _groups.firstWhere(
                          (item) => item.type == value,
                        );
                        setState(() {
                          _type = value;
                          _icon = group.icon;
                          _color = group.color;
                        });
                      },
              ),
              const SizedBox(height: 14),
              if (_type != 'credit_card') ...[
                TextFormField(
                  controller: _balanceController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Opening balance',
                    prefixText: '₹ ',
                  ),
                  validator: (value) =>
                      double.tryParse(value?.trim() ?? '') == null
                      ? 'Enter a valid opening balance'
                      : null,
                ),
                const SizedBox(height: 18),
                DropdownButtonFormField<int?>(
                  initialValue: _defaultPaymentMethodId,
                  decoration: const InputDecoration(
                    labelText: 'Default payment method',
                    hintText: 'Select a payment method',
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('None'),
                    ),
                    for (final pm in _paymentMethods)
                      DropdownMenuItem<int?>(
                        value: pm.id,
                        child: Text(pm.name),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) =>
                            setState(() => _defaultPaymentMethodId = value),
                ),
              ] else ...[
                TextFormField(
                  controller: _balanceController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Opening outstanding balance',
                    prefixText: '₹ ',
                  ),
                  validator: (value) {
                    final amount = double.tryParse(value?.trim() ?? '');
                    if (amount == null || amount < 0) {
                      return 'Enter a valid opening outstanding balance';
                    }
                    final limit = double.tryParse(
                      _creditLimitController.text.trim(),
                    );
                    return limit != null && amount > limit
                        ? 'Outstanding balance cannot exceed the credit limit'
                        : null;
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _creditLimitController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Credit limit',
                    prefixText: '₹ ',
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _statementBalanceController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Last statement balance (Optional)',
                    prefixText: '₹ ',
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<int?>(
                  initialValue: _linkedBankAccountId,
                  decoration: const InputDecoration(
                    labelText: 'Linked bill-pay bank account (Optional)',
                    hintText: 'Select bank account',
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('None (Manual payment)'),
                    ),
                    for (final acc in _savedBankAccounts)
                      DropdownMenuItem<int?>(
                        value: int.tryParse(acc.id),
                        child: Text('${acc.name} (${acc.type})'),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _linkedBankAccountId = value),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<int?>(
                  initialValue: _statementBillingDay,
                  decoration: const InputDecoration(
                    labelText: 'Statement / Billing Day (Optional)',
                    hintText: 'Select statement day',
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('No statement day set'),
                    ),
                    for (var day = 1; day <= 31; day++)
                      DropdownMenuItem<int?>(
                        value: day,
                        child: Text('$day of every month'),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _statementBillingDay = value),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<int?>(
                  initialValue: _dueDay,
                  decoration: const InputDecoration(
                    labelText: 'Payment due day',
                    hintText: 'Select due day',
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('No due day set'),
                    ),
                    for (var day = 1; day <= 31; day++)
                      DropdownMenuItem<int?>(
                        value: day,
                        child: Text('$day of every month'),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (value) => setState(() => _dueDay = value),
                ),
              ],
              const SizedBox(height: 18),
              Text('Color', style: ink(12, weight: FontWeight.w700)),
              const SizedBox(height: 9),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _colors
                    .map(
                      (color) => InkWell(
                        onTap: _saving
                            ? null
                            : () => setState(() => _color = color),
                        borderRadius: BorderRadius.circular(99),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _color == color
                                  ? AppColors.ink
                                  : Colors.transparent,
                              width: 3,
                            ),
                          ),
                          child: _color == color
                              ? const Icon(
                                  Icons.check,
                                  color: Colors.white,
                                  size: 17,
                                )
                              : null,
                        ),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 18),
              Text('Icon', style: ink(12, weight: FontWeight.w700)),
              const SizedBox(height: 9),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _icons
                    .map(
                      (icon) => InkWell(
                        onTap: _saving
                            ? null
                            : () => setState(() => _icon = icon),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: 45,
                          height: 42,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _icon == icon
                                ? AppColors.primarySoft
                                : Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _icon == icon
                                  ? AppColors.primary
                                  : AppColors.line,
                            ),
                          ),
                          child: Text(
                            icon,
                            style: const TextStyle(fontSize: 19),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 18),
              SwitchListTile.adaptive(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 3,
                ),
                value: _isDefault,
                activeThumbColor: AppColors.primary,
                tileColor: const Color(0xFFFAFAFF),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: AppColors.line),
                ),
                title: Text(
                  'Make this my default account',
                  style: ink(12, weight: FontWeight.w700),
                ),
                subtitle: Text(
                  'It will be preselected when you add a transaction.',
                  style: muted(9.5),
                ),
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _isDefault = value),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: AppColors.dangerSoft,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: AppColors.dangerInk),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                      ),
                      child: Text(
                        _saving
                            ? 'Saving…'
                            : _editing
                            ? 'Save changes'
                            : 'Add Account',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

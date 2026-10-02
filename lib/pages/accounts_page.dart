import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

class _AccountPreset {
  final String id;
  final String name;
  final String description;
  final String type;
  final String icon;
  final Color color;

  const _AccountPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.type,
    required this.icon,
    required this.color,
  });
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

const _accountPresets = [
  _AccountPreset(
    id: 'bank-account',
    name: 'Bank account',
    description: 'Savings or current account',
    type: 'bank',
    icon: '🏦',
    color: AppColors.primary,
  ),
  _AccountPreset(
    id: 'credit-card',
    name: 'Credit card',
    description: 'Track spending and repayments',
    type: 'credit_card',
    icon: '💳',
    color: Color(0xFFEF4444),
  ),
  _AccountPreset(
    id: 'cash-wallet',
    name: 'Cash wallet',
    description: 'Cash you keep on hand',
    type: 'cash',
    icon: '💵',
    color: AppColors.success,
  ),
  _AccountPreset(
    id: 'digital-wallet',
    name: 'Digital wallet',
    description: 'Online or mobile wallet',
    type: 'wallet',
    icon: '👛',
    color: Color(0xFF3B82F6),
  ),
];

const _assetAccountTypes = {'bank', 'cash', 'wallet', 'investment'};
const _liabilityAccountTypes = {'credit_card'};

class _PaymentMethod {
  final int id;
  final String name;

  const _PaymentMethod({required this.id, required this.name});
}

const _paymentMethods = [
  _PaymentMethod(id: 1, name: 'UPI'),
  _PaymentMethod(id: 3, name: 'Debit Card'),
  _PaymentMethod(id: 4, name: 'Net Banking'),
  _PaymentMethod(id: 6, name: 'Bank Transfer'),
  _PaymentMethod(id: 9, name: 'IMPS'),
  _PaymentMethod(id: 10, name: 'NEFT'),
  _PaymentMethod(id: 11, name: 'RTGS'),
  _PaymentMethod(id: 12, name: 'Cheque'),
  _PaymentMethod(id: 13, name: 'Auto Debit'),
];

const _cashPaymentMethodId = 5;
const _walletPaymentMethodId = 8;
const _investmentPaymentMethodId = 4;

int? _fixedPaymentMethodId(String accountType) => switch (accountType) {
  'cash' => _cashPaymentMethodId,
  'wallet' => _walletPaymentMethodId,
  'investment' => _investmentPaymentMethodId,
  _ => null,
};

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

  Future<void> _openAccountForm([
    AccountSummaryRow? account,
    _AccountPreset? preset,
  ]) async {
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
        borderRadius: BorderRadius.vertical(top: AppRadii.sheetRadius),
      ),
      builder: (_) => _AccountEditor(
        account: account,
        detail: detail,
        preset: preset,
        summaryRows: _visibleRows,
      ),
    );
    if (saved == true && mounted) await _load();
  }

  List<AccountSummaryRow> get _visibleRows => _summary?.rows ?? const [];

  @override
  Widget build(BuildContext context) {
    final count = _visibleRows.length;
    return AppShell(
      title: 'Accounts',
      sub: '$count ${count == 1 ? 'account' : 'accounts'}',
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
            const SizedBox(height: 22),
            _presets(),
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
              ..._groups
                  .where((group) => rows.any((row) => row.type == group.type))
                  .expand(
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
      borderRadius: AppRadii.card,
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

  Widget _presets() => FinCard(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'QUICK START',
          style: GoogleFonts.dmSans(
            fontSize: 12,
            letterSpacing: 1.1,
            fontWeight: FontWeight.w800,
            color: AppColors.primary,
          ),
        ),
        const SizedBox(height: 4),
        Text('Start with a preset', style: ink(16, weight: FontWeight.w800)),
        const SizedBox(height: 3),
        Text(
          'Choose a common account type, then add your balance and details.',
          style: muted(10.5),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 620 ? 4 : 2;
            final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _accountPresets
                  .map((preset) => _presetCard(preset, width))
                  .toList(),
            );
          },
        ),
      ],
    ),
  );

  Widget _presetCard(_AccountPreset preset, double width) => SizedBox(
    key: ValueKey(preset.id),
    width: width,
    child: Semantics(
      button: true,
      label: 'Use ${preset.name} preset',
      child: InkWell(
        onTap: () => _openAccountForm(null, preset),
        borderRadius: AppRadii.control,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: AppRadii.control,
            border: Border.all(color: AppColors.line),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: preset.color.withValues(alpha: .1),
                  borderRadius: AppRadii.control,
                ),
                child: Text(preset.icon, style: const TextStyle(fontSize: 16)),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      preset.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ink(12, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      preset.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted(12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.add, size: 17, color: AppColors.primary),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _overview(List<AccountSummaryRow> rows) {
    final assetsByType = {
      for (final group in _groups.where(
        (group) => _assetAccountTypes.contains(group.type),
      ))
        group.type: rows
            .where((row) => row.type == group.type)
            .fold<double>(
              0,
              (sum, row) =>
                  sum + (row.currentBalance > 0 ? row.currentBalance : 0),
            ),
    };
    final liabilitiesByType = {
      for (final group in _groups.where(
        (group) => _liabilityAccountTypes.contains(group.type),
      ))
        group.type: rows
            .where((row) => row.type == group.type)
            .fold<double>(
              0,
              (sum, row) =>
                  sum + (row.currentBalance < 0 ? -row.currentBalance : 0),
            ),
    };
    final maxAsset = assetsByType.values.fold<double>(
      1,
      (max, value) => value > max ? value : max,
    );
    final maxLiability = liabilitiesByType.values.fold<double>(
      1,
      (max, value) => value > max ? value : max,
    );

    return _chartCard(assetsByType, liabilitiesByType, maxAsset, maxLiability);
  }

  Widget _chartCard(
    Map<String, double> assets,
    Map<String, double> liabilities,
    double maxAsset,
    double maxLiability,
  ) => FinCard(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Tracked account balances',
          style: ink(15, weight: FontWeight.w700),
        ),
        const SizedBox(height: 3),
        Text(
          'Only accounts added to Finora are included. Loans and other debt may not appear here.',
          style: muted(12),
        ),
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, constraints) {
            final assetSection = _breakdownSection(
              'Positive balances',
              assets,
              maxAsset,
              AppColors.success,
              'No positive balances',
            );
            final liabilitySection = _breakdownSection(
              'Amounts owed',
              liabilities,
              maxLiability,
              AppColors.danger,
              'No amounts owed',
            );
            if (constraints.maxWidth >= 620) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: assetSection),
                  const SizedBox(width: 24),
                  Expanded(child: liabilitySection),
                ],
              );
            }
            return Column(
              children: [
                assetSection,
                const SizedBox(height: 18),
                liabilitySection,
              ],
            );
          },
        ),
      ],
    ),
  );

  Widget _breakdownSection(
    String title,
    Map<String, double> values,
    double maxValue,
    Color color,
    String emptyLabel,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title, style: ink(12, weight: FontWeight.w800)),
          Text(
            _currency.format(
              values.values.fold<double>(0, (sum, value) => sum + value),
            ),
            style: GoogleFonts.dmSans(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
      const SizedBox(height: 11),
      if (!values.values.any((value) => value > 0))
        Text(emptyLabel, style: muted(10.5)),
      ..._groups.where((group) => (values[group.type] ?? 0) > 0).map((group) {
        final value = values[group.type] ?? 0;
        return Padding(
          padding: const EdgeInsets.only(bottom: 11),
          child: Row(
            children: [
              SizedBox(
                width: 102,
                child: Text(
                  '${group.icon}  ${group.label}',
                  overflow: TextOverflow.ellipsis,
                  style: ink(12, weight: FontWeight.w700),
                ),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: AppRadii.pill,
                  child: LinearProgressIndicator(
                    value: value / maxValue,
                    minHeight: 8,
                    color: color,
                    backgroundColor: const Color(0xFFF1F2F7),
                  ),
                ),
              ),
              const SizedBox(width: 9),
              SizedBox(
                width: 76,
                child: Text(
                  _currency.format(value),
                  textAlign: TextAlign.right,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: value == 0 ? AppColors.muted : color,
                  ),
                ),
              ),
            ],
          ),
        );
      }),
    ],
  );

  Widget _sectionHeading() => Row(
    children: [
      Expanded(
        child: Text('Account groups', style: ink(18, weight: FontWeight.w800)),
      ),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: AppRadii.pill,
        ),
        child: Text(
          '${_visibleRows.length} ${_visibleRows.length == 1 ? 'account' : 'accounts'}',
          style: GoogleFonts.dmSans(
            fontSize: 12,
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
                    borderRadius: AppRadii.card,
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
                      Text(
                        '${rows.length} ${rows.length == 1 ? 'account' : 'accounts'}',
                        style: muted(12),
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
                style: muted(12),
              ),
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
                  borderRadius: AppRadii.control,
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
                              borderRadius: AppRadii.pill,
                            ),
                            child: Text(
                              'DEFAULT',
                              style: GoogleFonts.dmSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: AppColors.successInk,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${group.singular}${row.accountNumberLastFour == null ? '' : ' · •••• ${row.accountNumberLastFour}'} · Updated ${row.updatedAtHumanized.isEmpty ? 'recently' : row.updatedAtHumanized}',
                      style: muted(12),
                    ),
                  ],
                ),
              ),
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
                  style: muted(12),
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
        'Inflow',
        row.currentIncome,
        row.previousIncome,
        row.incomeDifference,
        row.incomeChangePercent,
        row.incomeDirection,
        false,
      ),
      _AccountMetricData(
        'Outflow',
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
        borderRadius: AppRadii.control,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(data.label, style: muted(12)),
                const SizedBox(height: 2),
                Text(
                  _currency.format(data.current),
                  style: ink(12, weight: FontWeight.w700),
                ),
                Text(
                  'Previous ${_currency.format(data.previous)}',
                  style: muted(12),
                ),
              ],
            ),
          ),
          Text(
            '$arrow ${data.difference > 0 ? '+' : ''}${_currency.format(data.difference)}\n${data.percent == null ? 'New' : '${data.percent!.abs().toStringAsFixed(1)}%'}',
            textAlign: TextAlign.right,
            style: GoogleFonts.dmSans(
              fontSize: 12,
              height: 1.4,
              fontWeight: FontWeight.w700,
              color: tone,
            ),
          ),
        ],
      ),
    );
  }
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
  final _AccountPreset? preset;
  final List<AccountSummaryRow> summaryRows;

  const _AccountEditor({
    this.account,
    this.detail,
    this.preset,
    required this.summaryRows,
  });

  @override
  State<_AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends State<_AccountEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _accountNumberLastFourController;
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
  bool get _requiresAccountNumberLastFour =>
      _type == 'bank' || _type == 'credit_card';

  List<AccountSummaryRow> get _savedBankAccounts => widget.summaryRows
      .where((r) => r.type == 'bank' || r.type == 'wallet' || r.type == 'cash')
      .toList();

  @override
  void initState() {
    super.initState();
    final detail = widget.detail;
    final preset = widget.account == null ? widget.preset : null;
    final fallbackGroup = _groups.firstWhere(
      (group) =>
          group.type ==
          (detail?.type ?? widget.account?.type ?? preset?.type ?? 'bank'),
      orElse: () => _groups.first,
    );
    _type = detail?.type ?? fallbackGroup.type;
    _nameController = TextEditingController(
      text: detail?.name ?? preset?.name ?? '',
    );
    _accountNumberLastFourController = TextEditingController(
      text: detail?.accountNumberLastFour ?? '',
    );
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
              : preset?.icon ?? fallbackGroup.icon);
    _color =
        _parseColor(detail?.colorCode ?? widget.account?.colorCode) ??
        preset?.color ??
        fallbackGroup.color;
    _isDefault = detail?.isDefault ?? widget.account?.isDefault ?? false;
    final savedPaymentMethodId =
        detail?.defaultPaymentMethodId ??
        widget.account?.defaultPaymentMethodId;
    _defaultPaymentMethodId =
        _fixedPaymentMethodId(_type) ??
        (_type == 'bank' &&
                _paymentMethods.any(
                  (method) => method.id == savedPaymentMethodId,
                )
            ? savedPaymentMethodId
            : null);
    _linkedBankAccountId = detail?.linkedBankAccountId;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _accountNumberLastFourController.dispose();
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
      'account_number_last_four':
          _requiresAccountNumberLastFour &&
              _accountNumberLastFourController.text.isNotEmpty
          ? _accountNumberLastFourController.text
          : null,
    };
    if (_type != 'credit_card') {
      values['balance'] = double.parse(_balanceController.text.trim());
      values['default_payment_method_id'] =
          _fixedPaymentMethodId(_type) ?? _defaultPaymentMethodId;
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
                    borderRadius: AppRadii.pill,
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
                          style: GoogleFonts.dmSans(
                            fontSize: 12,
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
                          style: muted(12),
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
                          _defaultPaymentMethodId =
                              _fixedPaymentMethodId(value) ??
                              (value == 'bank' &&
                                      _paymentMethods.any(
                                        (method) =>
                                            method.id ==
                                            _defaultPaymentMethodId,
                                      )
                                  ? _defaultPaymentMethodId
                                  : null);
                        });
                      },
              ),
              const SizedBox(height: 14),
              if (_requiresAccountNumberLastFour) ...[
                TextFormField(
                  controller: _accountNumberLastFourController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  decoration: InputDecoration(
                    labelText:
                        'Last 4 digits of ${_type == 'credit_card' ? 'card' : 'account'} number',
                    hintText: 'e.g. 1234',
                    helperText: 'Required to match financial SMS messages. Only these four digits are stored.',
                  ),
                  validator: (value) {
                    final digits = value?.trim() ?? '';
                    return digits.length != 4
                        ? 'Enter exactly the last 4 digits'
                        : null;
                  },
                ),
                const SizedBox(height: 14),
              ],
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
                if (_type == 'bank') ...[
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
                ],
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
                        borderRadius: AppRadii.pill,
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
                        borderRadius: AppRadii.control,
                        child: Container(
                          width: 45,
                          height: 42,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _icon == icon
                                ? AppColors.primarySoft
                                : Colors.white,
                            borderRadius: AppRadii.control,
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
                  borderRadius: AppRadii.card,
                  side: const BorderSide(color: AppColors.line),
                ),
                title: Text(
                  'Make this my default account',
                  style: ink(12, weight: FontWeight.w700),
                ),
                subtitle: Text(
                  'It will be preselected when you add a transaction.',
                  style: muted(12),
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
                    borderRadius: AppRadii.compact,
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

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../services/accounts_api.dart';
import '../state/period.dart';
import '../offline/offline_store.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';
import 'account_view_sheet.dart';
import '../constants/branding.dart';

enum _AccountsStatus { loading, ready, error }

class _AccountGroup {
  final String type;
  final String label;
  final String singular;
  final String icon;
  final Color color;
  final String description;

  const _AccountGroup(
    this.type,
    this.label,
    this.singular,
    this.icon,
    this.color,
    this.description,
  );
}

const _groups = [
  _AccountGroup(
    'bank',
    'Bank accounts',
    'Bank account',
    '🏦',
    AppColors.primary,
    'Savings or current account',
  ),
  _AccountGroup(
    'cash',
    'Cash',
    'Cash',
    '💵',
    AppColors.success,
    'Cash you keep on hand',
  ),
  _AccountGroup(
    'wallet',
    'Wallets',
    'Wallet',
    '👛',
    Color(0xFF3B82F6),
    'Online or mobile wallet',
  ),
  _AccountGroup(
    'credit_card',
    'Credit cards',
    'Credit card',
    '💳',
    Color(0xFFEF4444),
    'Track spending and repayments',
  ),
  _AccountGroup(
    'investment',
    'Investments',
    'Investment',
    '📈',
    Color(0xFFF59E0B),
    'Brokerage, funds or deposits',
  ),
];

const _presetCardHeight = 66.0;
const _creditCardType = 'credit_card';
const _upDirection = 'up';
const _downDirection = 'down';
const _flatDirection = 'flat';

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
  final _presetController = PageController();
  int _presetIndex = 0;

  void _onOfflineRefreshed() {
    if (mounted) _load();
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
    periodStore.removeListener(_onPeriodChanged);
    _presetController.dispose();
    offlineStore.refreshed.removeListener(_onOfflineRefreshed);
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
    _AccountGroup? preset,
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

  List<_AccountGroup> get _availablePresets => _groups
      .where((group) => !_visibleRows.any((row) => row.type == group.type))
      .toList();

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
            if (_availablePresets.isNotEmpty) ...[
              _presets(),
              const SizedBox(height: 10),
            ],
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
                      _groupSection(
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

  Widget _presets() {
    final presets = _availablePresets;
    final index = _presetIndex.clamp(0, presets.length - 1);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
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
                    Text(
                      'QUICK START',
                      style: GoogleFonts.dmSans(
                        fontSize: AppTextSizes.caption,
                        letterSpacing: 1.15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Start with a preset',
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
    );
  }

  Widget _presetDots(List<_AccountGroup> presets, int index) => Row(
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
                    ? presets[i].color
                    : AppColors.upgradeCardBorder,
                borderRadius: AppRadii.pill,
              ),
            ),
          ),
        ),
    ],
  );

  Widget _presetCard(_AccountGroup preset) => Semantics(
    button: true,
    label: 'Use ${preset.singular} preset',
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openAccountForm(null, preset),
        borderRadius: AppRadii.card,
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [preset.color.withValues(alpha: .1), AppColors.card],
              stops: const [0, .7],
            ),
            borderRadius: AppRadii.card,
            border: Border.all(color: preset.color.withValues(alpha: .18)),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: AppRadii.card,
                  border: Border.all(
                    color: preset.color.withValues(alpha: .14),
                  ),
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
                      preset.singular,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ink(AppTextSizes.body, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: _liabilityAccountTypes.contains(preset.type)
                                ? 'Liability'
                                : 'Asset',
                            style: textStyle(
                              AppTextSizes.small,
                              weight: FontWeight.w700,
                              color: preset.color,
                            ),
                          ),
                          TextSpan(text: ' · ${preset.description}'),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted(
                        AppTextSizes.caption,
                        weight: FontWeight.w600,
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
                  color: preset.color,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.add_rounded,
                  size: 18,
                  color: Colors.white,
                ),
              ),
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
          style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w600),
        ),
        const SizedBox(height: 3),
        Text(
          'Only accounts added to ${Branding.productName} are included. Loans and other debt may not appear here.',
          style: muted(AppTextSizes.small),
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
          Text(title, style: ink(AppTextSizes.small, weight: FontWeight.w700)),
          Text(
            _currency.format(
              values.values.fold<double>(0, (sum, value) => sum + value),
            ),
            style: textStyle(
              AppTextSizes.small,
              weight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
      const SizedBox(height: 11),
      if (!values.values.any((value) => value > 0))
        Text(emptyLabel, style: muted(AppTextSizes.caption)),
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
                  style: ink(AppTextSizes.small, weight: FontWeight.w600),
                ),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: AppRadii.pill,
                  child: LinearProgressIndicator(
                    value: value / maxValue,
                    minHeight: 8,
                    color: color,
                    backgroundColor: AppColors.trackBackground,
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
                  style: textStyle(
                    AppTextSizes.small,
                    weight: FontWeight.w600,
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

  Widget _sectionHeading() => Text(
    'Account groups',
    style: ink(AppTextSizes.title, weight: FontWeight.w700),
  );

  Widget _groupSection(_AccountGroup group, List<AccountSummaryRow> rows) {
    final total = rows.fold<double>(0, (sum, row) => sum + row.currentBalance);
    final owed = group.type == _creditCardType && total < 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  group.label.toUpperCase(),
                  style: GoogleFonts.dmSans(
                    fontSize: AppTextSizes.caption,
                    letterSpacing: 1,
                    fontWeight: FontWeight.w700,
                    color: AppColors.muted,
                  ),
                ),
              ),
              if (rows.length > 1)
                // Card balances are stored as negative numbers; show what is owed instead.
                Text(
                  owed
                      ? '${_currency.format(total.abs())} owed'
                      : _currency.format(total),
                  style: ink(
                    AppTextSizes.label,
                    weight: FontWeight.w700,
                  ).copyWith(color: owed ? AppColors.dangerInk : null),
                ),
            ],
          ),
        ),
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _accountItem(group, rows[i]),
        ],
      ],
    );
  }

  Future<void> _openAccountSheet(
    _AccountGroup group,
    AccountSummaryRow row,
  ) async {
    final action = await showAccountSheet(
      context,
      accountId: row.id,
      header: _accountHeader(group, row),
    );
    if (!mounted) return;
    if (action == AccountSheetAction.edit) {
      await _openAccountForm(row);
    } else if (action == AccountSheetAction.changed) {
      await _load();
    }
  }

  Widget _accountHeader(
    _AccountGroup group,
    AccountSummaryRow row, {
    bool loading = false,
  }) {
    final color = _parseColor(row.colorCode) ?? group.color;
    final icon = row.icon?.trim().isNotEmpty == true ? row.icon! : group.icon;
    final isCard = row.type == _creditCardType;
    // Card balances are stored as negative numbers; show the outstanding amount.
    final balance = isCard
        ? (-row.currentBalance).clamp(0, double.infinity).toDouble()
        : row.currentBalance;
    final subtitle = [
      if (row.accountNumberLastFour != null)
        '•••• ${row.accountNumberLastFour}',
      if (isCard && row.availableCredit != null)
        '${_currency.format(row.availableCredit)} available',
    ].join(' · ');
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color,
            borderRadius: AppRadii.control,
          ),
          child: Text(
            icon,
            style: const TextStyle(fontSize: AppTextSizes.title),
          ),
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
                      row.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ink(AppTextSizes.body, weight: FontWeight.w700),
                    ),
                  ),
                  if (row.isDefault) ...[
                    const SizedBox(width: 6),
                    Text(
                      '• Default',
                      style: textStyle(
                        AppTextSizes.small,
                        weight: FontWeight.w600,
                        color: AppColors.successInk,
                      ),
                    ),
                  ],
                ],
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: muted(AppTextSizes.small),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              _currency.format(balance),
              style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w700)
                  .copyWith(
                    color: isCard && balance > 0 ? AppColors.dangerInk : null,
                  ),
            ),
            if (loading)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else
              _balanceChange(row, isCard),
          ],
        ),
      ],
    );
  }

  Widget _accountItem(_AccountGroup group, AccountSummaryRow row) {
    final isCard = row.type == _creditCardType;
    final loading = _loadingEditId == row.id;
    return FinCard(
      padding: EdgeInsets.zero,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: loading ? null : () => _openAccountSheet(group, row),
          borderRadius: AppRadii.card,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _accountHeader(group, row, loading: loading),
                const Divider(height: 22, color: AppColors.line),
                Row(
                  children: [
                    Expanded(
                      child: _flow(
                        'In',
                        row.currentIncome,
                        AppColors.successInk,
                      ),
                    ),
                    Container(width: 1, height: 16, color: AppColors.line),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _flow(
                        'Out',
                        row.currentExpense,
                        AppColors.dangerInk,
                      ),
                    ),
                    if (isCard && row.currentBalance < 0)
                      TextButton(
                        onPressed: () => Navigator.of(context).pushNamed(
                          '/transaction-add',
                          arguments: {
                            'type': 'transfer',
                            'accountId': row.linkedBankAccountId,
                            'destinationType': 'ACCOUNT',
                            'destinationId': row.id,
                            'amount': -row.currentBalance,
                          },
                        ),
                        child: const Text('Pay card'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Change vs the previous period; hidden when there is nothing to compare.
  Widget _balanceChange(AccountSummaryRow row, bool isCard) {
    final percent = row.balanceChangePercent;
    if (percent == null || row.balanceDirection == _flatDirection) {
      return const SizedBox.shrink();
    }
    // A falling card balance means more is owed, so the arrow is flipped.
    final rising = isCard
        ? row.balanceDirection == _downDirection
        : row.balanceDirection == _upDirection;
    final good = isCard ? !rising : rising;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        '${rising ? '↑' : '↓'} ${percent.abs().toStringAsFixed(1)}% vs prev',
        style: textStyle(
          AppTextSizes.small,
          weight: FontWeight.w600,
          color: good ? AppColors.successInk : AppColors.dangerInk,
        ),
      ),
    );
  }

  Widget _flow(String label, double amount, Color tone) => Text.rich(
    TextSpan(
      children: [
        TextSpan(text: '$label  ', style: muted(AppTextSizes.small)),
        TextSpan(
          text: _currency.format(amount),
          style: ink(
            AppTextSizes.label,
            weight: FontWeight.w600,
          ).copyWith(color: amount > 0 ? tone : null),
        ),
      ],
    ),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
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
  final _AccountGroup? preset;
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
      text: detail?.name ?? preset?.singular ?? '',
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
                            fontSize: AppTextSizes.small,
                            letterSpacing: 1.1,
                            fontWeight: FontWeight.w700,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _editing ? 'Edit Account' : 'Add Account',
                          style: ink(
                            AppTextSizes.titleLarge,
                            weight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _editing
                              ? 'Update your account details and balance.'
                              : 'Enter the opening balance you have today.',
                          style: muted(AppTextSizes.small),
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
                        'Last 4 digits of ${_type == 'credit_card' ? 'card' : 'account'} number (optional)',
                    hintText: 'e.g. 1234',
                    helperText: 'Helps you tell similar accounts apart.',
                  ),
                  validator: (value) {
                    final digits = value?.trim() ?? '';
                    return digits.isNotEmpty && digits.length != 4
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
              Text(
                'Color',
                style: ink(AppTextSizes.small, weight: FontWeight.w600),
              ),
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
              Text(
                'Icon',
                style: ink(AppTextSizes.small, weight: FontWeight.w600),
              ),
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
                            style: const TextStyle(
                              fontSize: AppTextSizes.titleLarge,
                            ),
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
                tileColor: AppColors.surfaceSubtle,
                shape: RoundedRectangleBorder(
                  borderRadius: AppRadii.card,
                  side: const BorderSide(color: AppColors.line),
                ),
                title: Text(
                  'Make this my default account',
                  style: ink(AppTextSizes.small, weight: FontWeight.w600),
                ),
                subtitle: Text(
                  'It will be preselected when you add a transaction.',
                  style: muted(AppTextSizes.small),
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

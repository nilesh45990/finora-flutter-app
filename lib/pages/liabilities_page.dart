import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../constants/liabilities.dart';
import '../services/dashboard_api.dart'
    show TxnItem, fetchAccountTransactions, formatCurrency;
import '../services/liabilities_api.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';
import '../widgets/filter_controls.dart';
import '../widgets/search_filter_bar.dart';
import '../widgets/selection_controls.dart';

enum _LiabilityStatus { loading, ready, error }

const _orderedGroups = [
  'Due soon',
  'Loans',
  'Credit cards & reusable credit',
  'Installments',
  'Other debt',
  'Paid off',
  'Closed',
];
const _dueSoonDays = 7;

final _shortDate = DateFormat('d MMM');
final _longDate = DateFormat('d MMM yyyy');

DateTime? _parseDate(String? value) {
  if (value == null || value.isEmpty) return null;
  final iso = DateTime.tryParse(value);
  if (iso != null) return iso;
  final pieces = value.split('-');
  if (pieces.length != 3) return null;
  return DateTime.tryParse('${pieces[2]}-${pieces[1]}-${pieces[0]}');
}

DateTime? _effectiveDueDate(Liability item) {
  final explicit = _parseDate(item.nextDueDate);
  if (explicit != null) {
    var due = DateTime(explicit.year, explicit.month, explicit.day, 23, 59, 59);
    final now = DateTime.now();
    while (due.isBefore(now) && item.paymentFrequency != 'FLEXIBLE') {
      final year = due.year + (item.paymentFrequency == 'YEARLY' ? 1 : 0);
      final month = due.month + (item.paymentFrequency == 'MONTHLY' ? 1 : 0);
      final lastDay = DateTime(year, month + 1, 0).day;
      due = DateTime(year, month, explicit.day.clamp(1, lastDay), 23, 59, 59);
    }
    return due;
  }
  final day = item.dueDay;
  if (day == null) return null;
  final now = DateTime.now();
  final lastDay = DateTime(now.year, now.month + 1, 0).day;
  var due = DateTime(now.year, now.month, day.clamp(1, lastDay), 23, 59, 59);
  if (due.isBefore(now)) {
    final nextLastDay = DateTime(now.year, now.month + 2, 0).day;
    due = DateTime(
      now.year,
      now.month + 1,
      day.clamp(1, nextLastDay),
      23,
      59,
      59,
    );
  }
  return due;
}

bool _isDueSoon(Liability item) {
  if (item.status != 'ACTIVE') return false;
  final due = _effectiveDueDate(item);
  final now = DateTime.now();
  final cutoff = DateTime(
    now.year,
    now.month,
    now.day + _dueSoonDays,
    23,
    59,
    59,
  );
  return due != null && !due.isAfter(cutoff);
}

String _groupName(Liability item) {
  if (item.status == 'PAID_OFF') return 'Paid off';
  if (item.status != 'ACTIVE') return 'Closed';
  if (_isDueSoon(item)) return 'Due soon';
  return switch (item.repaymentModel) {
    'AMORTIZED' => 'Loans',
    'REVOLVING' => 'Credit cards & reusable credit',
    'INSTALLMENT' => 'Installments',
    _ => 'Other debt',
  };
}

bool _isLinkedCard(Liability item) =>
    item.liabilityType == 'CREDIT_CARD' && item.linkedAccountId != null;

bool _isLinkedCardEmi(Liability item) =>
    isLinkedCreditCardEmi(item.liabilityType, item.linkedAccountId);

String _dueLabel(Liability item, {bool includeYear = false}) {
  final due = _effectiveDueDate(item);
  if (due != null) return (includeYear ? _longDate : _shortDate).format(due);
  return _isLinkedCardEmi(item) ? 'Awaiting statement' : 'Not set';
}

String _dueTimingLabel(Liability item) {
  final due = _effectiveDueDate(item);
  if (due == null) return 'Date not set';
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final dueDay = DateTime(due.year, due.month, due.day);
  final days = dueDay.difference(today).inDays;
  if (days == 0) return 'Due today';
  if (days == 1) return 'Due tomorrow';
  return 'Due in $days days';
}

String _paymentActionLabel() => 'Record payment';

IconData _paymentActionIcon(Liability item) =>
    _isLinkedCard(item) ? Icons.credit_card_outlined : Icons.create_rounded;

class LiabilitiesPage extends StatefulWidget {
  const LiabilitiesPage({super.key});

  @override
  State<LiabilitiesPage> createState() => _LiabilitiesPageState();
}

class _LiabilitiesPageState extends State<LiabilitiesPage> {
  final _searchController = TextEditingController();
  Timer? _searchDebounce;
  _LiabilityStatus _status = _LiabilityStatus.loading;
  List<Liability> _liabilities = const [];
  LiabilityStats? _stats;
  String? _error;
  String _statusFilter = 'ACTIVE';
  String _typeFilter = 'ALL';
  bool _dueSoon = false;
  String _search = '';
  int _generation = 0;
  Map<int, List<TxnItem>> _cardTransactions = const {};
  bool _cardActivityLoading = false;
  String? _cardActivityError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _status = _LiabilityStatus.loading;
      _error = null;
      _cardActivityLoading = true;
      _cardActivityError = null;
      _cardTransactions = const {};
    });
    try {
      final results = await Future.wait<Object>([
        getLiabilities(),
        getLiabilityStats(),
      ]);
      if (!mounted || generation != _generation) return;
      setState(() {
        _liabilities = results[0] as List<Liability>;
        _stats = results[1] as LiabilityStats;
        _status = _LiabilityStatus.ready;
      });
      final accountIds = _liabilities
          .where(_isLinkedCard)
          .map((item) => item.linkedAccountId!)
          .toSet();
      final entries = await Future.wait(
        accountIds.map(
          (accountId) async => MapEntry(
            accountId,
            await fetchAccountTransactions(relatedAccountId: accountId),
          ),
        ),
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _cardTransactions = Map.fromEntries(entries);
        _cardActivityLoading = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        if (_liabilities.isNotEmpty) {
          _cardActivityError = '$error';
          _cardActivityLoading = false;
        } else {
          _error = '$error';
          _status = _LiabilityStatus.error;
        }
      });
    }
  }

  List<Liability> get _filtered => _liabilities.where((item) {
    if (_statusFilter != 'ALL' && item.status != _statusFilter) return false;
    if (_typeFilter != 'ALL' && item.liabilityType != _typeFilter) return false;
    if (_dueSoon && !_isDueSoon(item)) return false;
    final query = _search.toLowerCase();
    return query.isEmpty ||
        '${item.name} ${item.lenderName ?? ''} ${item.linkedAccountName ?? ''}'
            .toLowerCase()
            .contains(query);
  }).toList();

  int get _filterCount =>
      (_statusFilter != 'ACTIVE' ? 1 : 0) +
      (_typeFilter != 'ALL' ? 1 : 0) +
      (_dueSoon ? 1 : 0);

  List<LiabilityPreset> get _availablePresets => liabilityPresets
      .where(
        (preset) => !_liabilities.any(
          (item) => item.liabilityType == preset.liabilityType,
        ),
      )
      .toList();

  void _onSearchChanged(String value) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => _search = value.trim());
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    setState(() => _search = '');
  }

  void _clearFilters() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {
      _search = '';
      _statusFilter = 'ACTIVE';
      _typeFilter = 'ALL';
      _dueSoon = false;
    });
  }

  Future<void> _showFilters() async {
    var status = _statusFilter;
    var type = _typeFilter;
    var dueSoon = _dueSoon;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => AppFilterSheet(
          title: 'Filter loans and debt',
          onReset: () => setSheetState(() {
            status = 'ACTIVE';
            type = 'ALL';
            dueSoon = false;
          }),
          onApply: () => Navigator.of(sheetContext).pop(true),
          onCancel: () => Navigator.of(sheetContext).pop(false),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppFilterSectionLabel('Status'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in const [
                    ('ACTIVE', 'Active'),
                    ('PAID_OFF', 'Paid off'),
                    ('CLOSED', 'Closed'),
                    ('ALL', 'All'),
                  ])
                    AppFilterChoice(
                      label: option.$2,
                      selected: status == option.$1,
                      onSelected: () => setSheetState(() => status = option.$1),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              const AppFilterSectionLabel('Type of loan or debt'),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: type,
                isExpanded: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.category_outlined),
                ),
                items: [
                  const DropdownMenuItem(
                    value: 'ALL',
                    child: Text('All types'),
                  ),
                  ...liabilityTypeOptions.map(
                    (option) => DropdownMenuItem(
                      value: option.value,
                      child: AppDropdownOption(
                        label: option.label,
                        glyph: option.icon,
                        fallbackIcon: Icons.credit_card_outlined,
                      ),
                    ),
                  ),
                ],
                onChanged: (value) =>
                    setSheetState(() => type = value ?? 'ALL'),
              ),
              const SizedBox(height: 8),
              AppFilterSwitch(
                label: 'Due soon',
                subtitle: 'Due within the next $_dueSoonDays days',
                value: dueSoon,
                onChanged: (value) => setSheetState(() => dueSoon = value),
              ),
            ],
          ),
        ),
      ),
    );
    if (applied != true || !mounted) return;
    setState(() {
      _statusFilter = status;
      _typeFilter = type;
      _dueSoon = dueSoon;
    });
  }

  Future<void> _openEditor([Liability? liability, String? presetId]) async {
    final saved = await Navigator.of(context).pushNamed(
      liability == null ? '/liability-add' : '/liability-edit',
      arguments:
          liability ?? (presetId == null ? null : {'presetId': presetId}),
    );
    if (saved == true && mounted) await _load();
  }

  Future<void> _openPayment(Liability item) async {
    final paymentAmount = item.regularPaymentAmount ?? item.minimumPayment;
    final changed = await Navigator.of(context).pushNamed(
      '/transaction-add',
      arguments: {
        'type': 'expense',
        'destinationType': 'LIABILITY',
        'destinationId': item.id,
        if (paymentAmount != null && paymentAmount > 0) 'amount': paymentAmount,
      },
    );
    if (changed == true && mounted) await _load();
  }

  Future<void> _openCardStatementPayment(
    Liability card,
    List<Liability> emis,
  ) async {
    final linkedAccountId = card.linkedAccountId;
    if (linkedAccountId == null) return;
    final totalDue = creditCardStatementTotalDue(
      revolvingBalance: card.currentBalance,
      monthlyInstallments: emis
          .where((item) => item.status == 'ACTIVE')
          .map(
            (item) => item.currentInstallmentDue
                .clamp(0, item.currentBalance)
                .toDouble(),
          ),
    );
    if (totalDue <= 0) return;
    final changed = await Navigator.of(context).pushNamed(
      '/transaction-add',
      arguments: {
        'type': 'expense',
        'destinationType': 'LIABILITY',
        'destinationId': card.id,
        'amount': totalDue,
      },
    );
    if (changed == true && mounted) await _load();
  }

  Future<void> _showDetails(Liability item) async {
    LiabilityDetails? details;
    if (!item.isAccountProjection) {
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()),
      );
      try {
        details = await getLiability(item.id);
      } catch (error) {
        if (mounted) {
          Navigator.of(context).pop();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not load debt details: $error')),
          );
        }
        return;
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    }
    if (!mounted) return;
    final action = await showModalBottomSheet<_DetailAction>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _LiabilityDetailsSheet(
        item: details?.liability ?? item,
        details: details,
      ),
    );
    if (!mounted || action == null) return;
    if (action == _DetailAction.edit) {
      await _openEditor(details?.liability ?? item);
    } else if (action == _DetailAction.payment) {
      await _openPayment(details?.liability ?? item);
    } else {
      await _finishLiability(details?.liability ?? item, action);
    }
  }

  Future<void> _finishLiability(Liability item, _DetailAction action) async {
    final paidOff = action == _DetailAction.paidOff;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          paidOff ? 'Mark as fully paid?' : 'Stop tracking this debt?',
        ),
        content: Text(
          paidOff
              ? 'This records a balance adjustment of ${formatCurrency(-item.currentBalance)}.'
              : 'This stops tracking the debt without changing the amount still owed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(paidOff ? 'Mark fully paid' : 'Stop tracking'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      if (paidOff && item.currentBalance > 0) {
        await adjustLiability(
          item.id,
          -item.currentBalance,
          'Marked as paid off',
        );
      } else if (!paidOff) {
        await closeLiability(item.id);
      }
      if (mounted) await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update this debt: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Loans & Debt',
    sub: 'Everything you owe, in one place',
    selectedId: 'liabilities',
    body: Stack(
      children: [
        RefreshIndicator(
          onRefresh: _load,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.only(top: 8, bottom: 14),
                sliver: SliverToBoxAdapter(child: _summary()),
              ),
              if (_status == _LiabilityStatus.ready &&
                  _availablePresets.isNotEmpty)
                SliverToBoxAdapter(child: _presets()),
              SliverPersistentHeader(
                pinned: true,
                delegate: PinnedFilterHeaderDelegate(
                  height: 60,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: SearchFilterBar(
                    controller: _searchController,
                    hintText: 'Search loan, debt, bank or person',
                    filterTooltip: 'Filter loans and debt',
                    activeFilterCount: _filterCount,
                    onChanged: _onSearchChanged,
                    onClear: _clearSearch,
                    onFilterPressed: _showFilters,
                  ),
                ),
              ),
              ..._content(),
              const SliverToBoxAdapter(child: SizedBox(height: 104)),
            ],
          ),
        ),
        Positioned(
          right: 20,
          bottom: 20,
          child: FloatingActionButton(
            onPressed: _openEditor,
            tooltip: 'Add loan or debt',
            child: const Icon(Icons.add_rounded),
          ),
        ),
      ],
    ),
  );

  Widget _summary() {
    final stats = _stats;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth >= 760
            ? (constraints.maxWidth - 36) / 4
            : (constraints.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _SummaryCard(
              width: width,
              label: 'Total outstanding',
              value: formatCurrency(stats?.totalOutstanding),
              note: stats == null
                  ? 'Loading debt summary…'
                  : '${stats.activeCount} active loans or debts',
              icon: Icons.account_balance_wallet_outlined,
              tone: AppColors.primary,
            ),
            _SummaryCard(
              width: width,
              label: 'Monthly EMI obligation',
              value: formatCurrency(stats?.dueThisMonth),
              note: 'Active EMIs due this month',
              icon: Icons.event_outlined,
              tone: AppColors.warning,
            ),
            _SummaryCard(
              width: width,
              label: 'Expected monthly payments',
              value: formatCurrency(stats?.monthlyCommitted),
              note: 'Regular and minimum payments',
              icon: Icons.payments_outlined,
              tone: AppColors.info,
            ),
            _SummaryCard(
              width: width,
              label: 'Interest this month',
              value: formatCurrency(stats?.interestPaidThisMonth),
              note: 'From recorded payments',
              icon: Icons.percent_rounded,
              tone: AppColors.success,
            ),
          ],
        );
      },
    );
  }

  Widget _presets() => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Container(
      padding: const EdgeInsets.fromLTRB(15, 15, 15, 16),
      decoration: BoxDecoration(
        color: AppColors.upgradeCardBackground,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.upgradeCardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'QUICK START',
                      style: GoogleFonts.dmSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Start with a preset',
                      style: GoogleFonts.dmSans(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: AppRadii.pill,
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Text(
                  '${_availablePresets.length} available',
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            'Choose the closest match, then tell us how much you owe.',
            style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.bodyText),
          ),
          const SizedBox(height: 13),
          SizedBox(
            height: 116,
            child: ListView.separated(
              clipBehavior: Clip.none,
              physics: const BouncingScrollPhysics(),
              scrollDirection: Axis.horizontal,
              itemCount: _availablePresets.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) =>
                  _presetCard(_availablePresets[index]),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _presetCard(LiabilityPreset preset) => Semantics(
    button: true,
    label: 'Use ${preset.name} preset',
    child: Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openEditor(null, preset.id),
        borderRadius: AppRadii.card,
        child: Ink(
          width: 166,
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: AppRadii.card,
            border: Border.all(color: AppColors.loginPurpleBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: AppRadii.card,
                    ),
                    child: Text(
                      preset.icon,
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
                  const Spacer(),
                  const Icon(
                    Icons.add_circle_rounded,
                    size: 23,
                    color: AppColors.primary,
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Text(
                preset.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                preset.description,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  List<Widget> _content() {
    if (_status == _LiabilityStatus.loading && _liabilities.isEmpty) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (_status == _LiabilityStatus.error && _liabilities.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: DashboardEmpty(
            icon: Icons.cloud_off_rounded,
            title: 'Could not load loans and debt',
            description: _error ?? 'Please try again.',
            actionLabel: 'Try again',
            onAction: _load,
          ),
        ),
      ];
    }
    final filtered = _filtered;
    final creditCardGroups = _liabilities
        .where(_isLinkedCard)
        .map(
          (card) => (
            card: card,
            emis: _liabilities
                .where(
                  (item) =>
                      _isLinkedCardEmi(item) &&
                      item.linkedAccountId == card.linkedAccountId,
                )
                .toList(),
          ),
        )
        .where(
          (group) =>
              filtered.any((item) => item.id == group.card.id) ||
              group.emis.any(
                (emi) => filtered.any((item) => item.id == emi.id),
              ),
        )
        .toList();
    final groupedIds = <int>{
      for (final group in creditCardGroups) group.card.id,
      for (final group in creditCardGroups)
        for (final emi in group.emis) emi.id,
    };
    final otherFiltered = filtered
        .where((item) => !groupedIds.contains(item.id))
        .toList();
    if (creditCardGroups.isEmpty && otherFiltered.isEmpty) {
      final hasFilters = _filterCount > 0 || _search.isNotEmpty;
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: DashboardEmpty(
            icon: Icons.receipt_long_outlined,
            title: hasFilters
                ? 'No matching loans or debt'
                : 'No loans or debt added',
            description: hasFilters ? 'Try changing or clearing your filters.' : 'Track loans, credit cards, BNPL, taxes, bills owed, and personal debt.',
            actionLabel: hasFilters ? 'Clear filters' : 'Add loan or debt',
            onAction: hasFilters ? _clearFilters : _openEditor,
          ),
        ),
      ];
    }
    final widgets = <Widget>[];
    if (_error != null) {
      widgets.add(
        SliverPadding(
          padding: const EdgeInsets.only(top: 12),
          sliver: SliverToBoxAdapter(
            child: _InlineError(message: _error!, onRetry: _load),
          ),
        ),
      );
    }
    if (creditCardGroups.isNotEmpty) {
      widgets.add(
        SliverPadding(
          padding: const EdgeInsets.only(top: 20, bottom: 9),
          sliver: SliverToBoxAdapter(
            child: _GroupHeading(
              title: 'Credit cards',
              count: creditCardGroups.length,
            ),
          ),
        ),
      );
      widgets.add(
        SliverList.separated(
          itemCount: creditCardGroups.length,
          separatorBuilder: (_, _) => const SizedBox(height: 14),
          itemBuilder: (context, index) {
            final group = creditCardGroups[index];
            return _CreditCardPanel(
              card: group.card,
              emis: group.emis,
              transactions:
                  _cardTransactions[group.card.linkedAccountId] ?? const [],
              activityLoading: _cardActivityLoading,
              activityError: _cardActivityError,
              onDetails: _showDetails,
              onRecordPayment: () =>
                  _openCardStatementPayment(group.card, group.emis),
              onTransactions: () =>
                  Navigator.of(context).pushNamed('/transactions'),
            );
          },
        ),
      );
    }
    for (final group in _orderedGroups) {
      final items = otherFiltered
          .where((item) => _groupName(item) == group)
          .toList();
      if (items.isEmpty) continue;
      widgets.add(
        SliverPadding(
          padding: const EdgeInsets.only(top: 20, bottom: 9),
          sliver: SliverToBoxAdapter(
            child: _GroupHeading(title: group, count: items.length),
          ),
        ),
      );
      widgets.add(
        SliverLayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.crossAxisExtent >= 800 ? 2 : 1;
            Widget buildCard(int index, {required bool fillHeight}) =>
                _LiabilityCard(
                  item: items[index],
                  fillHeight: fillHeight,
                  onTap: () => _showDetails(items[index]),
                  onPayment: () => _openPayment(items[index]),
                );
            if (columns == 1) {
              return SliverList.separated(
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (_, index) => buildCard(index, fillHeight: false),
              );
            }
            return SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                mainAxisExtent: 238,
              ),
              itemCount: items.length,
              itemBuilder: (_, index) => buildCard(index, fillHeight: true),
            );
          },
        ),
      );
    }
    return widgets;
  }
}

class _GroupHeading extends StatelessWidget {
  final String title;
  final int count;
  const _GroupHeading({required this.title, required this.count});

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(
        title,
        style: GoogleFonts.dmSans(
          fontSize: 17,
          fontWeight: FontWeight.w800,
          color: AppColors.ink,
        ),
      ),
      const SizedBox(width: 8),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: AppColors.primarySoft,
          borderRadius: AppRadii.pill,
        ),
        child: Text(
          '$count',
          style: GoogleFonts.dmSans(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.primaryStrong,
          ),
        ),
      ),
    ],
  );
}

class _CardDue {
  final String kind;
  final String name;
  final double amount;
  final Liability item;
  const _CardDue({
    required this.kind,
    required this.name,
    required this.amount,
    required this.item,
  });
}

class _CreditCardPanel extends StatelessWidget {
  final Liability card;
  final List<Liability> emis;
  final List<TxnItem> transactions;
  final bool activityLoading;
  final String? activityError;
  final Future<void> Function(Liability item) onDetails;
  final VoidCallback onRecordPayment;
  final VoidCallback onTransactions;

  const _CreditCardPanel({
    required this.card,
    required this.emis,
    required this.transactions,
    required this.activityLoading,
    required this.activityError,
    required this.onDetails,
    required this.onRecordPayment,
    required this.onTransactions,
  });

  @override
  Widget build(BuildContext context) {
    final activeEmis = emis.where((item) => item.status == 'ACTIVE').toList();
    final emiOutstanding = activeEmis.fold<double>(
      0,
      (sum, item) => sum + item.currentBalance,
    );
    final monthlyEmi = activeEmis.fold<double>(
      0,
      (sum, item) =>
          sum +
          item.currentInstallmentDue.clamp(0, item.currentBalance).toDouble(),
    );
    final totalOutstanding = card.currentBalance + emiOutstanding;
    final dueNow = creditCardStatementTotalDue(
      revolvingBalance: card.currentBalance,
      monthlyInstallments: activeEmis.map(
        (item) =>
            item.currentInstallmentDue.clamp(0, item.currentBalance).toDouble(),
      ),
    );
    final availableCredit = card.creditLimit == null
        ? null
        : (card.creditLimit! - totalOutstanding).clamp(0, double.infinity);
    final utilization = card.creditLimit == null || card.creditLimit == 0
        ? null
        : (totalOutstanding / card.creditLimit!).clamp(0, 1).toDouble();
    final dues = <_CardDue>[
      if (card.currentBalance > 0)
        _CardDue(
          kind: 'Statement',
          name: 'Statement balance',
          amount: card.currentBalance,
          item: card,
        ),
      if ((card.minimumPayment ?? 0) > 0)
        _CardDue(
          kind: 'Minimum',
          name: 'Minimum amount due',
          amount: card.minimumPayment!,
          item: card,
        ),
      for (final emi in activeEmis)
        _CardDue(
          kind: 'EMI',
          name: emi.name,
          amount: emi.currentInstallmentDue
              .clamp(0, emi.currentBalance)
              .toDouble(),
          item: emi,
        ),
    ];

    return FinCard(
      padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: AppRadii.card,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(totalOutstanding, dueNow, emiOutstanding),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final width = (constraints.maxWidth - 10) / 2;
                      return Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          _metric(
                            width,
                            'Card purchases still unpaid',
                            formatCurrency(card.currentBalance),
                          ),
                          _metric(
                            width,
                            'Available credit',
                            availableCredit == null
                                ? 'Not set'
                                : formatCurrency(availableCredit),
                          ),
                          _metric(width, 'Next due date', _dueLabel(card)),
                          _metric(
                            width,
                            'Monthly EMI',
                            formatCurrency(monthlyEmi),
                          ),
                        ],
                      );
                    },
                  ),
                  if (utilization != null) ...[
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: AppRadii.pill,
                      child: LinearProgressIndicator(
                        value: utilization,
                        minHeight: 6,
                        backgroundColor: AppColors.trackBackground,
                        color: AppColors.warning,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${(utilization * 100).round()}% of credit limit used',
                          style: GoogleFonts.dmSans(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                        Text(
                          'Limit ${formatCurrency(card.creditLimit)}',
                          style: GoogleFonts.dmSans(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: dues.isEmpty ? null : onRecordPayment,
                          icon: const Icon(Icons.add_card_rounded, size: 18),
                          label: const Text('Record payment'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => onDetails(card),
                          child: const Text('Card details'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            _subsection(
              kicker: 'INSTALLMENT PLANS',
              title: 'EMIs on this card',
              count: emis.length,
              child: emis.isEmpty
                  ? _empty('No EMI plans are linked to this card.')
                  : Column(
                      children: [
                        for (var index = 0; index < emis.length; index++) ...[
                          _emiRow(emis[index]),
                          if (index < emis.length - 1)
                            const Divider(height: 1, color: AppColors.line),
                        ],
                      ],
                    ),
            ),
            _subsection(
              kicker: 'PAYMENT CALENDAR',
              title: 'All card dues',
              count: dues.length,
              child: dues.isEmpty
                  ? _empty('There are no active card or EMI dues.')
                  : Column(
                      children: [
                        for (var index = 0; index < dues.length; index++) ...[
                          _dueRow(dues[index]),
                          if (index < dues.length - 1)
                            const Divider(height: 1, color: AppColors.line),
                        ],
                      ],
                    ),
            ),
            _subsection(
              kicker: 'CARD LEDGER',
              title: 'Transactions',
              count: transactions.length,
              child: activityLoading
                  ? _empty('Loading card transactions…')
                  : activityError != null
                  ? _empty('Card transactions could not be loaded.')
                  : transactions.isEmpty
                  ? _empty('No transactions recorded for this card yet.')
                  : Column(
                      children: [
                        for (
                          var index = 0;
                          index < transactions.length;
                          index++
                        ) ...[
                          _activityRow(transactions[index]),
                          if (index < transactions.length - 1)
                            const Divider(height: 1, color: AppColors.line),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(
    double total,
    double dueNow,
    double emiOutstanding,
  ) => Container(
    padding: const EdgeInsets.all(18),
    decoration: const BoxDecoration(
      gradient: LinearGradient(colors: [Color(0xFFF7FBFE), Color(0xFFEAF4FB)]),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: AppRadii.card,
                border: Border.all(color: AppColors.loginPurpleBorder),
              ),
              child: const Icon(
                Icons.credit_card_rounded,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'CREDIT CARD · ${card.status.replaceAll('_', ' ')}',
                    style: GoogleFonts.dmSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    card.name,
                    style: GoogleFonts.dmSans(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                  Text(
                    '${card.lenderName?.isNotEmpty == true && card.lenderName != card.name ? card.lenderName! : 'Reusable credit account'}${card.accountNumberLastFour?.isNotEmpty == true ? ' · •••• ${card.accountNumberLastFour}' : ''}',
                    style: GoogleFonts.dmSans(
                      fontSize: 12,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _headerTotal(
                'TOTAL OUTSTANDING',
                total,
                '${formatCurrency(card.currentBalance)} card purchases · ${formatCurrency(emiOutstanding)} EMI amount',
              ),
            ),
            Container(width: 1, height: 56, color: AppColors.loginPurpleBorder),
            Expanded(
              child: _headerTotal(
                'DUE NOW',
                dueNow,
                'Purchases + this month’s EMI',
                highlight: true,
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _headerTotal(
    String label,
    double value,
    String note, {
    bool highlight = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          label,
          style: GoogleFonts.dmSans(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: AppColors.muted,
          ),
        ),
        const SizedBox(height: 3),
        FittedBox(
          child: Text(
            formatCurrency(value),
            style: GoogleFonts.dmSans(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: highlight ? AppColors.primaryStrong : AppColors.ink,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          note,
          maxLines: 2,
          textAlign: TextAlign.right,
          style: GoogleFonts.dmSans(
            fontSize: 12,
            height: 1.3,
            color: AppColors.muted,
          ),
        ),
      ],
    ),
  );

  Widget _metric(double width, String label, String value) => Container(
    width: width,
    padding: const EdgeInsets.all(11),
    decoration: BoxDecoration(
      color: const Color(0xFFFAFAFE),
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.dmSans(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
      ],
    ),
  );

  Widget _subsection({
    required String kicker,
    required String title,
    required int count,
    required Widget child,
  }) => Container(
    margin: const EdgeInsets.only(top: 16),
    padding: const EdgeInsets.fromLTRB(16, 15, 16, 4),
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: AppColors.line)),
    ),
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
                    kicker,
                    style: GoogleFonts.dmSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    title,
                    style: GoogleFonts.dmSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                ],
              ),
            ),
            _CountBadge(count: count),
          ],
        ),
        const SizedBox(height: 10),
        child,
      ],
    ),
  );

  Widget _emiRow(Liability emi) {
    final progress = emi.originalAmount == null || emi.originalAmount == 0
        ? 0.0
        : (1 - emi.currentBalance / emi.originalAmount!).clamp(0, 1).toDouble();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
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
                      emi.name,
                      style: GoogleFonts.dmSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${emi.status.replaceAll('_', ' ')} · Due ${_dueLabel(emi)}',
                      style: GoogleFonts.dmSans(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatCurrency(emi.currentBalance),
                    style: GoogleFonts.dmSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    emi.regularPaymentAmount == null
                        ? 'Flexible'
                        : '${formatCurrency(emi.regularPaymentAmount)}/month',
                    style: GoogleFonts.dmSans(
                      fontSize: 12,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
              IconButton(
                onPressed: () => onDetails(emi),
                tooltip: 'EMI details',
                icon: const Icon(Icons.chevron_right_rounded, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: progress,
            minHeight: 5,
            borderRadius: AppRadii.pill,
            backgroundColor: AppColors.trackBackground,
            color: AppColors.success,
          ),
          const SizedBox(height: 4),
          Text(
            '${emi.installmentsPaid}/${emi.tenureMonths ?? '—'} paid',
            style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
          ),
        ],
      ),
    );
  }

  Widget _dueRow(_CardDue due) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 11),
    child: Row(
      children: [
        _DueBadge(kind: due.kind),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                due.name,
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '${_dueLabel(due.item, includeYear: true)} · ${_dueTimingLabel(due.item)}',
                style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              formatCurrency(due.amount),
              style: GoogleFonts.dmSans(
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              due.kind == 'Minimum' ? 'Payment option' : 'Amount due',
              style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _activityRow(TxnItem transaction) {
    final incoming =
        transaction.destinationType == 'LIABILITY' ||
        (transaction.type == 'transfer' &&
            transaction.destinationType == 'ACCOUNT' &&
            transaction.destinationId == '${card.linkedAccountId}');
    final label = transaction.destinationType == 'LIABILITY'
        ? 'EMI payment · ${transaction.destinationName.isEmpty ? 'Debt' : transaction.destinationName}'
        : incoming
        ? 'Statement payment'
        : transaction.type == 'expense'
        ? (transaction.categoryName.isEmpty
              ? 'Card purchase'
              : transaction.categoryName)
        : 'Card transfer';
    final date = DateTime.tryParse(transaction.date);
    return InkWell(
      onTap: onTransactions,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            CircleAvatar(
              radius: 15,
              backgroundColor: incoming
                  ? AppColors.successSoft
                  : AppColors.dangerSoft,
              child: Icon(
                incoming ? Icons.south_west_rounded : Icons.north_east_rounded,
                size: 16,
                color: incoming ? AppColors.successInk : AppColors.dangerInk,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    transaction.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.dmSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '$label${date == null ? '' : ' · ${_longDate.format(date)}'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.dmSans(
                      fontSize: 12,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              '${incoming ? '+' : '−'}${formatCurrency(transaction.amount)}',
              style: GoogleFonts.dmSans(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: incoming ? AppColors.successInk : AppColors.dangerInk,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _empty(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Text(
      text,
      style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
    ),
  );
}

class _DueBadge extends StatelessWidget {
  final String kind;
  const _DueBadge({required this.kind});
  @override
  Widget build(BuildContext context) {
    final emi = kind == 'EMI';
    final minimum = kind == 'Minimum';
    final color = emi
        ? AppColors.info
        : minimum
        ? AppColors.primary
        : AppColors.warning;
    final soft = emi
        ? AppColors.infoSoft
        : minimum
        ? AppColors.primarySoft
        : AppColors.warningSoft;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(color: soft, borderRadius: AppRadii.pill),
      child: Text(
        kind.toUpperCase(),
        style: GoogleFonts.dmSans(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  final int count;
  const _CountBadge({required this.count});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: const Color(0xFFF0F1F5),
      borderRadius: AppRadii.pill,
    ),
    child: Text(
      '$count',
      style: GoogleFonts.dmSans(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: AppColors.muted,
      ),
    ),
  );
}

class _SummaryCard extends StatelessWidget {
  final double width;
  final String label;
  final String value;
  final String note;
  final IconData icon;
  final Color tone;
  const _SummaryCard({
    required this.width,
    required this.label,
    required this.value,
    required this.note,
    required this.icon,
    required this.tone,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: FinCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.muted,
                  ),
                ),
              ),
              Icon(icon, size: 18, color: tone),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.dmSans(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            note,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
          ),
        ],
      ),
    ),
  );
}

class _LiabilityCard extends StatelessWidget {
  final Liability item;
  final bool fillHeight;
  final VoidCallback onTap;
  final VoidCallback onPayment;
  const _LiabilityCard({
    required this.item,
    required this.fillHeight,
    required this.onTap,
    required this.onPayment,
  });

  @override
  Widget build(BuildContext context) {
    final type = liabilityTypeFor(item.liabilityType);
    final progress = item.originalAmount != null && item.originalAmount! > 0
        ? (1 - item.currentBalance / item.originalAmount!)
              .clamp(0, 1)
              .toDouble()
        : item.creditLimit != null && item.creditLimit! > 0
        ? (item.currentBalance / item.creditLimit!).clamp(0, 1).toDouble()
        : null;
    final utilization = item.originalAmount == null && item.creditLimit != null;
    final due = _effectiveDueDate(item);
    final payment = item.regularPaymentAmount ?? item.minimumPayment;
    return FinCard(
      padding: const EdgeInsets.all(17),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: AppRadii.card,
                ),
                child: Text(type.icon, style: const TextStyle(fontSize: 20)),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.dmSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      item.lenderName?.isNotEmpty == true
                          ? item.lenderName!
                          : type.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.dmSans(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatCurrency(item.currentBalance),
                style: GoogleFonts.dmSans(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
          if (progress != null) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: AppRadii.pill,
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 7,
                backgroundColor: AppColors.trackBackground,
                color: utilization ? AppColors.warning : AppColors.success,
              ),
            ),
            const SizedBox(height: 5),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${(progress * 100).round()}% ${utilization ? 'of limit used' : 'repaid'}',
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    color: AppColors.muted,
                  ),
                ),
                Text(
                  'of ${formatCurrency(utilization ? item.creditLimit! : item.originalAmount!)}',
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ],
          if (fillHeight) const Spacer() else const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _CardFact(
                  label: 'Next due',
                  value: due == null
                      ? isLinkedCreditCardEmi(
                              item.liabilityType,
                              item.linkedAccountId,
                            )
                            ? 'Awaiting statement'
                            : 'Not set'
                      : _shortDate.format(due),
                ),
              ),
              Expanded(
                child: _CardFact(
                  label: 'Payment',
                  value: payment == null ? 'Flexible' : formatCurrency(payment),
                ),
              ),
              Expanded(
                child: _CardFact(
                  label:
                      isLinkedCreditCardEmi(
                        item.liabilityType,
                        item.linkedAccountId,
                      )
                      ? 'Instalments'
                      : 'Status',
                  value:
                      isLinkedCreditCardEmi(
                            item.liabilityType,
                            item.linkedAccountId,
                          ) &&
                          item.tenureMonths != null
                      ? '${item.installmentsPaid}/${item.tenureMonths} paid'
                      : item.isAccountProjection
                      ? 'Linked card'
                      : item.status.replaceAll('_', ' ').toLowerCase(),
                ),
              ),
            ],
          ),
          const Divider(height: 24),
          Row(
            children: [
              if (item.status == 'ACTIVE')
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onPayment,
                    icon: Icon(_paymentActionIcon(item), size: 18),
                    label: Text(
                      _paymentActionLabel(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: AppRadii.card,
                      ),
                    ),
                  ),
                ),
              if (item.status == 'ACTIVE') const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onTap,
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('Preview'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    foregroundColor: AppColors.primaryStrong,
                    side: const BorderSide(color: AppColors.loginPurpleBorder),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CardFact extends StatelessWidget {
  final String label;
  final String value;
  const _CardFact({required this.label, required this.value});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
      ),
      const SizedBox(height: 3),
      Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.dmSans(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
        ),
      ),
    ],
  );
}

class _InlineError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _InlineError({required this.message, required this.onRetry});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.dangerSoft,
      borderRadius: AppRadii.card,
    ),
    child: Row(
      children: [
        const Icon(Icons.error_outline, color: AppColors.danger),
        const SizedBox(width: 8),
        Expanded(child: Text(message)),
        TextButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    ),
  );
}

enum _DetailAction { edit, payment, paidOff, close }

class _LiabilityDetailsSheet extends StatelessWidget {
  final Liability item;
  final LiabilityDetails? details;
  const _LiabilityDetailsSheet({required this.item, required this.details});
  bool get _canFinish =>
      !item.isAccountProjection &&
      item.liabilityType != 'CREDIT_CARD' &&
      !isLinkedCreditCardEmi(item.liabilityType, item.linkedAccountId) &&
      item.status == 'ACTIVE';
  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: .9,
    minChildSize: .62,
    maxChildSize: .96,
    builder: (context, controller) => Column(
      children: [
        Expanded(
          child: ListView(
            controller: controller,
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            children: [
              _hero(),
              const SizedBox(height: 24),
              _sectionHeading(
                icon: Icons.grid_view_rounded,
                title: 'Loan or debt details',
              ),
              const SizedBox(height: 10),
              _detailGrid(),
              if (details != null) ...[
                const SizedBox(height: 24),
                _sectionHeading(
                  icon: Icons.donut_small_rounded,
                  title: 'Payment breakdown',
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _AllocationMetric(
                        label: 'Borrowed amount',
                        value: details!.principalTotal,
                        icon: Icons.account_balance_wallet_outlined,
                        tone: AppColors.primary,
                        background: AppColors.primarySoft,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _AllocationMetric(
                        label: 'Interest',
                        value: details!.interestTotal,
                        icon: Icons.percent_rounded,
                        tone: AppColors.warning,
                        background: AppColors.warningSoft,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _AllocationMetric(
                        label: 'Fees',
                        value: details!.feeTotal,
                        icon: Icons.receipt_long_outlined,
                        tone: AppColors.info,
                        background: AppColors.infoSoft,
                      ),
                    ),
                  ],
                ),
                if (details!.payments.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  _sectionHeading(
                    icon: Icons.history_rounded,
                    title: 'Recent payments',
                    trailing: '${details!.payments.length} recorded',
                  ),
                  const SizedBox(height: 10),
                  _historyCard(
                    children: [
                      for (
                        var index = 0;
                        index < details!.payments.take(5).length;
                        index++
                      ) ...[
                        _paymentRow(context, details!.payments[index]),
                        if (index < details!.payments.take(5).length - 1)
                          const Divider(
                            height: 1,
                            indent: 58,
                            color: AppColors.line,
                          ),
                      ],
                    ],
                  ),
                ],
                if (details!.adjustments.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  _sectionHeading(
                    icon: Icons.tune_rounded,
                    title: 'Balance adjustments',
                  ),
                  const SizedBox(height: 10),
                  _historyCard(
                    children: [
                      for (
                        var index = 0;
                        index < details!.adjustments.take(5).length;
                        index++
                      ) ...[
                        _adjustmentRow(context, details!.adjustments[index]),
                        if (index < details!.adjustments.take(5).length - 1)
                          const Divider(
                            height: 1,
                            indent: 58,
                            color: AppColors.line,
                          ),
                      ],
                    ],
                  ),
                ],
              ],
              if (item.notes?.isNotEmpty == true) ...[
                const SizedBox(height: 24),
                _sectionHeading(icon: Icons.notes_rounded, title: 'Notes'),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: AppRadii.card,
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: Text(
                    item.notes!,
                    style: GoogleFonts.dmSans(
                      fontSize: 13,
                      height: 1.5,
                      color: AppColors.bodyText,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        _actionBar(context),
      ],
    ),
  );
  Widget _hero() {
    final type = liabilityTypeFor(item.liabilityType);
    final repaid = item.originalAmount != null && item.originalAmount! > 0
        ? (1 - item.currentBalance / item.originalAmount!)
              .clamp(0, 1)
              .toDouble()
        : null;
    final utilization = item.creditLimit != null && item.creditLimit! > 0
        ? (item.currentBalance / item.creditLimit!).clamp(0, 1).toDouble()
        : null;
    final progress = repaid ?? utilization;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: AppRadii.card,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.balanceGradientStart, AppColors.primaryStrong],
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: .2),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .16),
                  borderRadius: AppRadii.card,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: .18),
                  ),
                ),
                child: Text(type.icon, style: const TextStyle(fontSize: 22)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      type.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.dmSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: .7),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.dmSans(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .15),
                  borderRadius: AppRadii.pill,
                ),
                child: Text(
                  item.isAccountProjection
                      ? 'LINKED CARD'
                      : item.status.replaceAll('_', ' '),
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .45,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Text(
            'OUTSTANDING BALANCE',
            style: GoogleFonts.dmSans(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: .7,
              color: Colors.white.withValues(alpha: .65),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            formatCurrency(item.currentBalance),
            style: GoogleFonts.dmSans(
              fontSize: 30,
              height: 1.1,
              fontWeight: FontWeight.w800,
              letterSpacing: -.8,
              color: Colors.white,
            ),
          ),
          if (progress != null) ...[
            const SizedBox(height: 18),
            ClipRRect(
              borderRadius: AppRadii.pill,
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 7,
                backgroundColor: Colors.white.withValues(alpha: .18),
                color: repaid != null
                    ? AppColors.balancePositive
                    : AppColors.warningSoft,
              ),
            ),
            const SizedBox(height: 7),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${(progress * 100).round()}% ${repaid != null ? 'repaid' : 'of limit used'}',
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: .78),
                  ),
                ),
                Text(
                  'of ${formatCurrency(repaid != null ? item.originalAmount! : item.creditLimit!)}',
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: .68),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionHeading({
    required IconData icon,
    required String title,
    String? trailing,
  }) => Row(
    children: [
      Icon(icon, size: 18, color: AppColors.primary),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          title,
          style: GoogleFonts.dmSans(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
      ),
      if (trailing != null)
        Text(
          trailing,
          style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
        ),
    ],
  );
  Widget _detailGrid() {
    final due = _effectiveDueDate(item);
    final rows = [
      (
        icon: Icons.category_outlined,
        label: 'Type',
        value: liabilityTypeFor(item.liabilityType).label,
      ),
      (
        icon: Icons.sync_alt_rounded,
        label: 'How it is repaid',
        value: _repaymentLabel(item.repaymentModel),
      ),
      (
        icon: Icons.event_repeat_outlined,
        label: 'Payment schedule',
        value: _readable(item.paymentFrequency),
      ),
      (
        icon: Icons.account_balance_outlined,
        label: 'Bank or person owed',
        value: item.lenderName?.isNotEmpty == true
            ? item.lenderName!
            : 'Not set',
      ),
      (
        icon: Icons.percent_rounded,
        label: 'Yearly interest rate (APR)',
        value: item.interestRate == null
            ? 'Not set'
            : '${item.interestRate!.toStringAsFixed(2)}%',
      ),
      (
        icon: Icons.payments_outlined,
        label: 'Regular payment',
        value: item.regularPaymentAmount != null || item.minimumPayment != null
            ? formatCurrency(item.regularPaymentAmount ?? item.minimumPayment!)
            : 'Flexible',
      ),
      (
        icon: Icons.calendar_view_month_rounded,
        label: 'Tenure',
        value: item.tenureMonths == null
            ? 'Not set'
            : '${item.tenureMonths} months',
      ),
      (
        icon: Icons.event_outlined,
        label: 'Next due',
        value: due == null
            ? isLinkedCreditCardEmi(item.liabilityType, item.linkedAccountId)
                  ? 'Awaiting statement'
                  : 'Not set'
            : DateFormat('d MMM y').format(due),
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final row in rows)
              SizedBox(
                width: width,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 86),
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: AppRadii.card,
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: AppRadii.control,
                        ),
                        child: Icon(
                          row.icon,
                          size: 16,
                          color: AppColors.primaryStrong,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              row.label,
                              style: GoogleFonts.dmSans(
                                fontSize: 12,
                                color: AppColors.muted,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              row.value,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.dmSans(
                                fontSize: 12,
                                height: 1.25,
                                fontWeight: FontWeight.w700,
                                color: AppColors.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _historyCard({required List<Widget> children}) => Container(
    decoration: BoxDecoration(
      color: AppColors.card,
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.cardBorder),
    ),
    child: Column(children: children),
  );
  Widget _paymentRow(BuildContext context, LiabilityPayment payment) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    child: Row(
      children: [
        Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: AppColors.successSoft,
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.south_west_rounded,
            color: AppColors.successInk,
            size: 18,
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                formatCurrency(payment.paymentAmount),
                style: GoogleFonts.dmSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                payment.paymentDate > 0
                    ? DateFormat('d MMM y').format(
                        DateTime.fromMillisecondsSinceEpoch(
                          payment.paymentDate,
                        ),
                      )
                    : 'Payment',
                style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              formatCurrency(payment.balanceAfter),
              style: GoogleFonts.dmSans(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.bodyText,
              ),
            ),
            Text(
              'remaining',
              style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ),
      ],
    ),
  );
  Widget _adjustmentRow(
    BuildContext context,
    LiabilityAdjustment adjustment,
  ) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    child: Row(
      children: [
        Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: AppColors.warningSoft,
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.tune_rounded,
            color: AppColors.warning,
            size: 18,
          ),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${adjustment.amountDelta > 0 ? '+' : ''}${formatCurrency(adjustment.amountDelta)}',
                style: GoogleFonts.dmSans(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                adjustment.reason,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
              ),
            ],
          ),
        ),
        Text(
          formatCurrency(adjustment.balanceAfter),
          style: GoogleFonts.dmSans(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.bodyText,
          ),
        ),
      ],
    ),
  );
  Widget _actionBar(BuildContext context) => Material(
    color: AppColors.card,
    elevation: 14,
    shadowColor: const Color(0x24211D35),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (item.status == 'ACTIVE')
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () =>
                          Navigator.pop(context, _DetailAction.payment),
                      icon: Icon(_paymentActionIcon(item), size: 18),
                      label: Text(
                        _paymentActionLabel(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                      ),
                    ),
                  ),
                if (item.status == 'ACTIVE' && !item.isAccountProjection)
                  const SizedBox(width: 10),
                if (!item.isAccountProjection)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          Navigator.pop(context, _DetailAction.edit),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Edit details'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        foregroundColor: AppColors.primaryStrong,
                        side: const BorderSide(
                          color: AppColors.loginPurpleBorder,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: AppRadii.card,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (_canFinish) ...[
              const SizedBox(height: 9),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          Navigator.pop(context, _DetailAction.paidOff),
                      icon: const Icon(Icons.check_circle_outline, size: 18),
                      label: const Text('Mark fully paid'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        foregroundColor: AppColors.successInk,
                        side: BorderSide(
                          color: AppColors.success.withValues(alpha: .38),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: AppRadii.card,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          Navigator.pop(context, _DetailAction.close),
                      icon: const Icon(Icons.block_outlined, size: 18),
                      label: const Text('Stop tracking'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        foregroundColor: AppColors.dangerInk,
                        side: BorderSide(
                          color: AppColors.danger.withValues(alpha: .32),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: AppRadii.card,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    ),
  );
  String _readable(String value) {
    final words = value.toLowerCase().replaceAll('_', ' ').split(' ');
    return words
        .where((word) => word.isNotEmpty)
        .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
        .join(' ');
  }

  String _repaymentLabel(String value) => switch (value) {
    'AMORTIZED' => 'Regular loan payments',
    'REVOLVING' => 'Reusable credit',
    'INSTALLMENT' => 'Fixed instalments',
    _ => 'Track amount owed',
  };
}

class _AllocationMetric extends StatelessWidget {
  final String label;
  final double value;
  final IconData icon;
  final Color tone;
  final Color background;
  const _AllocationMetric({
    required this.label,
    required this.value,
    required this.icon,
    required this.tone,
    required this.background,
  });
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: background.withValues(alpha: .62),
      borderRadius: AppRadii.card,
      border: Border.all(color: tone.withValues(alpha: .1)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: tone),
        const SizedBox(height: 10),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
        ),
        const SizedBox(height: 3),
        Text(
          formatCurrency(value),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.dmSans(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
      ],
    ),
  );
}

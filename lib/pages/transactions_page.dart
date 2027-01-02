import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../utils/haptics.dart';
import '../services/auth_api.dart';
import '../services/dashboard_api.dart';
import '../services/liabilities_api.dart';
import '../state/period.dart';
import '../offline/offline_store.dart';
import '../offline/offline_sync.dart';
import '../theme/app_colors.dart';
import '../widgets/category_picker.dart';
import '../widgets/loading_skeleton.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';
import '../widgets/search_filter_bar.dart';
import '../widgets/selection_controls.dart';
import 'transaction_view_sheet.dart';

enum _TxnStatus { loading, ready, empty, error }

const int _pageSize = 30;
const String _liabilityDestinationType = 'LIABILITY';

class TransactionsPage extends StatefulWidget {
  const TransactionsPage({super.key});

  @override
  State<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends State<TransactionsPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  _TxnStatus _status = _TxnStatus.loading;
  String? _error;

  List<TxnItem> _txns = const [];
  int _total = 0;
  bool _isLoadingMore = false;
  bool _hasMore = true;
  bool _hasLoadedOnce = false;
  int _loadGeneration = 0;

  final _scrollCtrl = ScrollController();
  final _searchCtrl = TextEditingController();
  Timer? _searchDebounce;

  /// Shows entries from every period that still need a category or an account.
  bool _needsReview = false;
  int _needsReviewCount = 0;
  String _activeType = 'all';
  String _categoryFilter = '';
  String _accountFilter = '';
  String _fromAccountFilter = '';
  String _destinationTypeFilter = '';
  String _destinationFilter = '';
  String _searchQuery = '';

  List<CategoryOption> _categories = const [];
  List<AccountOption> _accounts = const [];
  List<GoalOption> _goals = const [];
  List<Liability> _liabilities = const [];
  DashboardSummary? _summary;
  bool _summaryLoading = true;
  int _summaryLoadGeneration = 0;

  void _onOfflineRefreshed() {
    if (mounted) _refresh(quiet: true);
  }

  @override
  void initState() {
    super.initState();
    offlineStore.refreshed.addListener(_onOfflineRefreshed);
    unawaited(checkLedgerRevision());
    _loadFilterOptions();
    _loadSummary();
    _loadNeedsReviewCount();
    _load(reset: true);
    _scrollCtrl.addListener(_onScroll);
    periodStore.addListener(_onPeriodChanged);
  }

  @override
  void dispose() {
    periodStore.removeListener(_onPeriodChanged);
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _scrollCtrl.dispose();
    offlineStore.refreshed.removeListener(_onOfflineRefreshed);
    super.dispose();
  }

  Future<void> _loadFilterOptions() async {
    try {
      final cats = await fetchCategories();
      final accts = await fetchAccounts();
      List<GoalOption> goals = [];
      List<Liability> liabilities = [];
      try {
        goals = await fetchGoalOptions().timeout(const Duration(seconds: 3));
      } catch (_) {
        // Linked goals are unavailable offline.
      }
      try {
        liabilities = await getLiabilities().timeout(
          const Duration(seconds: 3),
        );
      } catch (_) {
        // Linked liabilities are unavailable offline.
      }
      if (!mounted) return;
      setState(() {
        _categories = cats;
        _accounts = accts;
        _goals = goals;
        _liabilities = liabilities;
      });
    } catch (_) {}
  }

  Future<void> _loadNeedsReviewCount() async {
    try {
      final count = await fetchNeedsReviewCount();
      if (mounted) setState(() => _needsReviewCount = count);
    } catch (_) {
      // Keep the last count; the list reports its own loading errors.
    }
  }

  void _toggleNeedsReview() {
    setState(() => _needsReview = !_needsReview);
    _load(reset: true);
  }

  /// Set [quiet] to keep the current figures visible until new ones arrive.
  Future<void> _loadSummary({bool quiet = false}) async {
    final generation = ++_summaryLoadGeneration;
    setState(() => _summaryLoading = !quiet || _summary == null);
    try {
      final summary = await fetchSummary(period: periodStore.value);
      if (!mounted || generation != _summaryLoadGeneration) return;
      setState(() {
        _summary = summary;
        _summaryLoading = false;
      });
    } catch (_) {
      if (!mounted || generation != _summaryLoadGeneration) return;
      setState(() => _summaryLoading = false);
    }
  }

  void _onPeriodChanged() {
    _searchDebounce?.cancel();
    if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
    unawaited(_refresh());
  }

  Future<void> _load({bool reset = false}) async {
    final generation = reset ? ++_loadGeneration : _loadGeneration;
    if (reset) {
      if (!mounted) return;
      setState(() {
        _status = _TxnStatus.loading;
        _error = null;
        _hasMore = true;
      });
    }
    try {
      final period = periodStore.value;
      final offset = reset ? 0 : _txns.length;
      final result = await fetchTransactions(
        period: _needsReview ? null : period,
        limit: _pageSize,
        offset: offset,
        includeHeld: true,
        needsReview: _needsReview,
        type: _activeType,
        category: _categoryFilter,
        account: _accountFilter,
        fromAccount: _fromAccountFilter,
        destinationType: _destinationTypeFilter,
        destination: _destinationFilter,
        search: _searchQuery.isEmpty ? null : _searchQuery,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _hasLoadedOnce = true;
        _status = result.total == 0 ? _TxnStatus.empty : _TxnStatus.ready;
        _error = null;
        if (reset) {
          _txns = result.items;
        } else {
          _txns.addAll(result.items);
        }
        _total = result.total;
        _hasMore = result.hasMore;
      });
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _hasLoadedOnce = true;
        _status = _TxnStatus.error;
        _error = '$e';
      });
    }
  }

  void _onScroll() {
    if (!_scrollCtrl.hasClients) return;
    final position = _scrollCtrl.position;
    if (position.pixels >= position.maxScrollExtent - 200 &&
        !_isLoadingMore &&
        _hasMore &&
        _status == _TxnStatus.ready) {
      setState(() => _isLoadingMore = true);
      _load().whenComplete(() {
        if (mounted) setState(() => _isLoadingMore = false);
      });
    }
  }

  Future<void> _refresh({bool quiet = false}) async {
    await Future.wait([
      _load(reset: true),
      _loadSummary(quiet: quiet),
      _loadNeedsReviewCount(),
    ]);
  }

  void _clearFilters() {
    setState(() {
      _needsReview = false;
      _activeType = 'all';
      _categoryFilter = '';
      _accountFilter = '';
      _fromAccountFilter = '';
      _destinationTypeFilter = '';
      _destinationFilter = '';
      _searchQuery = '';
      _searchCtrl.clear();
    });
    _load(reset: true);
    _loadSummary();
  }

  Future<void> _viewTxn(TxnItem txn) async {
    final action = await showTransactionSheet(context, txn: txn);
    if (action == TxnSheetAction.deleted) _showDeletedSnackBar(txn.id);
    if (action == TxnSheetAction.edited || action == TxnSheetAction.deleted) {
      await _refresh();
    }
  }

  void _showDeletedSnackBar(String id) {
    AppHaptics.destructive();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Transaction deleted'),
        action: SnackBarAction(label: 'Undo', onPressed: () => _undoDelete(id)),
      ),
    );
  }

  Future<void> _undoDelete(String id) async {
    try {
      await restoreTransaction(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Transaction restored')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Undo failed: $e')));
    }
    if (mounted) await _refresh();
  }

  Future<void> _addTransaction() async {
    final result = await Navigator.of(context).pushNamed('/transaction-add');
    if (result == true && mounted) await _refresh();
  }

  void _onSearchChanged(String value) {
    setState(() => _searchQuery = value.trim());
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _load(reset: true);
    });
  }

  Future<bool?> _confirmDelete(TxnItem txn) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
        title: Text(
          'Delete transaction?',
          style: GoogleFonts.dmSans(fontWeight: FontWeight.w600),
        ),
        content: Text(
          kDeleteTransactionMessage,
          style: textStyle(AppTextSizes.label, color: AppColors.muted),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(
              'Cancel',
              style: GoogleFonts.dmSans(color: AppColors.muted),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              'Delete',
              style: GoogleFonts.dmSans(
                color: AppColors.dangerInk,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _doDelete(TxnItem txn) async {
    try {
      await deleteTransaction(txn.id);
      if (!mounted) return;
      _showDeletedSnackBar(txn.id);
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Delete failed: $e')));
      await _load(reset: true);
    }
  }

  String _periodLabel() {
    return _needsReview ? 'All time' : periodStore.value.label;
  }

  bool get _hasActiveFilters =>
      _needsReview ||
      _activeType != 'all' ||
      _categoryFilter.isNotEmpty ||
      _accountFilter.isNotEmpty ||
      _fromAccountFilter.isNotEmpty ||
      _destinationTypeFilter.isNotEmpty ||
      _destinationFilter.isNotEmpty ||
      _searchQuery.isNotEmpty;

  int get _advancedFilterCount =>
      (_activeType == 'transfer' ? 1 : 0) +
      (_categoryFilter.isNotEmpty ? 1 : 0) +
      (_accountFilter.isNotEmpty ? 1 : 0) +
      (_fromAccountFilter.isNotEmpty ? 1 : 0) +
      (_destinationTypeFilter.isNotEmpty ? 1 : 0) +
      (_destinationFilter.isNotEmpty ? 1 : 0);

  String _categoryName(String id) =>
      _categories
          .where((category) => category.id.toString() == id)
          .map((category) => category.displayName)
          .firstOrNull ??
      'Category';

  String _accountName(String id) =>
      _accounts
          .where((account) => account.id.toString() == id)
          .map((account) => account.name)
          .firstOrNull ??
      'Account';

  String _goalName(String id) =>
      _goals
          .where((goal) => goal.id.toString() == id)
          .map((goal) => goal.name)
          .firstOrNull ??
      'Goal';

  String _liabilityName(String id) =>
      _liabilities
          .where((liability) => liability.id.toString() == id)
          .map((liability) => liability.name)
          .firstOrNull ??
      'Debt';

  void _setTypeFilter(String type) {
    if (_activeType == type) return;
    setState(() {
      _activeType = type;
      _categoryFilter = '';
      _accountFilter = '';
      _fromAccountFilter = '';
      _destinationTypeFilter = '';
      _destinationFilter = '';
    });
    _load(reset: true);
  }

  Future<void> _showFilters() async {
    var draftType = _activeType;
    var draftCategory = _categoryFilter;
    var draftAccount = _accountFilter;
    var draftFromAccount = _fromAccountFilter;
    var draftDestinationType = _destinationTypeFilter;
    var draftDestination = _destinationFilter;

    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppRadii.sheetRadius),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final isTransfer = draftType == 'transfer';
          final availableCategories = draftType == 'all'
              ? _categories.where((category) => category.isSelectable).toList()
              : isTransfer
              ? <CategoryOption>[]
              : _categories
                    .where(
                      (category) =>
                          category.type == draftType && category.isSelectable,
                    )
                    .toList();

          void resetDraft() {
            setSheetState(() {
              draftType = 'all';
              draftCategory = '';
              draftAccount = '';
              draftFromAccount = '';
              draftDestinationType = '';
              draftDestination = '';
            });
          }

          return Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 8,
              bottom: 16 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.fieldBorder,
                        borderRadius: AppRadii.pill,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      TextButton(
                        onPressed: resetDraft,
                        child: Text(
                          'Reset',
                          style: textStyle(
                            AppTextSizes.label,
                            weight: FontWeight.w600,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          'Filters',
                          textAlign: TextAlign.center,
                          style: textStyle(
                            AppTextSizes.title,
                            weight: FontWeight.w600,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close filters',
                        onPressed: () => Navigator.of(sheetContext).pop(false),
                        icon: const Icon(Icons.close, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('Transaction type', style: _filterSectionLabelStyle()),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final option in const [
                        ('all', 'All'),
                        ('expense', 'Expenses'),
                        ('income', 'Income'),
                        ('transfer', 'Transfers'),
                      ])
                        ChoiceChip(
                          label: Text(option.$2),
                          selected: draftType == option.$1,
                          onSelected: (_) {
                            setSheetState(() {
                              draftType = option.$1;
                              draftCategory = '';
                              draftAccount = '';
                              draftFromAccount = '';
                              draftDestinationType = '';
                              draftDestination = '';
                            });
                          },
                          showCheckmark: false,
                          selectedColor: AppColors.primarySoft,
                          side: BorderSide(
                            color: draftType == option.$1
                                ? AppColors.primary
                                : AppColors.fieldBorder,
                          ),
                          labelStyle: textStyle(
                            AppTextSizes.small,
                            weight: FontWeight.w600,
                            color: draftType == option.$1
                                ? AppColors.primaryStrong
                                : AppColors.fieldLabel,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (!isTransfer) ...[
                    Text('Category', style: _filterSectionLabelStyle()),
                    const SizedBox(height: 8),
                    AppCategoryPickerField(
                      value: draftCategory,
                      label: null,
                      includeAll: true,
                      showType: draftType == 'all',
                      categories: [
                        for (final category in availableCategories)
                          AppCategoryOption(
                            id: '${category.id}',
                            name: category.name,
                            type: category.type,
                            group: category.parentName,
                            icon: categoryIcon(category.icon),
                          ),
                      ],
                      onChanged: (value) =>
                          setSheetState(() => draftCategory = value ?? ''),
                    ),
                    const SizedBox(height: 16),
                    Text('Account', style: _filterSectionLabelStyle()),
                    const SizedBox(height: 8),
                    _sheetDropdown(
                      value: draftAccount,
                      hint: 'All accounts',
                      icon: Icons.account_balance_outlined,
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('All accounts'),
                        ),
                        ..._accounts.map(
                          (account) => DropdownMenuItem(
                            value: account.id.toString(),
                            child: AppDropdownOption(
                              label: account.name,
                              glyph: account.icon,
                              fallbackIcon:
                                  Icons.account_balance_wallet_outlined,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (value) =>
                          setSheetState(() => draftAccount = value ?? ''),
                    ),
                  ] else ...[
                    Text('From account', style: _filterSectionLabelStyle()),
                    const SizedBox(height: 8),
                    _sheetDropdown(
                      value: draftFromAccount,
                      hint: 'All source accounts',
                      icon: Icons.call_made,
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('All source accounts'),
                        ),
                        ..._accounts.map(
                          (account) => DropdownMenuItem(
                            value: account.id.toString(),
                            child: AppDropdownOption(
                              label: account.name,
                              glyph: account.icon,
                              fallbackIcon:
                                  Icons.account_balance_wallet_outlined,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (value) =>
                          setSheetState(() => draftFromAccount = value ?? ''),
                    ),
                    const SizedBox(height: 16),
                    Text('Destination type', style: _filterSectionLabelStyle()),
                    const SizedBox(height: 8),
                    _sheetDropdown(
                      value: draftDestinationType,
                      hint: 'All destinations',
                      icon: Icons.flag_outlined,
                      items: const [
                        DropdownMenuItem(
                          value: '',
                          child: Text('All destinations'),
                        ),
                        DropdownMenuItem(
                          value: 'ACCOUNT',
                          child: Text('Account'),
                        ),
                        DropdownMenuItem(value: 'GOAL', child: Text('Goal')),
                        DropdownMenuItem(
                          value: _liabilityDestinationType,
                          child: Text('Debt'),
                        ),
                      ],
                      onChanged: (value) {
                        setSheetState(() {
                          draftDestinationType = value ?? '';
                          draftDestination = '';
                        });
                      },
                    ),
                    if (draftDestinationType.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Text(
                        draftDestinationType == 'ACCOUNT'
                            ? 'Destination account'
                            : draftDestinationType == 'GOAL'
                            ? 'Destination goal'
                            : 'Destination debt',
                        style: _filterSectionLabelStyle(),
                      ),
                      const SizedBox(height: 8),
                      _sheetDropdown(
                        value: draftDestination,
                        hint: draftDestinationType == 'ACCOUNT'
                            ? 'All destination accounts'
                            : draftDestinationType == 'GOAL'
                            ? 'All destination goals'
                            : 'All debts',
                        icon: draftDestinationType == 'ACCOUNT'
                            ? Icons.account_balance_outlined
                            : draftDestinationType == 'GOAL'
                            ? Icons.track_changes_outlined
                            : Icons.receipt_long_outlined,
                        items: [
                          DropdownMenuItem(
                            value: '',
                            child: Text(
                              draftDestinationType == 'ACCOUNT'
                                  ? 'All destination accounts'
                                  : draftDestinationType == 'GOAL'
                                  ? 'All destination goals'
                                  : 'All debts',
                            ),
                          ),
                          if (draftDestinationType == 'ACCOUNT')
                            ..._accounts.map(
                              (account) => DropdownMenuItem(
                                value: account.id.toString(),
                                child: AppDropdownOption(
                                  label: account.name,
                                  glyph: account.icon,
                                  fallbackIcon:
                                      Icons.account_balance_wallet_outlined,
                                ),
                              ),
                            )
                          else if (draftDestinationType == 'GOAL')
                            ..._goals.map(
                              (goal) => DropdownMenuItem(
                                value: goal.id.toString(),
                                child: AppDropdownOption(
                                  label: goal.name,
                                  fallbackIcon: Icons.flag_outlined,
                                ),
                              ),
                            )
                          else
                            ..._liabilities.map(
                              (liability) => DropdownMenuItem(
                                value: liability.id.toString(),
                                child: AppDropdownOption(
                                  label: liability.name,
                                  fallbackIcon: Icons.receipt_long_outlined,
                                ),
                              ),
                            ),
                        ],
                        onChanged: (value) =>
                            setSheetState(() => draftDestination = value ?? ''),
                      ),
                    ],
                  ],
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () =>
                              Navigator.of(sheetContext).pop(false),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            side: const BorderSide(
                              color: AppColors.fieldBorder,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: AppRadii.card,
                            ),
                          ),
                          child: Text(
                            'Cancel',
                            style: GoogleFonts.dmSans(
                              fontWeight: FontWeight.w600,
                              color: AppColors.fieldLabel,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: FilledButton(
                          onPressed: () => Navigator.of(sheetContext).pop(true),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            backgroundColor: AppColors.primary,
                            shape: RoundedRectangleBorder(
                              borderRadius: AppRadii.card,
                            ),
                          ),
                          child: Text(
                            'Apply filters',
                            style: GoogleFonts.dmSans(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (applied != true || !mounted) return;
    setState(() {
      _activeType = draftType;
      _categoryFilter = draftCategory;
      _accountFilter = draftAccount;
      _fromAccountFilter = draftFromAccount;
      _destinationTypeFilter = draftDestinationType;
      _destinationFilter = draftDestination;
    });
    _load(reset: true);
  }

  TextStyle _filterSectionLabelStyle() => textStyle(
    AppTextSizes.small,
    weight: FontWeight.w600,
    color: AppColors.fieldLabel,
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<UserProfile>(
      future: getCurrentUserProfile(),
      builder: (context, snapshot) {
        final name = snapshot.data?.name ?? 'there';
        final firstName =
            name.trim().split(RegExp(r'\s+')).firstOrNull ?? 'there';
        return AppShell(
          title: 'Transactions',
          sub:
              '$_total transactions · ${_periodLabel()} · Welcome back, $firstName 👋',
          selectedId: 'transactions',
          body: Stack(
            fit: StackFit.expand,
            children: [
              _buildBody(),
              Positioned(
                right: 20,
                bottom: 20,
                child: FloatingActionButton(
                  onPressed: _addTransaction,
                  tooltip: 'Add transaction',
                  backgroundColor: AppColors.primary,
                  child: const Icon(Icons.add, color: Colors.white),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBody() {
    if (!_hasLoadedOnce && _status == _TxnStatus.loading) {
      return LoadingSkeleton.transactions();
    }

    if (_status == _TxnStatus.error && _txns.isEmpty) {
      return FinCard(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
        child: DashboardEmpty(
          icon: Icons.receipt_long_outlined,
          title: "We couldn't load transactions",
          description: _error ?? 'Something went wrong. Please try again.',
          actionLabel: 'Retry',
          onAction: _refresh,
        ),
      );
    }

    final isEmpty = _status == _TxnStatus.empty && _txns.isEmpty;
    // Keep enough tolerance for text-metric rounding without leaving a visible
    // dead zone between the quick filters and the first result group.
    final filterHeight = _advancedFilterCount > 0 ? 140.0 : 100.0;

    return RefreshIndicator(
      onRefresh: () async {
        await checkLedgerRevision(manual: true);
        if (mounted) await _refresh();
      },
      child: CustomScrollView(
        controller: _scrollCtrl,
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(child: _summaryCard()),
          SliverPersistentHeader(
            pinned: true,
            delegate: PinnedFilterHeaderDelegate(
              height: filterHeight,
              child: _filterBar(),
            ),
          ),
          if (isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 96),
                child: FinCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 48,
                  ),
                  child: DashboardEmpty(
                    icon: Icons.receipt_long_outlined,
                    title: _needsReview
                        ? 'Nothing to review'
                        : 'No transactions found',
                    description: _needsReview
                        ? 'No matching entries need a category or an account.'
                        : _hasActiveFilters
                        ? 'Try changing or clearing your filters.'
                        : 'Add income or expenses in the current period to see them here.',
                    actionLabel: _hasActiveFilters
                        ? 'Clear filters'
                        : 'Add transaction',
                    onAction: _hasActiveFilters
                        ? _clearFilters
                        : _addTransaction,
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              // Lets the final row clear the floating add button.
              padding: const EdgeInsets.only(bottom: 120),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  _buildTransactionListItem,
                  childCount: _txns.length + 1,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTransactionListItem(BuildContext context, int index) {
    if (index >= _txns.length) {
      return _buildMoreIndicator();
    }

    final txn = _txns[index];
    final startsDay =
        index == 0 || !_isSameTransactionDay(txn, _txns[index - 1]);
    final endsDay =
        index == _txns.length - 1 ||
        !_isSameTransactionDay(txn, _txns[index + 1]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (startsDay)
          _transactionDayHeader(txn, isFirst: index == 0, startIndex: index),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.vertical(
              top: startsDay ? AppRadii.cardRadius : Radius.zero,
              bottom: endsDay ? AppRadii.cardRadius : Radius.zero,
            ),
            border: Border(
              left: const BorderSide(color: AppColors.cardBorder),
              right: const BorderSide(color: AppColors.cardBorder),
              top: startsDay
                  ? const BorderSide(color: AppColors.cardBorder)
                  : BorderSide.none,
              bottom: endsDay
                  ? const BorderSide(color: AppColors.cardBorder)
                  : BorderSide.none,
            ),
          ),
          child: Dismissible(
            key: ValueKey(txn.id),
            direction: DismissDirection.endToStart,
            background: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              margin: const EdgeInsets.only(bottom: 1),
              decoration: BoxDecoration(
                color: AppColors.danger,
                borderRadius: AppRadii.card,
              ),
              child: const Icon(Icons.delete_outline, color: Colors.white),
            ),
            confirmDismiss: (_) {
              AppHaptics.selection();
              return _confirmDelete(txn);
            },
            onDismissed: (_) => _doDelete(txn),
            child: Semantics(
              button: true,
              label:
                  'View transaction ${txn.title}${txn.isRecurring ? ', recurring transaction' : ''}',
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => _viewTxn(txn),
                  child: _txnRow(txn, showDivider: !startsDay),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  bool _isSameTransactionDay(TxnItem a, TxnItem b) =>
      _transactionDayKey(a.date) == _transactionDayKey(b.date);

  String _transactionDayKey(String? value) {
    final date = DateTime.tryParse(value ?? '');
    if (date == null) return value ?? '';
    final local = date.isUtc ? date.toLocal() : date;
    return '${local.year}-${local.month}-${local.day}';
  }

  /// Spending and money received for the day starting at [startIndex], or
  /// null while later pages may still hold more rows for that day.
  ({double spent, double received})? _dayTotals(int startIndex) {
    var spent = 0.0;
    var received = 0.0;
    var index = startIndex;
    final first = _txns[startIndex];
    while (index < _txns.length && _isSameTransactionDay(first, _txns[index])) {
      final item = _txns[index];
      index++;
      // Held entries are not in balances or reports yet.
      if (item.isHeld) continue;
      if (item.type == 'income') received += item.amount;
      // Debt payments are money out but not spending in Hisabniti's Phase 1 model.
      if (item.type == 'expense' && item.destinationType != 'LIABILITY') {
        spent += item.amount;
      }
    }
    final complete = index < _txns.length || !_hasMore;
    return complete ? (spent: spent, received: received) : null;
  }

  Widget _transactionDayHeader(
    TxnItem txn, {
    required bool isFirst,
    required int startIndex,
  }) {
    final totals = _dayTotals(startIndex);
    final totalParts = [
      if (totals != null && totals.spent > 0)
        'Spent ${formatCurrency(totals.spent)}',
      if (totals != null && totals.received > 0)
        'Received ${formatCurrency(totals.received)}',
    ];
    final parsed = DateTime.tryParse(txn.date);
    final date = parsed == null
        ? null
        : parsed.isUtc
        ? parsed.toLocal()
        : parsed;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final transactionDay = date == null
        ? null
        : DateTime(date.year, date.month, date.day);
    final label = transactionDay == today
        ? 'Today'
        : transactionDay == today.subtract(const Duration(days: 1))
        ? 'Yesterday'
        : date == null
        ? 'Date unavailable'
        : DateFormat(date.year == now.year ? 'd MMMM' : 'd MMMM y')
              .format(date);

    return Padding(
      padding: EdgeInsets.only(top: isFirst ? 2 : 14, bottom: 6),
      child: Semantics(
        header: true,
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: textStyle(
                  AppTextSizes.small,
                  weight: FontWeight.w600,
                  color: AppColors.fieldLabel,
                ),
              ),
            ),
            if (totalParts.isNotEmpty)
              Text(totalParts.join(' · '), style: muted(AppTextSizes.small)),
          ],
        ),
      ),
    );
  }

  Widget _summaryCard() {
    if (_summaryLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: _MoneySummary(
          availableBalance: '—',
          accountOutflow: '—',
          everydaySpending: '—',
          debtPayments: '—',
          creditCardDebt: '—',
          transactionCount: '—',
        ),
      );
    }
    final availableBalance = _summary?.totalBalance.value ?? 0;
    final accountOutflow = _summary?.accountOutflow.value ?? 0;
    final everydaySpending = _summary?.totalExpenses.value ?? 0;
    final debtPayments = _summary?.debtPayments.value ?? 0;
    final creditCardDebt = _summary?.totalLiabilities.value ?? 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: _MoneySummary(
        availableBalance: formatCurrency(availableBalance),
        accountOutflow: formatCurrency(accountOutflow),
        everydaySpending: formatCurrency(everydaySpending),
        debtPayments: formatCurrency(debtPayments),
        creditCardDebt: formatCurrency(creditCardDebt),
        transactionCount: '$_total',
      ),
    );
  }

  Widget _filterBar() {
    return Padding(
      // Leave a small rounding allowance for the chip text metrics while
      // keeping the list visually close to the pinned controls.
      padding: const EdgeInsets.fromLTRB(0, 4, 0, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SearchFilterBar(
            controller: _searchCtrl,
            hintText: 'Search transactions…',
            filterTooltip: 'Filter transactions',
            activeFilterCount: _advancedFilterCount,
            onChanged: _onSearchChanged,
            onClear: () {
              _searchDebounce?.cancel();
              setState(() => _searchQuery = '');
              _load(reset: true);
            },
            onSubmitted: (_) {
              _searchDebounce?.cancel();
              _load(reset: true);
            },
            onFilterPressed: _showFilters,
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _QuickFilterChip(
                  label: 'All',
                  selected: _activeType == 'all',
                  onTap: () => _setTypeFilter('all'),
                ),
                const SizedBox(width: 8),
                _QuickFilterChip(
                  label: 'Money out',
                  selected: _activeType == 'expense',
                  onTap: () => _setTypeFilter('expense'),
                ),
                const SizedBox(width: 8),
                _QuickFilterChip(
                  label: 'Money in',
                  selected: _activeType == 'income',
                  onTap: () => _setTypeFilter('income'),
                ),
                if (_needsReview || _needsReviewCount > 0) ...[
                  const SizedBox(width: 8),
                  _QuickFilterChip(
                    label: 'Needs review ($_needsReviewCount)',
                    selected: _needsReview,
                    onTap: _toggleNeedsReview,
                  ),
                ],
              ],
            ),
          ),
          if (_advancedFilterCount > 0) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (_activeType == 'transfer')
                    _ActiveFilterChip(
                      label: 'Transfers',
                      onDeleted: () => _setTypeFilter('all'),
                    ),
                  if (_categoryFilter.isNotEmpty)
                    _ActiveFilterChip(
                      label: _categoryName(_categoryFilter),
                      onDeleted: () {
                        setState(() => _categoryFilter = '');
                        _load(reset: true);
                      },
                    ),
                  if (_accountFilter.isNotEmpty)
                    _ActiveFilterChip(
                      label: _accountName(_accountFilter),
                      onDeleted: () {
                        setState(() => _accountFilter = '');
                        _load(reset: true);
                      },
                    ),
                  if (_fromAccountFilter.isNotEmpty)
                    _ActiveFilterChip(
                      label: 'From ${_accountName(_fromAccountFilter)}',
                      onDeleted: () {
                        setState(() => _fromAccountFilter = '');
                        _load(reset: true);
                      },
                    ),
                  if (_destinationTypeFilter.isNotEmpty)
                    _ActiveFilterChip(
                      label: _destinationFilter.isEmpty
                          ? 'To ${_destinationTypeFilter == _liabilityDestinationType ? 'debt' : _destinationTypeFilter.toLowerCase()}'
                          : 'To ${_destinationTypeFilter == 'GOAL'
                                ? _goalName(_destinationFilter)
                                : _destinationTypeFilter == _liabilityDestinationType
                                ? _liabilityName(_destinationFilter)
                                : _accountName(_destinationFilter)}',
                      onDeleted: () {
                        setState(() {
                          _destinationTypeFilter = '';
                          _destinationFilter = '';
                        });
                        _load(reset: true);
                      },
                    ),
                  TextButton(
                    onPressed: _clearFilters,
                    child: Text(
                      'Clear all',
                      style: textStyle(
                        AppTextSizes.small,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sheetDropdown({
    required String value,
    required String hint,
    required IconData icon,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
  }) {
    return DropdownButtonFormField<String>(
      key: ValueKey('$hint:$value'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        prefixIcon: Icon(icon, size: 19, color: AppColors.muted),
        filled: true,
        fillColor: AppColors.fieldBackground,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadii.card,
          borderSide: const BorderSide(color: AppColors.fieldBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadii.card,
          borderSide: const BorderSide(color: AppColors.primary),
        ),
      ),
      hint: Text(hint),
      style: textStyle(AppTextSizes.label, color: AppColors.ink),
      items: items,
      onChanged: onChanged,
    );
  }

  Widget _buildMoreIndicator() {
    if (!_hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Center(
          child: Text(
            'You\'re all caught up',
            style: muted(AppTextSizes.small),
          ),
        ),
      );
    }
    if (!_isLoadingMore) return const SizedBox(height: 20);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text('Loading more…', style: muted(AppTextSizes.small)),
          ],
        ),
      ),
    );
  }

  Widget _txnRow(TxnItem txn, {required bool showDivider}) {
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
    final icon = txn.type == 'transfer'
        ? Icons.swap_horiz
        : txn.type == 'income'
        ? Icons.south_west
        : Icons.north_east;
    final contextLabel = _transactionContext(txn);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: BoxDecoration(
        border: showDivider
            ? const Border(top: BorderSide(color: AppColors.line))
            : null,
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: toneSoft(tone),
              borderRadius: AppRadii.card,
            ),
            child: Icon(icon, size: 20, color: toneColor(tone)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              txn.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textStyle(
                                AppTextSizes.body,
                                weight: FontWeight.w600,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                          if (txn.isRecurring) ...[
                            const SizedBox(width: 5),
                            Tooltip(
                              message: 'Recurring transaction',
                              child: Semantics(
                                label: 'Recurring transaction',
                                child: const Icon(
                                  Icons.repeat_rounded,
                                  size: 15,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '$prefix${formatCurrency(txn.amount)}',
                      style: GoogleFonts.dmSans(
                        fontWeight: FontWeight.w600,
                        color: toneColor(tone),
                      ),
                    ),
                  ],
                ),
                if (contextLabel.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      _transactionContextLeading(txn),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          contextLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textStyle(
                            AppTextSizes.small,
                            weight: FontWeight.w500,
                            color: AppColors.bodyText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (txn.isHeld || txn.needsCategory) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (txn.isHeld) const _MissingDetailTag('Add account'),
                      if (txn.needsCategory)
                        const _MissingDetailTag('Add category'),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _transactionContext(TxnItem txn) {
    final source = txn.sourceAccountName;
    final destination = txn.destinationName;
    if (txn.destinationType.toUpperCase() == 'GOAL') {
      return destination.isEmpty
          ? 'Goal progress'
          : 'Goal progress  ·  $destination';
    }
    final accountFlow = _joinTransactionRoute(source, destination);

    return [
      if (txn.destinationType.toUpperCase() == 'LIABILITY') 'Debt payment',
      txn.categoryName,
      accountFlow,
    ].where((value) => value.isNotEmpty).join('  ·  ');
  }

  String _joinTransactionRoute(String source, String destination) {
    if (source.isEmpty) return destination;
    if (destination.isEmpty) return source;
    return '$source  →  $destination';
  }

  Widget _transactionContextLeading(TxnItem txn) {
    final categoryName = txn.categoryName.trim().toLowerCase();
    if (categoryName.isNotEmpty) {
      final iconName = _categories
          .where(
            (category) => category.name.trim().toLowerCase() == categoryName,
          )
          .map((category) => category.icon)
          .firstOrNull;
      if (iconName != null && iconName.isNotEmpty) {
        return Icon(categoryIcon(iconName), size: 13, color: AppColors.muted);
      }
    }

    final accountName = txn.sourceAccountName.trim().toLowerCase();
    final accountIcon = _accounts
        .where((account) => account.name.trim().toLowerCase() == accountName)
        .map((account) => account.icon)
        .firstOrNull;
    if (accountIcon != null && accountIcon.isNotEmpty) {
      return SizedBox(
        width: 13,
        height: 13,
        child: FittedBox(
          fit: BoxFit.contain,
          child: Text(accountIcon, textAlign: TextAlign.center),
        ),
      );
    }

    final fallbackIcon = switch (txn.destinationType.toUpperCase()) {
      'GOAL' => Icons.flag_outlined,
      'LIABILITY' => Icons.credit_card_outlined,
      _ =>
        txn.type == 'transfer'
            ? Icons.compare_arrows_rounded
            : Icons.account_balance_wallet_outlined,
    };
    return Icon(fallbackIcon, size: 13, color: AppColors.muted);
  }
}

class _MoneySummary extends StatelessWidget {
  final String availableBalance;
  final String accountOutflow;
  final String everydaySpending;
  final String debtPayments;
  final String creditCardDebt;
  final String transactionCount;

  const _MoneySummary({
    required this.availableBalance,
    required this.accountOutflow,
    required this.everydaySpending,
    required this.debtPayments,
    required this.creditCardDebt,
    required this.transactionCount,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.cardBorder),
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
                    Text('Account balance', style: muted(AppTextSizes.small)),
                    const SizedBox(height: 4),
                    Text(
                      availableBalance,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.dmSans(
                        fontSize: AppTextSizes.headline,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '$transactionCount transactions',
                  style: muted(AppTextSizes.small),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            'Bank, cash and wallet balance at period end',
            style: muted(AppTextSizes.small),
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              Expanded(
                child: _SummaryMetric(
                  label: 'Cash outflow',
                  value: accountOutflow,
                  description: 'Cash that actually left',
                  accentColor: AppColors.danger,
                ),
              ),
              const _MetricDivider(),
              Expanded(
                child: _SummaryMetric(
                  label: 'Spending incurred',
                  value: everydaySpending,
                  description: 'Includes credit purchases',
                  accentColor: AppColors.ink,
                ),
              ),
            ],
          ),
          const _MetricRowDivider(),
          Row(
            children: [
              Expanded(
                child: _SummaryMetric(
                  label: 'Debt paid',
                  value: debtPayments,
                  description: 'Included in cash outflow',
                  accentColor: AppColors.primary,
                ),
              ),
              const _MetricDivider(),
              Expanded(
                child: _SummaryMetric(
                  label: 'Credit-card debt',
                  value: creditCardDebt,
                  description: 'Card balance owed at period end',
                  accentColor: AppColors.warning,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Cash outflow includes debt payments and excludes transfers between your bank, cash and wallet accounts. Credit purchases count as spending when purchased; paying the card bill is not counted again.',
            style: muted(AppTextSizes.small),
          ),
        ],
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  final String label;
  final String value;
  final String description;
  final Color? accentColor;

  const _SummaryMetric({
    required this.label,
    required this.value,
    required this.description,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (accentColor != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: accentColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  label,
                  style: muted(AppTextSizes.small),
                  maxLines: 1,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textStyle(
              AppTextSizes.label,
              weight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: muted(AppTextSizes.caption),
          ),
        ],
      ),
    );
  }
}

class _MetricDivider extends StatelessWidget {
  const _MetricDivider();

  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 54, color: AppColors.line);
  }
}

class _MetricRowDivider extends StatelessWidget {
  const _MetricRowDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Container(height: 1, color: AppColors.line),
    );
  }
}

class _MissingDetailTag extends StatelessWidget {
  final String label;

  const _MissingDetailTag(this.label);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: AppColors.warningSoft,
      borderRadius: AppRadii.pill,
    ),
    child: Text(
      label,
      style: textStyle(
        AppTextSizes.small,
        weight: FontWeight.w600,
        color: AppColors.warningInk,
      ),
    ),
  );
}

class _QuickFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _QuickFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primarySoft : AppColors.card,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? AppColors.primary : AppColors.fieldBorder,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Text(
            label,
            style: textStyle(
              AppTextSizes.small,
              weight: FontWeight.w600,
              color: selected ? AppColors.primaryStrong : AppColors.fieldLabel,
            ),
          ),
        ),
      ),
    );
  }
}

class _ActiveFilterChip extends StatelessWidget {
  final String label;
  final VoidCallback onDeleted;

  const _ActiveFilterChip({required this.label, required this.onDeleted});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InputChip(
        label: Text(label),
        onDeleted: onDeleted,
        deleteIcon: const Icon(Icons.close, size: 15),
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        backgroundColor: AppColors.primarySoft,
        side: BorderSide.none,
        labelStyle: textStyle(
          AppTextSizes.small,
          weight: FontWeight.w600,
          color: AppColors.primaryStrong,
        ),
        deleteIconColor: AppColors.primaryStrong,
      ),
    );
  }
}

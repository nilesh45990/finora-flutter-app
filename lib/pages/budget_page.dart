import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../constants/budgets.dart';
import '../services/dashboard_api.dart';
import '../state/period.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart';
import '../widgets/filter_controls.dart';
import '../widgets/search_filter_bar.dart';
import '../widgets/selection_controls.dart';

enum _BudgetStatus { loading, ready, empty, error }

const int _budgetPageSize = 20;
const int _budgetPresetPageSize = 100;
const int _maximumBudgetPresets = 6;
const List<String> _budgetPeriods = ['weekly', 'monthly', 'yearly', 'custom'];
const List<int> _commonThresholds = [50, 75, 80, 90, 100];

class BudgetPage extends StatefulWidget {
  const BudgetPage({super.key});

  @override
  State<BudgetPage> createState() => _BudgetPageState();
}

class _BudgetPageState extends State<BudgetPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final ScrollController _scrollController = ScrollController();
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  _BudgetStatus _status = _BudgetStatus.loading;
  String? _error;
  List<BudgetRow> _budgets = const [];
  List<CategoryOption> _categories = const [];
  Set<String>? _budgetedCategoryIds;
  int _total = 0;
  int _loadGeneration = 0;
  bool _loadingMore = false;
  String _search = '';
  String _categoryId = '';
  String _periodFilter = 'all';

  bool get _hasMore => _budgets.length < _total;
  bool get _hasFilters =>
      _search.isNotEmpty || _categoryId.isNotEmpty || _periodFilter != 'all';
  int get _filterCount =>
      (_categoryId.isNotEmpty ? 1 : 0) + (_periodFilter != 'all' ? 1 : 0);

  @override
  void initState() {
    super.initState();
    periodStore.addListener(_onPeriodChanged);
    _scrollController.addListener(_onScroll);
    _loadCategories();
    _loadBudgetPresetAvailability();
    _loadBudgets(reset: true);
  }

  @override
  void dispose() {
    periodStore.removeListener(_onPeriodChanged);
    _scrollController.removeListener(_onScroll);
    _searchDebounce?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onPeriodChanged() => _loadBudgets(reset: true);

  void _onScroll() {
    if (_scrollController.position.pixels >=
            _scrollController.position.maxScrollExtent - 240 &&
        _hasMore &&
        !_loadingMore &&
        _status == _BudgetStatus.ready) {
      _loadBudgets();
    }
  }

  Future<void> _loadCategories() async {
    try {
      final categories = await fetchCategories();
      if (!mounted) return;
      setState(() => _categories = categories);
    } catch (_) {
      // The budget list remains usable if category options cannot be refreshed.
    }
  }

  Future<void> _loadBudgetPresetAvailability() async {
    try {
      final categoryIds = <String>{};
      var offset = 0;
      while (true) {
        final result = await fetchBudgetPage(
          limit: _budgetPresetPageSize,
          offset: offset,
        );
        categoryIds.addAll(
          result.items
              .map((budget) => budget.categoryId)
              .where((categoryId) => categoryId.isNotEmpty),
        );
        offset += result.items.length;
        if (result.items.isEmpty || offset >= result.total) break;
      }
      if (!mounted) return;
      setState(() => _budgetedCategoryIds = categoryIds);
    } catch (_) {
      if (!mounted) return;
      setState(() => _budgetedCategoryIds = null);
    }
  }

  List<BudgetPreset> get _availablePresets {
    final budgetedCategoryIds = _budgetedCategoryIds;
    if (budgetedCategoryIds == null) return const [];
    return _categories
        .where(
          (category) =>
              category.type.toLowerCase() == 'expense' &&
              _categories.any(
                (child) => child.parentCategoryId == category.id,
              ) &&
              !budgetedCategoryIds.contains('${category.id}'),
        )
        .take(_maximumBudgetPresets)
        .map(
          (category) => BudgetPreset(
            categoryId: category.id,
            categoryName: category.displayName,
            amount: suggestedBudgetAmount(category.name),
          ),
        )
        .toList();
  }

  Future<void> _refreshBudgetData() =>
      Future.wait([_loadBudgets(reset: true), _loadBudgetPresetAvailability()]);

  Future<void> _loadBudgets({bool reset = false}) async {
    final generation = reset ? ++_loadGeneration : _loadGeneration;
    if (reset) {
      setState(() {
        _status = _BudgetStatus.loading;
        _error = null;
      });
    } else {
      if (_loadingMore || !_hasMore) return;
      setState(() => _loadingMore = true);
    }
    try {
      final result = await fetchBudgetPage(
        period: periodStore.value,
        limit: _budgetPageSize,
        offset: reset ? 0 : _budgets.length,
        search: _search,
        categoryId: _categoryId,
        budgetPeriod: _periodFilter,
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _budgets = reset ? result.items : [..._budgets, ...result.items];
        _total = result.total;
        _status = _budgets.isEmpty ? _BudgetStatus.empty : _BudgetStatus.ready;
        _error = null;
      });
    } catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _error = '$error';
        _status = _budgets.isEmpty ? _BudgetStatus.error : _BudgetStatus.ready;
      });
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loadingMore = false);
      }
    }
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      _search = value.trim();
      _loadBudgets(reset: true);
    });
    setState(() {});
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    setState(() => _search = '');
    _loadBudgets(reset: true);
  }

  void _clearFilters() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {
      _search = '';
      _categoryId = '';
      _periodFilter = 'all';
    });
    _loadBudgets(reset: true);
  }

  String _categoryNameFor(BudgetRow budget) {
    for (final category in _categories) {
      if ('${category.id}' == budget.categoryId) return category.displayName;
    }
    if (budget.categoryName.isNotEmpty) return budget.categoryName;
    return 'Unknown category';
  }

  IconData _categoryIconFor(BudgetRow budget) {
    for (final category in _categories) {
      if ('${category.id}' == budget.categoryId) {
        return categoryIcon(category.icon);
      }
    }
    return categoryIcon(null);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return AppShell(
      title: 'Budgets',
      sub: 'Plan spending and track progress',
      selectedId: 'budget',
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: _refreshBudgetData,
            child: CustomScrollView(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 0, 10),
                  sliver: SliverToBoxAdapter(child: _buildTotals()),
                ),
                if (_availablePresets.isNotEmpty)
                  SliverToBoxAdapter(child: _buildPresets()),
                SliverPersistentHeader(
                  pinned: true,
                  delegate: PinnedFilterHeaderDelegate(
                    height: 60,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: _buildSearch(),
                  ),
                ),
                if (_error != null && _budgets.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.only(top: 10),
                    sliver: SliverToBoxAdapter(child: _buildInlineError()),
                  ),
                ..._buildContent(),
                const SliverToBoxAdapter(child: SizedBox(height: 104)),
              ],
            ),
          ),
          Positioned(
            right: 20,
            bottom: 20,
            child: FloatingActionButton(
              onPressed: _openBudgetAdd,
              backgroundColor: AppColors.primary,
              elevation: 4,
              focusElevation: 4,
              hoverElevation: 5,
              highlightElevation: 2,
              tooltip: 'New budget',
              child: const Icon(Icons.add, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearch() => SearchFilterBar(
    controller: _searchController,
    hintText: 'Search budget name',
    filterTooltip: 'Filter budgets',
    activeFilterCount: _filterCount,
    onChanged: _onSearchChanged,
    onClear: _clearSearch,
    onFilterPressed: _showFilters,
  );

  Widget _buildPresets() => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(15, 15, 15, 16),
    decoration: BoxDecoration(
      color: AppColors.upgradeCardBackground,
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.upgradeCardBorder),
    ),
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
        Text(
          'Start with a preset',
          style: GoogleFonts.dmSans(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Choose a category and adjust the suggested monthly amount.',
          style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.bodyText),
        ),
        const SizedBox(height: 13),
        LayoutBuilder(
          builder: (context, constraints) {
            final cardWidth = ((constraints.maxWidth - 10) / 2)
                .clamp(138.0, 190.0)
                .toDouble();
            return SizedBox(
              height: 104,
              child: ListView.separated(
                clipBehavior: Clip.none,
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                itemCount: _availablePresets.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) => _budgetPresetCard(
                  _availablePresets[index],
                  width: cardWidth,
                ),
              ),
            );
          },
        ),
      ],
    ),
  );

  Widget _budgetPresetCard(BudgetPreset preset, {required double width}) {
    final matchingCategories = _categories.where(
      (category) => category.id == preset.categoryId,
    );
    final category = matchingCategories.isEmpty
        ? null
        : matchingCategories.first;
    final icon = category == null
        ? Icons.category_outlined
        : categoryIcon(category.icon);
    final categoryName = category?.name ?? preset.categoryName;
    final parentCategoryName = category?.parentName?.trim();
    return Semantics(
      button: true,
      label: 'Use ${preset.categoryName} budget preset',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _openBudgetAdd(preset),
          borderRadius: AppRadii.card,
          child: Ink(
            width: width,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: AppRadii.card,
              border: Border.all(
                color: AppColors.primary.withValues(alpha: .16),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: AppRadii.control,
                  ),
                  child: Icon(icon, size: 20, color: AppColors.primary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        categoryName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.dmSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      if (parentCategoryName?.isNotEmpty == true) ...[
                        const SizedBox(height: 2),
                        Text(
                          parentCategoryName!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.dmSans(
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                            color: AppColors.bodyText,
                          ),
                        ),
                      ],
                      const SizedBox(height: 3),
                      Text(
                        '${formatCurrency(preset.amount)} / month',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.dmSans(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.add_circle_rounded,
                  size: 20,
                  color: AppColors.primary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTotals() {
    final topLevelBudgets = _budgets.where((budget) {
      final category = _categories
          .where((item) => '${item.id}' == budget.categoryId)
          .firstOrNull;
      final parentId = category?.parentCategoryId;
      if (parentId == null) return true;
      return !_budgets.any(
        (candidate) =>
            candidate.categoryId == '$parentId' &&
            candidate.budgetType == budget.budgetType &&
            candidate.period == budget.period &&
            candidate.startDate == budget.startDate &&
            candidate.endDate == budget.endDate,
      );
    });
    final allocated = topLevelBudgets.fold<double>(
      0,
      (sum, item) => sum + item.limit,
    );
    final spent = topLevelBudgets.fold<double>(
      0,
      (sum, item) => sum + item.used,
    );
    final remaining = topLevelBudgets.fold<double>(
      0,
      (sum, item) => sum + item.remaining,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 19),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: AppRadii.card,
        border: Border.all(color: const Color(0xFFEDEAF2)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D211D35),
            blurRadius: 20,
            offset: Offset(0, 7),
          ),
        ],
      ),
      child: Row(
        children: [
          _TotalItem(label: 'Budget', value: formatCurrency(allocated)),
          const _VerticalRule(),
          _TotalItem(label: 'Spent', value: formatCurrency(spent)),
          const _VerticalRule(),
          _TotalItem(
            label: 'Remaining',
            value: formatCurrency(remaining),
            valueColor: remaining >= 0 ? AppColors.success : AppColors.danger,
          ),
        ],
      ),
    );
  }

  List<Widget> _buildContent() {
    if (_status == _BudgetStatus.loading) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (_status == _BudgetStatus.error) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _BudgetMessage(
            icon: Icons.cloud_off_rounded,
            title: 'Could not load budgets',
            message: _error ?? 'Please try again.',
            actionLabel: 'Try again',
            onAction: () => _loadBudgets(reset: true),
          ),
        ),
      ];
    }
    if (_status == _BudgetStatus.empty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _BudgetMessage(
            icon: Icons.savings_outlined,
            title: _hasFilters ? 'No matching budgets' : 'No budgets yet',
            message: _hasFilters
                ? 'Try changing or clearing your filters.'
                : 'Create your first budget to set a spending target.',
            actionLabel: _hasFilters ? 'Clear filters' : 'Create budget',
            onAction: _hasFilters ? _clearFilters : _openBudgetAdd,
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.only(top: 14),
        sliver: SliverToBoxAdapter(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Budget plans',
                style: GoogleFonts.dmSans(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: AppRadii.pill,
                ),
                child: Text(
                  '$_total budget${_total == 1 ? '' : 's'}',
                  style: GoogleFonts.dmSans(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.only(top: 10),
        sliver: SliverList.separated(
          itemCount: _budgets.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final budget = _budgets[index];
            return _BudgetCard(
              budget: budget,
              categoryName: _categoryNameFor(budget),
              categoryIconData: _categoryIconFor(budget),
              onTap: () => _showBudgetDetails(budget),
              onEdit: () => _showBudgetForm(budget: budget),
              onDelete: () => _confirmDelete(budget),
            );
          },
        ),
      ),
      if (_loadingMore)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: CircularProgressIndicator()),
          ),
        ),
    ];
  }

  Widget _buildInlineError() => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.errorBackground,
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.errorBorder),
    ),
    child: Row(
      children: [
        const Icon(Icons.error_outline, color: AppColors.errorText),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            _error!,
            style: const TextStyle(color: AppColors.errorText),
          ),
        ),
      ],
    ),
  );

  Future<void> _showFilters() async {
    var categoryId = _categoryId;
    var period = _periodFilter;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => AppFilterSheet(
          title: 'Filter budgets',
          onReset: () => setSheetState(() {
            categoryId = '';
            period = 'all';
          }),
          onApply: () => Navigator.pop(sheetContext, true),
          onCancel: () => Navigator.pop(sheetContext, false),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppFilterSectionLabel('Category'),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: categoryId,
                isExpanded: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.category_outlined),
                ),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('All categories'),
                  ),
                  ..._categories.map(
                    (item) => DropdownMenuItem(
                      value: '${item.id}',
                      child: AppDropdownOption(
                        label: item.displayName,
                        fallbackIcon: categoryIcon(item.icon),
                      ),
                    ),
                  ),
                ],
                onChanged: (value) =>
                    setSheetState(() => categoryId = value ?? ''),
              ),
              const SizedBox(height: 18),
              const AppFilterSectionLabel('Period'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final value in ['all', ..._budgetPeriods])
                    AppFilterChoice(
                      label: value == 'all' ? 'All periods' : _title(value),
                      selected: period == value,
                      onSelected: () => setSheetState(() => period = value),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (applied != true || !mounted) return;
    setState(() {
      _categoryId = categoryId;
      _periodFilter = period;
    });
    _loadBudgets(reset: true);
  }

  Future<void> _openBudgetAdd([BudgetPreset? preset]) async {
    final created = await Navigator.of(context).pushNamed(
      '/budget-add',
      arguments: preset == null ? null : {'preset': preset},
    );
    if (created != true || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Budget created')));
    await _refreshBudgetData();
  }

  Future<void> _openBudgetEdit(BudgetRow budget) async {
    final updated = await Navigator.of(context)
        .pushNamed('/budget-edit', arguments: budget);
    if (updated != true || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Budget updated')));
    await _refreshBudgetData();
  }

  Future<void> _showBudgetForm({BudgetRow? budget}) async {
    if (budget != null) {
      await _openBudgetEdit(budget);
      return;
    }
    final formKey = GlobalKey<FormState>();
    final name = TextEditingController(text: budget?.name ?? '');
    final amount = TextEditingController(
      text: budget == null ? '' : budget.limit.toStringAsFixed(2),
    );
    final notes = TextEditingController(text: budget?.notes ?? '');
    var budgetType = budget?.budgetType ?? 'expense';
    var categoryId = budget?.categoryId ?? '';
    var period = budget?.period ?? 'monthly';
    var startDate = _parseDate(budget?.startDate) ?? DateTime.now();
    var endDate = _parseDate(budget?.endDate);
    var thresholds = <int>{
      ...(budget?.alertThresholds ?? const [80, 100]),
    };
    var status = budget?.status ?? 'active';
    var saving = false;
    String? formError;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final availableCategories = _categories
              .where(
                (category) =>
                    category.type.toLowerCase() == budgetType.toLowerCase(),
              )
              .toList();

          Future<void> pickDate({required bool end}) async {
            final picked = await showDatePicker(
              context: context,
              initialDate: end ? (endDate ?? startDate) : startDate,
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
            );
            if (picked == null) return;
            setSheetState(() {
              if (end) {
                endDate = picked;
              } else {
                startDate = picked;
              }
            });
          }

          Future<void> submit() async {
            if (!formKey.currentState!.validate()) return;
            if (categoryId.isEmpty) {
              setSheetState(() => formError = 'Category is required.');
              return;
            }
            if (period == 'custom' && endDate == null) {
              setSheetState(
                () => formError = 'End date is required for custom budgets.',
              );
              return;
            }
            if (endDate != null && endDate!.isBefore(startDate)) {
              setSheetState(
                () =>
                    formError = 'End date must be on or after the start date.',
              );
              return;
            }
            setSheetState(() {
              saving = true;
              formError = null;
            });
            try {
              final parsedAmount = double.parse(amount.text.trim());
              final alertThresholds = thresholds.toList()..sort();
              if (budget == null) {
                await createBudget(
                  name: name.text.trim(),
                  amount: parsedAmount,
                  categoryId: categoryId,
                  period: period,
                  budgetType: budgetType,
                  startDate: _dateToken(startDate),
                  endDate: endDate == null ? null : _dateToken(endDate!),
                  alertThresholds: alertThresholds,
                  notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
                  status: status,
                );
              } else {
                await updateBudget(
                  id: budget.id,
                  name: name.text.trim(),
                  amount: parsedAmount,
                  categoryId: categoryId,
                  period: period,
                  budgetType: budgetType,
                  startDate: _dateToken(startDate),
                  endDate: endDate == null ? null : _dateToken(endDate!),
                  alertThresholds: alertThresholds,
                  notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
                  status: status,
                );
              }
              if (sheetContext.mounted) Navigator.pop(sheetContext, true);
            } catch (error) {
              setSheetState(() {
                saving = false;
                formError = '$error';
              });
            }
          }

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                0,
                20,
                20 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        budget == null ? 'Create budget' : 'Edit budget',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 18),
                      TextFormField(
                        controller: name,
                        maxLength: 100,
                        decoration: const InputDecoration(labelText: 'Name'),
                        validator: (value) =>
                            value == null || value.trim().isEmpty
                            ? 'Name is required'
                            : null,
                      ),
                      const SizedBox(height: 12),
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                            value: 'expense',
                            label: Text('Expense'),
                          ),
                          ButtonSegment(value: 'income', label: Text('Income')),
                        ],
                        selected: {budgetType},
                        onSelectionChanged: (value) {
                          final selectedType = value.first;
                          setSheetState(() {
                            budgetType = selectedType;
                            if (!_categories.any(
                              (category) =>
                                  '${category.id}' == categoryId &&
                                  category.type.toLowerCase() ==
                                      selectedType.toLowerCase(),
                            )) {
                              categoryId = '';
                            }
                          });
                        },
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        key: ValueKey('budget-category-$budgetType'),
                        initialValue:
                            availableCategories.any(
                              (item) => '${item.id}' == categoryId,
                            )
                            ? categoryId
                            : null,
                        decoration: const InputDecoration(
                          labelText: 'Category',
                        ),
                        items: availableCategories
                            .map(
                              (item) => DropdownMenuItem(
                                value: '${item.id}',
                                child: AppDropdownOption(
                                  label: item.displayName,
                                  fallbackIcon: categoryIcon(item.icon),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (value) =>
                            setSheetState(() => categoryId = value ?? ''),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: amount,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Amount',
                          prefixText: '₹ ',
                        ),
                        validator: (value) {
                          final parsed = double.tryParse(value?.trim() ?? '');
                          return parsed == null || parsed <= 0
                              ? 'Enter an amount greater than 0'
                              : null;
                        },
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: period,
                        decoration: const InputDecoration(labelText: 'Period'),
                        items: _budgetPeriods
                            .map(
                              (value) => DropdownMenuItem(
                                value: value,
                                child: Text(_title(value)),
                              ),
                            )
                            .toList(),
                        onChanged: (value) =>
                            setSheetState(() => period = value ?? 'monthly'),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: _DateField(
                              label: 'Start date',
                              date: startDate,
                              onTap: () => pickDate(end: false),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _DateField(
                              label: period == 'custom'
                                  ? 'End date *'
                                  : 'End date',
                              date: endDate,
                              onTap: () => pickDate(end: true),
                              onClear: endDate == null
                                  ? null
                                  : () => setSheetState(() => endDate = null),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Alert thresholds',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: _commonThresholds
                            .map(
                              (value) => FilterChip(
                                label: Text('$value%'),
                                selected: thresholds.contains(value),
                                onSelected: (selected) => setSheetState(() {
                                  selected
                                      ? thresholds.add(value)
                                      : thresholds.remove(value);
                                }),
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        initialValue: status,
                        decoration: const InputDecoration(labelText: 'Status'),
                        items: const [
                          DropdownMenuItem(
                            value: 'active',
                            child: Text('Active'),
                          ),
                          DropdownMenuItem(
                            value: 'inactive',
                            child: Text('Inactive'),
                          ),
                        ],
                        onChanged: (value) =>
                            setSheetState(() => status = value ?? 'active'),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: notes,
                        maxLength: 2000,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Notes (optional)',
                        ),
                      ),
                      if (formError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          formError!,
                          style: const TextStyle(color: AppColors.errorText),
                        ),
                      ],
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: saving ? null : submit,
                        child: saving
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(
                                budget == null
                                    ? 'Create budget'
                                    : 'Save changes',
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    name.dispose();
    amount.dispose();
    notes.dispose();
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(budget == null ? 'Budget created' : 'Budget updated'),
        ),
      );
      await _refreshBudgetData();
    }
  }

  Future<void> _confirmDelete(BudgetRow budget) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete budget?'),
        content: Text(
          '“${budget.name}” will be removed. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await deleteBudget(budget.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Budget deleted')));
      await _refreshBudgetData();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete budget: $error')),
      );
    }
  }

  void _showBudgetDetails(BudgetRow budget) {
    final categoryName = _categoryNameFor(budget);
    final categoryIconData = _categoryIconFor(budget);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: AppColors.pageBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppRadii.sheetRadius),
      ),
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .9,
        minChildSize: .5,
        maxChildSize: .96,
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 36),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: AppRadii.card,
                  ),
                  child: Icon(
                    categoryIconData,
                    size: 25,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        budget.name,
                        style: GoogleFonts.dmSans(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        categoryName,
                        style: GoogleFonts.dmSans(
                          fontSize: 12,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _StatusPill(status: budget.status, tone: budget.tone),
                          _DetailBadge(label: _title(budget.period)),
                          _DetailBadge(label: _title(budget.budgetType)),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            Container(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: AppRadii.card,
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        budget.budgetType.toLowerCase() == 'income'
                            ? 'Target progress'
                            : 'Budget used',
                        style: GoogleFonts.dmSans(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      Text(
                        '${budget.progress.toStringAsFixed(0)}%',
                        style: GoogleFonts.dmSans(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: _toneColor(budget.tone),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: (budget.progress / 100).clamp(0, 1),
                    minHeight: 9,
                    borderRadius: AppRadii.pill,
                    color: _toneColor(budget.tone),
                    backgroundColor: AppColors.trackBackground,
                  ),
                  const SizedBox(height: 9),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '${formatCurrency(budget.used)} of ${formatCurrency(budget.limit)}',
                      style: GoogleFonts.dmSans(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      _DetailTotal(
                        label: budget.budgetType.toLowerCase() == 'income'
                            ? 'Target'
                            : 'Allocated',
                        value: formatCurrency(budget.limit),
                      ),
                      const _DetailDivider(),
                      _DetailTotal(
                        label: budget.budgetType.toLowerCase() == 'income'
                            ? 'Received'
                            : 'Spent',
                        value: formatCurrency(budget.used),
                      ),
                      const _DetailDivider(),
                      _DetailTotal(
                        label: 'Remaining',
                        value: formatCurrency(budget.remaining),
                        valueColor: budget.remaining < 0
                            ? AppColors.dangerInk
                            : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: AppRadii.card,
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Column(
                children: [
                  _MetaRow(
                    icon: Icons.calendar_month_outlined,
                    label: 'Duration',
                    value:
                        '${_formatDate(budget.startDate)}${budget.endDate == null || budget.endDate!.isEmpty ? ' onwards' : ' – ${_formatDate(budget.endDate!)}'}',
                  ),
                  const Divider(height: 1, color: AppColors.line),
                  _MetaRow(
                    icon: Icons.notifications_none_rounded,
                    label: 'Alerts',
                    value: budget.alertThresholds.isEmpty
                        ? 'Off'
                        : '${budget.alertThresholds.join(', ')}%',
                  ),
                ],
              ),
            ),
            if (budget.notes.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: AppRadii.card,
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: AppRadii.control,
                      ),
                      child: const Icon(
                        Icons.notes_rounded,
                        size: 18,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Notes',
                            style: GoogleFonts.dmSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            budget.notes,
                            style: GoogleFonts.dmSans(
                              fontSize: 12,
                              height: 1.45,
                              color: AppColors.bodyText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      _confirmDelete(budget);
                    },
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: const Text('Delete'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: AppRadii.card,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(context);
                      _showBudgetForm(budget: budget);
                    },
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: AppRadii.card,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 26),
            _BudgetTransactions(budget: budget),
          ],
        ),
      ),
    );
  }
}

class _BudgetCard extends StatelessWidget {
  final BudgetRow budget;
  final String categoryName;
  final IconData categoryIconData;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _BudgetCard({
    required this.budget,
    required this.categoryName,
    required this.categoryIconData,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final isIncome = budget.budgetType.toLowerCase() == 'income';
    final isInactive = budget.status.toLowerCase() == 'inactive';
    final isOver = budget.remaining < 0;
    final progress = budget.progress.clamp(0, 100).toDouble();
    final color = isInactive ? AppColors.muted : _toneColor(budget.tone);
    final activityLabel = isIncome ? 'Received' : 'Spent';
    final limitLabel = isIncome ? 'Target' : 'Budget';
    final progressLabel = isIncome
        ? '${progress.toStringAsFixed(0)}% achieved'
        : '${progress.toStringAsFixed(0)}% used';
    final remainingLabel = isOver
        ? isIncome
              ? '${formatCurrency(budget.remaining.abs())} above target'
              : '${formatCurrency(budget.remaining.abs())} over'
        : isIncome
        ? '${formatCurrency(budget.remaining)} to target'
        : '${formatCurrency(budget.remaining)} left';

    return Material(
      color: AppColors.card,
      elevation: 2,
      shadowColor: const Color(0x18211D35),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadii.card,
        side: const BorderSide(color: Color(0xFFEDEAF2)),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadii.card,
        child: Padding(
          padding: const EdgeInsets.all(17),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: AppRadii.card,
                    ),
                    child: Icon(
                      categoryIconData,
                      size: 23,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          budget.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.dmSans(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                categoryName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.dmSans(
                                  fontSize: 12,
                                  color: AppColors.muted,
                                ),
                              ),
                            ),
                            Container(
                              width: 3,
                              height: 3,
                              margin: const EdgeInsets.symmetric(horizontal: 7),
                              decoration: const BoxDecoration(
                                color: AppColors.muted,
                                shape: BoxShape.circle,
                              ),
                            ),
                            Text(
                              _title(budget.period),
                              style: GoogleFonts.dmSans(
                                fontSize: 12,
                                color: AppColors.muted,
                              ),
                            ),
                            if (isInactive) ...[
                              const SizedBox(width: 7),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.trackBackground,
                                  borderRadius: AppRadii.pill,
                                ),
                                child: Text(
                                  'Inactive',
                                  style: GoogleFonts.dmSans(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.bodyText,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Budget actions',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 38,
                      height: 38,
                    ),
                    icon: const Icon(
                      Icons.more_horiz_rounded,
                      color: AppColors.bodyText,
                    ),
                    onSelected: (value) =>
                        value == 'edit' ? onEdit() : onDelete(),
                    itemBuilder: (context) => const [
                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: _BudgetAmount(
                      label: activityLabel,
                      value: formatCurrency(budget.used),
                    ),
                  ),
                  Expanded(
                    child: _BudgetAmount(
                      label: limitLabel,
                      value: formatCurrency(budget.limit),
                      alignEnd: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              LinearProgressIndicator(
                value: progress / 100,
                minHeight: 8,
                borderRadius: AppRadii.pill,
                color: color,
                backgroundColor: AppColors.trackBackground,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .1),
                      borderRadius: AppRadii.pill,
                    ),
                    child: Text(
                      progressLabel,
                      style: GoogleFonts.dmSans(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      remainingLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: GoogleFonts.dmSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isOver
                            ? AppColors.dangerInk
                            : AppColors.bodyText,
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

class _BudgetAmount extends StatelessWidget {
  final String label;
  final String value;
  final bool alignEnd;

  const _BudgetAmount({
    required this.label,
    required this.value,
    this.alignEnd = false,
  });

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: alignEnd
        ? CrossAxisAlignment.end
        : CrossAxisAlignment.start,
    children: [
      Text(
        label.toUpperCase(),
        style: GoogleFonts.dmSans(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: .5,
          color: AppColors.muted,
        ),
      ),
      const SizedBox(height: 3),
      Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.dmSans(
          fontSize: 15,
          fontWeight: FontWeight.w800,
          color: AppColors.ink,
        ),
      ),
    ],
  );
}

class _BudgetTransactions extends StatelessWidget {
  final BudgetRow budget;

  const _BudgetTransactions({required this.budget});

  @override
  Widget build(BuildContext context) {
    final start = _parseDate(budget.startDate);
    if (start == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _activityHeader(context),
          const SizedBox(height: 12),
          const _ActivityMessage('Transaction dates are unavailable.'),
        ],
      );
    }
    final end = _parseDate(budget.endDate) ?? DateTime.now();
    final period = PeriodSelection.range(_dateToken(start), _dateToken(end));
    return FutureBuilder<({List<TxnItem> items, int total})>(
      future: fetchTransactions(
        period: period,
        limit: 50,
        offset: 0,
        type: budget.budgetType,
        category: budget.categoryId,
      ),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _activityHeader(context),
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                ),
              ),
            ],
          );
        }
        if (snapshot.hasError) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _activityHeader(context),
              const SizedBox(height: 12),
              _ActivityMessage(
                'Could not load transactions: ${snapshot.error}',
              ),
            ],
          );
        }
        final items = snapshot.data?.items ?? const <TxnItem>[];
        if (items.isEmpty) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _activityHeader(context, total: 0),
              const SizedBox(height: 12),
              const _ActivityMessage(
                'No transactions counted towards this budget.',
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _activityHeader(
              context,
              total: snapshot.data?.total ?? items.length,
            ),
            const SizedBox(height: 12),
            for (final item in items)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: AppRadii.card,
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.receipt_long_outlined,
                        size: 19,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.dmSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              const Icon(
                                Icons.calendar_today_outlined,
                                size: 11,
                                color: AppColors.muted,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _formatDate(item.date),
                                style: GoogleFonts.dmSans(
                                  fontSize: 12,
                                  color: AppColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      '${item.type == 'expense' ? '−' : '+'}${formatCurrency(item.amount)}',
                      style: GoogleFonts.dmSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: item.type == 'expense'
                            ? AppColors.danger
                            : AppColors.successInk,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _activityHeader(BuildContext context, {int? total}) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'TRANSACTIONS',
            style: GoogleFonts.dmSans(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.1,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            'Budget activity',
            style: GoogleFonts.dmSans(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
        ],
      ),
      if (total != null)
        Text(
          '$total transaction${total == 1 ? '' : 's'}',
          style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
        ),
    ],
  );
}

class _ActivityMessage extends StatelessWidget {
  final String message;

  const _ActivityMessage(this.message);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: AppColors.card,
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.cardBorder),
    ),
    child: Text(
      message,
      style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
    ),
  );
}

class _TotalItem extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;

  const _TotalItem({
    required this.label,
    required this.value,
    this.valueColor = AppColors.ink,
  });

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Text(
          label,
          style: GoogleFonts.dmSans(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: AppColors.muted,
          ),
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: GoogleFonts.dmSans(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: -.25,
              color: valueColor,
            ),
          ),
        ),
      ],
    ),
  );
}

class _VerticalRule extends StatelessWidget {
  const _VerticalRule();
  @override
  Widget build(BuildContext context) =>
      const SizedBox(height: 34, child: VerticalDivider(color: AppColors.line));
}

class _BudgetMessage extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  const _BudgetMessage({
    required this.icon,
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(32),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 58, color: AppColors.muted),
        const SizedBox(height: 14),
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.bodyText),
        ),
        const SizedBox(height: 18),
        FilledButton(onPressed: onAction, child: Text(actionLabel)),
      ],
    ),
  );
}

class _DateField extends StatelessWidget {
  final String label;
  final DateTime? date;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  const _DateField({
    required this.label,
    required this.date,
    required this.onTap,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: AppRadii.card,
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: onClear == null
            ? const Icon(Icons.calendar_today_outlined, size: 18)
            : IconButton(
                onPressed: onClear,
                icon: const Icon(Icons.close, size: 18),
              ),
      ),
      child: Text(
        date == null ? 'Not set' : DateFormat('dd MMM yyyy').format(date!),
      ),
    ),
  );
}

class _StatusPill extends StatelessWidget {
  final String status;
  final String tone;
  const _StatusPill({required this.status, required this.tone});

  @override
  Widget build(BuildContext context) {
    final color = status == 'inactive' ? AppColors.muted : _toneColor(tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: AppRadii.pill,
      ),
      child: Text(
        _title(status),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _DetailTotal extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _DetailTotal({
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Text(
          label.toUpperCase(),
          style: GoogleFonts.dmSans(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: .45,
            color: AppColors.muted,
          ),
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: GoogleFonts.dmSans(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: valueColor ?? AppColors.ink,
            ),
          ),
        ),
      ],
    ),
  );
}

class _DetailDivider extends StatelessWidget {
  const _DetailDivider();

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 34,
    margin: const EdgeInsets.symmetric(horizontal: 8),
    color: AppColors.line,
  );
}

class _DetailBadge extends StatelessWidget {
  final String label;

  const _DetailBadge({required this.label});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: AppColors.statBackground,
      borderRadius: AppRadii.pill,
      border: Border.all(color: AppColors.line),
    ),
    child: Text(
      label,
      style: GoogleFonts.dmSans(
        fontSize: 12,
        fontWeight: FontWeight.w800,
        color: AppColors.bodyText,
      ),
    ),
  );
}

class _MetaRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const _MetaRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 13),
    child: Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: AppColors.primarySoft,
            borderRadius: AppRadii.control,
          ),
          child: Icon(icon, size: 17, color: AppColors.primary),
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: GoogleFonts.dmSans(fontSize: 12, color: AppColors.muted),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

String _title(String value) => value.isEmpty
    ? value
    : '${value.substring(0, 1).toUpperCase()}${value.substring(1)}';

DateTime? _parseDate(String? value) {
  if (value == null || value.isEmpty) return null;
  return DateTime.tryParse(value);
}

String _dateToken(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

String _formatDate(String value) {
  final date = DateTime.tryParse(value);
  return date == null ? value : DateFormat('dd MMM yyyy').format(date);
}

Color _toneColor(String tone) {
  switch (tone) {
    case 'red':
      return AppColors.danger;
    case 'orange':
      return AppColors.warning;
    case 'blue':
      return AppColors.primary;
    default:
      return AppColors.success;
  }
}

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/categories_api.dart';
import '../offline/offline_store.dart';
import '../services/dashboard_api.dart';
import '../state/period.dart';
import '../theme/app_colors.dart';
import '../widgets/app_shell.dart';
import '../widgets/dashboard_widgets.dart' show categoryIcon;

enum _Status { loading, ready, error }

const _transactionPageSize = 250;
const _fallbackColors = [
  '#0868B2',
  '#3B82F6',
  '#F59E0B',
  '#22C55E',
  '#EC4899',
  '#EF4444',
  '#14B8A6',
  '#8B5CF6',
];

class _CategoryRow {
  final Category category;
  final double current;
  final double previous;
  final List<TxnItem> transactions;
  final List<BudgetRow> budgets;
  final List<Category> children;

  const _CategoryRow({
    required this.category,
    required this.current,
    required this.previous,
    required this.transactions,
    required this.budgets,
    this.children = const [],
  });

  double get difference => current - previous;
  double? get changePercent => previous > 0
      ? difference / previous * 100
      : current > 0
      ? null
      : 0;
  double get budgetTotal => budgets.fold(0, (sum, item) => sum + item.limit);
}

class _SpendingSlice {
  final String label;
  final double amount;
  final Color color;

  const _SpendingSlice({
    required this.label,
    required this.amount,
    required this.color,
  });
}

class CategoriesPage extends StatefulWidget {
  const CategoriesPage({super.key});

  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> {
  _Status _status = _Status.loading;
  String? _error;
  List<Category> _categories = const [];
  List<TxnItem> _current = const [];
  List<TxnItem> _previous = const [];
  List<BudgetRow> _budgets = const [];
  int _generation = 0;

  void _onOfflineRefreshed() {
    if (mounted) _load();
  }

  @override
  void initState() {
    super.initState();
    offlineStore.refreshed.addListener(_onOfflineRefreshed);
    periodStore.addListener(_periodChanged);
    _load();
  }

  @override
  void dispose() {
    periodStore.removeListener(_periodChanged);
    offlineStore.refreshed.removeListener(_onOfflineRefreshed);
    super.dispose();
  }

  void _periodChanged() => unawaited(_load());

  Future<List<TxnItem>> _loadTransactions(PeriodSelection period) async {
    final items = <TxnItem>[];
    while (true) {
      final page = await fetchTransactions(
        period: period,
        limit: _transactionPageSize,
        offset: items.length,
        type: 'expense',
      );
      items.addAll(page.items);
      if (!page.hasMore) break;
    }
    return items;
  }

  Future<List<BudgetRow>> _loadBudgets(PeriodSelection period) async {
    // Budgets are outside the first offline milestone.
    if (await offlineStore.initialized) return [];
    final items = <BudgetRow>[];
    while (true) {
      final page = await fetchBudgetPage(
        period: period,
        limit: 100,
        offset: items.length,
        status: 'active',
      );
      items.addAll(page.items);
      if (page.items.isEmpty || items.length >= page.total) break;
    }
    return items;
  }

  PeriodSelection _previousPeriod(PeriodSelection current) {
    if (current.mode == PeriodMode.month) {
      final parts = current.month.split('-');
      final year = int.tryParse(parts.first) ?? DateTime.now().year;
      final month = parts.length > 1
          ? int.tryParse(parts[1]) ?? DateTime.now().month
          : DateTime.now().month;
      final previous = DateTime(year, month - 1);
      return PeriodSelection.month(
        '${previous.year}-${previous.month.toString().padLeft(2, '0')}',
      );
    }
    final start = DateTime.parse('${current.fromDate}T00:00:00');
    final end = DateTime.parse('${current.toDate}T00:00:00');
    final days = end.difference(start).inDays + 1;
    final previousEnd = start.subtract(const Duration(days: 1));
    final previousStart = previousEnd.subtract(Duration(days: days - 1));
    return PeriodSelection.range(
      formatDateOnly(previousStart),
      formatDateOnly(previousEnd),
    );
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _status = _Status.loading;
      _error = null;
    });
    try {
      final period = periodStore.value;
      final results = await Future.wait([
        getCategories(type: 'expense'),
        _loadTransactions(period),
        _loadTransactions(_previousPeriod(period)),
        _loadBudgets(period),
      ]);
      if (!mounted || generation != _generation) return;
      setState(() {
        _categories = results[0] as List<Category>;
        _current = results[1] as List<TxnItem>;
        _previous = results[2] as List<TxnItem>;
        _budgets = (results[3] as List<BudgetRow>)
            .where((item) => item.budgetType == 'expense')
            .toList();
        _status = _Status.ready;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _status = _Status.error;
        _error = '$error';
      });
    }
  }

  String _key(String value) => value.trim().toLowerCase();

  List<_CategoryRow> get _rows {
    final categoryById = {
      for (final category in _categories) category.id: category,
    };
    final categoryByName = {
      for (final category in _categories) _key(category.name): category,
    };
    Category groupFor(Category category) => category.parentCategoryId == null
        ? category
        : categoryById[category.parentCategoryId] ?? category;
    String transactionGroupName(TxnItem transaction) {
      final category = categoryByName[_key(transaction.categoryName)];
      return _key(
        category == null ? transaction.categoryName : groupFor(category).name,
      );
    }

    final currentByName = <String, List<TxnItem>>{};
    final previousByName = <String, List<TxnItem>>{};
    for (final transaction in _current) {
      currentByName
          .putIfAbsent(transactionGroupName(transaction), () => [])
          .add(transaction);
    }
    for (final transaction in _previous) {
      previousByName
          .putIfAbsent(transactionGroupName(transaction), () => [])
          .add(transaction);
    }
    final rows = _categories
        .where((category) => category.parentCategoryId == null)
        .map((category) {
          final current =
              currentByName[_key(category.name)] ?? const <TxnItem>[];
          final previous =
              previousByName[_key(category.name)] ?? const <TxnItem>[];
          final childIds = _categories
              .where((candidate) => candidate.parentCategoryId == category.id)
              .map((candidate) => '${candidate.id}')
              .toSet();
          return _CategoryRow(
            category: category,
            current: current.fold(0, (sum, item) => sum + item.amount),
            previous: previous.fold(0, (sum, item) => sum + item.amount),
            transactions: current,
            budgets: _budgets
                .where(
                  (budget) =>
                      budget.categoryId == '${category.id}' ||
                      childIds.contains(budget.categoryId),
                )
                .toList(),
            children: _categories
                .where((candidate) => candidate.parentCategoryId == category.id)
                .toList(),
          );
        })
        .toList();
    rows.sort((a, b) {
      final amount = b.current.compareTo(a.current);
      return amount != 0 ? amount : a.category.name.compareTo(b.category.name);
    });
    return rows;
  }

  Future<void> _add() async {
    final changed = await Navigator.of(context).pushNamed('/category-add');
    if (changed == true && mounted) await _load();
  }

  Future<void> _edit(Category category) async {
    if (!category.isCustom) return;
    final changed = await Navigator.of(context)
        .pushNamed('/category-edit', arguments: category);
    if (changed == true && mounted) await _load();
  }

  Future<void> _showDetails(_CategoryRow row) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.card,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppRadii.sheetRadius),
      ),
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .68,
        minChildSize: .45,
        maxChildSize: .92,
        builder: (_, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 30),
          children: [
            Row(
              children: [
                _categoryIcon(row.category, size: 58),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.category.name,
                        style: ink(
                          AppTextSizes.titleLarge,
                          weight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        row.category.isCustom
                            ? 'Custom category'
                            : 'System category',
                        style: ink(AppTextSizes.small, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                if (row.category.isCustom)
                  IconButton.filledTonal(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      _edit(row.category);
                    },
                    tooltip: 'Edit category',
                    icon: const Icon(Icons.edit_outlined),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: _detailStat('Spent', formatCurrency(row.current)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _detailStat(
                    'Budget',
                    row.budgets.isEmpty
                        ? 'Not set'
                        : formatCurrency(row.budgetTotal),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            Text(
              'TRANSACTIONS · ${periodStore.value.label.toUpperCase()}',
              style: ink(
                AppTextSizes.caption,
                weight: FontWeight.w700,
                color: AppColors.muted,
              ).copyWith(letterSpacing: 1.1),
            ),
            const SizedBox(height: 10),
            if (row.transactions.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 38),
                alignment: Alignment.center,
                child: Column(
                  children: [
                    const Icon(
                      Icons.receipt_long_outlined,
                      size: 36,
                      color: AppColors.muted,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'No transactions this period',
                      style: ink(AppTextSizes.body, weight: FontWeight.w600),
                    ),
                  ],
                ),
              )
            else
              ...row.transactions.map(_transactionTile),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return AppShell(
      title: 'Categories',
      sub: 'Understand where your money goes',
      selectedId: 'categories',
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: _load,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 0, 18),
                  sliver: SliverToBoxAdapter(child: _overview(rows)),
                ),
                if (_status == _Status.loading)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: CircularProgressIndicator(
                        color: AppColors.primary,
                      ),
                    ),
                  )
                else if (_status == _Status.error)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _errorState(),
                  )
                else if (rows.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _emptyState(),
                  )
                else ...[
                  SliverToBoxAdapter(child: _sectionHeader(rows.length)),
                  SliverList.separated(
                    itemCount: rows.length,
                    itemBuilder: (_, index) => _row(rows[index], index),
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: MediaQuery.sizeOf(context).width > 640
                          ? 170
                          : 104,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Positioned(
            right: 20,
            bottom: MediaQuery.sizeOf(context).width > 640 ? 86 : 20,
            child: FloatingActionButton(
              onPressed: _add,
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
              elevation: 4,
              focusElevation: 4,
              hoverElevation: 5,
              highlightElevation: 2,
              tooltip: 'Add category',
              child: const Icon(Icons.add_rounded),
            ),
          ),
        ],
      ),
    );
  }

  Widget _overview(List<_CategoryRow> rows) {
    final spent = rows.fold<double>(0, (sum, row) => sum + row.current);
    final chartRows = rows.where((row) => row.current > 0).toList();
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 17, 18, 18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: AppRadii.card,
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadowSubtle,
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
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
                      'SPENDING BREAKDOWN',
                      style: ink(
                        AppTextSizes.caption,
                        weight: FontWeight.w700,
                        color: AppColors.primary,
                      ).copyWith(letterSpacing: 1.15),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Where your money went',
                      style: ink(
                        AppTextSizes.bodyLarge,
                        weight: FontWeight.w700,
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
                  color: AppColors.primarySoft,
                  borderRadius: AppRadii.pill,
                ),
                child: Text(
                  periodStore.value.label,
                  style: ink(
                    AppTextSizes.caption,
                    weight: FontWeight.w600,
                    color: AppColors.primaryStrong,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          _categoryChart(chartRows, spent),
        ],
      ),
    );
  }

  Widget _categoryChart(List<_CategoryRow> rows, double spent) {
    if (_status == _Status.loading) {
      return const SizedBox(
        height: 178,
        child: Center(
          child: CircularProgressIndicator(
            color: AppColors.primary,
            strokeWidth: 2,
          ),
        ),
      );
    }
    if (rows.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        decoration: BoxDecoration(
          color: AppColors.pageBackground,
          borderRadius: AppRadii.card,
        ),
        child: Text(
          'No category spending in this period',
          textAlign: TextAlign.center,
          style: ink(
            AppTextSizes.small,
            weight: FontWeight.w600,
            color: AppColors.muted,
          ),
        ),
      );
    }

    final slices = <_SpendingSlice>[];
    final visibleCount = rows.length > 6 ? 5 : rows.length;
    for (var index = 0; index < visibleCount; index++) {
      final row = rows[index];
      slices.add(
        _SpendingSlice(
          label: row.category.name,
          amount: row.current,
          color: _color(row.category.colorCode, index),
        ),
      );
    }
    if (visibleCount < rows.length) {
      slices.add(
        _SpendingSlice(
          label: 'Other categories',
          amount: rows
              .skip(visibleCount)
              .fold(0, (sum, row) => sum + row.current),
          color: const Color(0xFF94A3B8),
        ),
      );
    }

    return SizedBox(
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final donut = _donutChart(slices, spent);
          final legend = _chartLegend(slices, spent);
          if (constraints.maxWidth < 350) {
            return Column(
              children: [donut, const SizedBox(height: 16), legend],
            );
          }
          return Row(
            children: [
              donut,
              const SizedBox(width: 18),
              Expanded(child: legend),
            ],
          );
        },
      ),
    );
  }

  Widget _donutChart(List<_SpendingSlice> slices, double spent) => SizedBox(
    width: 142,
    height: 142,
    child: Stack(
      fit: StackFit.expand,
      children: [
        CustomPaint(painter: _DonutChartPainter(slices)),
        Center(
          child: SizedBox(
            width: 92,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Spent',
                  style: ink(AppTextSizes.small, color: AppColors.muted),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    formatCurrency(spent),
                    maxLines: 1,
                    style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _chartLegend(List<_SpendingSlice> slices, double spent) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var index = 0; index < slices.length; index++) ...[
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: slices[index].color,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                slices[index].label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ink(AppTextSizes.small, weight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${(slices[index].amount / spent * 100).toStringAsFixed(1)}%',
              style: ink(AppTextSizes.small, weight: FontWeight.w700),
            ),
          ],
        ),
        if (index != slices.length - 1) const SizedBox(height: 11),
      ],
    ],
  );

  Widget _sectionHeader(int count) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'ALL CATEGORIES',
                style: ink(
                  AppTextSizes.caption,
                  weight: FontWeight.w700,
                  color: AppColors.muted,
                ).copyWith(letterSpacing: 1.1),
              ),
              const SizedBox(height: 3),
              Text(
                'Expense comparison',
                style: ink(AppTextSizes.title, weight: FontWeight.w700),
              ),
            ],
          ),
        ),
        Text(
          '$count total',
          style: ink(
            AppTextSizes.small,
            weight: FontWeight.w600,
            color: AppColors.muted,
          ),
        ),
      ],
    ),
  );

  Widget _row(_CategoryRow row, int index) {
    final change = row.changePercent;
    final rising = row.difference > 0;
    final falling = row.difference < 0;
    final changeColor = rising
        ? AppColors.dangerInk
        : falling
        ? AppColors.successInk
        : AppColors.muted;
    return Material(
      color: AppColors.card,
      borderRadius: AppRadii.card,
      child: InkWell(
        onTap: () => _showDetails(row),
        borderRadius: AppRadii.card,
        child: Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            borderRadius: AppRadii.card,
            border: Border.all(color: AppColors.cardBorder),
          ),
          child: Row(
            children: [
              _categoryIcon(row.category, index: index),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            row.category.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ink(
                              AppTextSizes.body,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (row.category.isCustom) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primarySoft,
                              borderRadius: AppRadii.pill,
                            ),
                            child: Text(
                              'CUSTOM',
                              style: ink(
                                AppTextSizes.caption,
                                weight: FontWeight.w700,
                                color: AppColors.primaryStrong,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${row.children.isEmpty ? '' : '${row.children.length} subcategories · '}'
                      '${row.transactions.length} ${row.transactions.length == 1 ? 'transaction' : 'transactions'}'
                      '${row.budgets.isEmpty ? '' : ' · ${formatCurrency(row.budgetTotal)} budget'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ink(AppTextSizes.small, color: AppColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    formatCurrency(row.current),
                    style: ink(AppTextSizes.label, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        rising
                            ? Icons.arrow_upward_rounded
                            : falling
                            ? Icons.arrow_downward_rounded
                            : Icons.arrow_forward_rounded,
                        size: 12,
                        color: changeColor,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        change == null
                            ? 'New'
                            : '${change.abs().toStringAsFixed(1)}%',
                        style: ink(
                          AppTextSizes.caption,
                          weight: FontWeight.w600,
                          color: changeColor,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _categoryIcon(Category category, {int index = 0, double size = 48}) {
    final color = _color(category.colorCode, index);
    final icon = category.icon?.trim() ?? '';
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: .11),
        borderRadius: BorderRadius.circular(size * .34),
      ),
      child: _looksLikeGlyph(icon)
          ? Text(icon, style: TextStyle(fontSize: size * .46))
          : Icon(categoryIcon(icon), color: color, size: size * .48),
    );
  }

  bool _looksLikeGlyph(String value) =>
      value.isNotEmpty &&
      !RegExp(r'^[a-z0-9 _-]+$', caseSensitive: false).hasMatch(value);

  Color _color(String? raw, int index) {
    final candidate = raw?.trim().replaceFirst('#', '');
    final fallback = _fallbackColors[index % _fallbackColors.length].substring(
      1,
    );
    final valid =
        candidate != null && RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(candidate);
    return Color(int.parse('FF${valid ? candidate : fallback}', radix: 16));
  }

  Widget _detailStat(String label, String value) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: AppColors.pageBackground,
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.cardBorder),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: ink(AppTextSizes.small, color: AppColors.muted)),
        const SizedBox(height: 5),
        Text(
          value,
          style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w700),
        ),
      ],
    ),
  );

  Widget _transactionTile(TxnItem transaction) {
    final date = DateTime.tryParse(transaction.date);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  transaction.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ink(AppTextSizes.label, weight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    if (date != null) DateFormat('d MMM y').format(date),
                    if (transaction.sourceAccountName.isNotEmpty)
                      transaction.sourceAccountName,
                  ].join(' · '),
                  style: ink(AppTextSizes.small, color: AppColors.muted),
                ),
              ],
            ),
          ),
          Text(
            '-${formatCurrency(transaction.amount)}',
            style: ink(AppTextSizes.small, weight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _errorState() => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.cloud_off_outlined,
            size: 42,
            color: AppColors.muted,
          ),
          const SizedBox(height: 12),
          Text(
            'Could not load categories',
            style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(
            _error ?? '',
            textAlign: TextAlign.center,
            style: ink(AppTextSizes.small, color: AppColors.muted),
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            label: const Text('Try again'),
          ),
        ],
      ),
    ),
  );

  Widget _emptyState() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.local_offer_outlined,
          size: 42,
          color: AppColors.muted,
        ),
        const SizedBox(height: 12),
        Text(
          'No expense categories found',
          style: ink(AppTextSizes.bodyLarge, weight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Text(
          'Create a category to organize your spending.',
          style: ink(AppTextSizes.small, color: AppColors.muted),
        ),
      ],
    ),
  );
}

class _DonutChartPainter extends CustomPainter {
  final List<_SpendingSlice> slices;

  const _DonutChartPainter(this.slices);

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 22.0;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - strokeWidth / 2;
    final bounds = Rect.fromCircle(center: center, radius: radius);
    final total = slices.fold<double>(0, (sum, slice) => sum + slice.amount);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = AppColors.primarySoft
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );
    if (total <= 0) return;

    var startAngle = -math.pi / 2;
    for (final slice in slices) {
      final sweepAngle = slice.amount / total * math.pi * 2;
      final gap = sweepAngle > .08 ? .018 : 0.0;
      canvas.drawArc(
        bounds,
        startAngle + gap / 2,
        math.max(0, sweepAngle - gap),
        false,
        Paint()
          ..color = slice.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.butt,
      );
      startAngle += sweepAngle;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutChartPainter oldDelegate) {
    if (oldDelegate.slices.length != slices.length) return true;
    for (var index = 0; index < slices.length; index++) {
      final oldSlice = oldDelegate.slices[index];
      final slice = slices[index];
      if (oldSlice.amount != slice.amount || oldSlice.color != slice.color) {
        return true;
      }
    }
    return false;
  }
}

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../utils/haptics.dart';
import 'selection_controls.dart';

class AppCategoryOption {
  final String id;
  final String name;
  final String type;
  final String? group;
  final String? subtitle;
  final IconData icon;

  const AppCategoryOption({
    required this.id,
    required this.name,
    required this.icon,
    this.type = '',
    this.group,
    this.subtitle,
  });

  String get displayName {
    final visibleGroup = group?.trim();
    return visibleGroup?.isNotEmpty == true ? '$visibleGroup · $name' : name;
  }
}

class AppCategoryPickerField extends StatelessWidget {
  final String? value;
  final List<AppCategoryOption> categories;
  final ValueChanged<String?> onChanged;
  final String? label;
  final String hint;
  final String title;
  final bool enabled;
  final bool includeAll;
  final String allLabel;
  final String allSubtitle;
  final String emptyMessage;
  final bool showType;
  final FormFieldValidator<String>? validator;

  const AppCategoryPickerField({
    super.key,
    required this.value,
    required this.categories,
    required this.onChanged,
    this.label = 'Category',
    this.hint = 'Choose a category',
    this.title = 'Choose category',
    this.enabled = true,
    this.includeAll = false,
    this.allLabel = 'All categories',
    this.allSubtitle = 'Don’t limit by category',
    this.emptyMessage = 'No categories are available yet.',
    this.showType = false,
    this.validator,
  });

  @override
  Widget build(BuildContext context) {
    final selected = categories
        .where((category) => category.id == value)
        .firstOrNull;
    final isAll = includeAll && (value?.isEmpty ?? true);

    return FormField<String>(
      key: ValueKey('category-picker:$value:${categories.length}'),
      initialValue: value,
      validator: validator,
      builder: (field) => Semantics(
        button: true,
        enabled: enabled,
        label: label ?? 'Category',
        value: isAll ? allLabel : selected?.displayName ?? hint,
        child: InkWell(
          onTap: !enabled
              ? null
              : () async {
                  final result = await showAppCategoryPicker(
                    context: context,
                    categories: categories,
                    selected: value,
                    title: title,
                    includeAll: includeAll,
                    allLabel: allLabel,
                    allSubtitle: allSubtitle,
                    emptyMessage: emptyMessage,
                    showType: showType,
                  );
                  if (result == null) return;
                  field.didChange(result);
                  onChanged(result);
                },
          borderRadius: AppRadii.card,
          child: InputDecorator(
            isEmpty: selected == null && !isAll,
            decoration: InputDecoration(
              labelText: label,
              errorText: field.errorText,
              enabled: enabled,
              prefixIcon: Icon(
                selected?.icon ?? Icons.category_outlined,
                size: 19,
                color: selected == null ? AppColors.muted : AppColors.primary,
              ),
              suffixIcon: const Icon(Icons.keyboard_arrow_down_rounded),
            ),
            child: Text(
              isAll ? allLabel : selected?.displayName ?? hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textStyle(
                AppTextSizes.label,
                color: selected == null && !isAll
                    ? AppColors.muted
                    : AppColors.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<String?> showAppCategoryPicker({
  required BuildContext context,
  required List<AppCategoryOption> categories,
  String? selected,
  String title = 'Choose category',
  bool includeAll = false,
  String allLabel = 'All categories',
  String allSubtitle = 'Don’t limit by category',
  String emptyMessage = 'No categories are available yet.',
  bool showType = false,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppColors.card,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: AppRadii.sheetRadius),
    ),
    builder: (context) => _AppCategoryPickerSheet(
      categories: categories,
      selected: selected,
      title: title,
      includeAll: includeAll,
      allLabel: allLabel,
      allSubtitle: allSubtitle,
      emptyMessage: emptyMessage,
      showType: showType,
    ),
  );
}

class _AppCategoryPickerSheet extends StatefulWidget {
  final List<AppCategoryOption> categories;
  final String? selected;
  final String title;
  final bool includeAll;
  final String allLabel;
  final String allSubtitle;
  final String emptyMessage;
  final bool showType;

  const _AppCategoryPickerSheet({
    required this.categories,
    required this.selected,
    required this.title,
    required this.includeAll,
    required this.allLabel,
    required this.allSubtitle,
    required this.emptyMessage,
    required this.showType,
  });

  @override
  State<_AppCategoryPickerSheet> createState() =>
      _AppCategoryPickerSheetState();
}

class _AppCategoryPickerSheetState extends State<_AppCategoryPickerSheet> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _typeLabel(String type) {
    switch (type.toLowerCase()) {
      case 'expense':
        return 'Expenses';
      case 'income':
        return 'Income';
      default:
        return type;
    }
  }

  String _groupLabel(AppCategoryOption category) {
    final group = category.group?.trim();
    final visibleGroup = group?.isNotEmpty == true
        ? group!
        : 'Other categories';
    final type = _typeLabel(category.type);
    return widget.showType && type.isNotEmpty
        ? '$type · $visibleGroup'
        : visibleGroup;
  }

  void _select(String value) {
    AppHaptics.selection();
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();
    final categories =
        widget.categories.where((category) {
          if (query.isEmpty) return true;
          return category.name.toLowerCase().contains(query) ||
              (category.group?.toLowerCase().contains(query) ?? false) ||
              _typeLabel(category.type).toLowerCase().contains(query);
        }).toList()..sort((a, b) {
          final groupComparison = _groupLabel(a)
              .toLowerCase()
              .compareTo(_groupLabel(b).toLowerCase());
          return groupComparison != 0
              ? groupComparison
              : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });

    final rows = <Object>[];
    String? previousGroup;
    for (final category in categories) {
      final group = _groupLabel(category);
      if (group != previousGroup) rows.add(_CategoryGroup(group));
      rows.add(category);
      previousGroup = group;
    }

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .72,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      style: textStyle(
                        AppTextSizes.titleLarge,
                        weight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: 'Close category picker',
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _searchController,
                onChanged: (_) => setState(() {}),
                style: textStyle(AppTextSizes.body, color: AppColors.ink),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search categories',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () => setState(_searchController.clear),
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child:
                  categories.isEmpty && (query.isNotEmpty || !widget.includeAll)
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          query.isEmpty
                              ? widget.emptyMessage
                              : 'No categories match “${_searchController.text.trim()}”.',
                          textAlign: TextAlign.center,
                          style: textStyle(
                            AppTextSizes.body,
                            color: AppColors.bodyText,
                          ),
                        ),
                      ),
                    )
                  : ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(
                        12,
                        0,
                        12,
                        MediaQuery.paddingOf(context).bottom + 20,
                      ),
                      itemCount:
                          rows.length +
                          (query.isEmpty && widget.includeAll ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (query.isEmpty && widget.includeAll && index == 0) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: AppSelectionOptionTile(
                              title: widget.allLabel,
                              subtitle: widget.allSubtitle,
                              fallbackIcon: Icons.apps_rounded,
                              selected: widget.selected?.isEmpty ?? true,
                              onTap: () => _select(''),
                            ),
                          );
                        }
                        final offset = query.isEmpty && widget.includeAll
                            ? 1
                            : 0;
                        final row = rows[index - offset];
                        if (row is _CategoryGroup) {
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(10, 14, 10, 6),
                            child: Text(
                              row.label.toUpperCase(),
                              style: textStyle(
                                AppTextSizes.caption,
                                weight: FontWeight.w700,
                                color: AppColors.muted,
                              ).copyWith(letterSpacing: 1.05),
                            ),
                          );
                        }
                        final category = row as AppCategoryOption;
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: AppSelectionOptionTile(
                            title: category.name,
                            subtitle: category.subtitle,
                            fallbackIcon: category.icon,
                            selected: widget.selected == category.id,
                            onTap: () => _select(category.id),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryGroup {
  final String label;

  const _CategoryGroup(this.label);
}

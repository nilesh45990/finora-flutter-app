import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../utils/haptics.dart';
import '../constants/budgets.dart';
import '../services/dashboard_api.dart';
import '../theme/app_colors.dart';
import '../utils/navigation.dart';
import '../widgets/category_picker.dart';
import '../widgets/dashboard_widgets.dart';
import '../widgets/selection_controls.dart';

const double _editorWidth = 640;
const List<int> _thresholdOptions = [50, 75, 80, 90, 100];

class BudgetAddPage extends StatelessWidget {
  const BudgetAddPage({super.key});

  @override
  Widget build(BuildContext context) {
    final arguments = ModalRoute.of(context)?.settings.arguments;
    final preset = arguments is Map ? arguments['preset'] : null;
    return BudgetEditorPage(preset: preset is BudgetPreset ? preset : null);
  }
}

class BudgetEditPage extends StatelessWidget {
  final BudgetRow budget;

  const BudgetEditPage({super.key, required this.budget});

  @override
  Widget build(BuildContext context) => BudgetEditorPage(budget: budget);
}

class BudgetEditorPage extends StatefulWidget {
  final BudgetRow? budget;
  final BudgetPreset? preset;

  const BudgetEditorPage({super.key, this.budget, this.preset});

  @override
  State<BudgetEditorPage> createState() => _BudgetEditorPageState();
}

class _BudgetEditorPageState extends State<BudgetEditorPage> {
  final _formKey = GlobalKey<FormState>();
  final _scrollController = ScrollController();
  late final TextEditingController _name;
  late final TextEditingController _amount;
  late final TextEditingController _notes;

  List<CategoryOption> _categories = const [];
  String _type = 'expense';
  int? _categoryId;
  String _period = 'monthly';
  DateTime _startDate = DateTime.now();
  DateTime? _endDate;
  Set<int> _thresholds = {80, 100};
  bool _active = true;
  bool _loading = true;
  bool _saving = false;
  bool _submitted = false;
  String? _loadError;
  String? _saveError;

  bool get _editing => widget.budget != null;

  Color get _accent =>
      _type == 'income' ? AppColors.successInk : AppColors.primary;

  List<CategoryOption> get _availableCategories => _categories
      .where((category) => category.type.toLowerCase() == _type)
      .toList();

  bool _isParentCategory(CategoryOption category) =>
      _categories.any((child) => child.parentCategoryId == category.id);

  @override
  void initState() {
    super.initState();
    final budget = widget.budget;
    final preset = budget == null ? widget.preset : null;
    _name = TextEditingController(text: budget?.name ?? preset?.name ?? '');
    _amount = TextEditingController(
      text: budget != null
          ? budget.limit.toStringAsFixed(2)
          : preset?.amount.toStringAsFixed(0) ?? '',
    );
    _notes = TextEditingController(text: budget?.notes ?? preset?.notes ?? '');
    _type = budget?.budgetType.toLowerCase() == 'income' ? 'income' : 'expense';
    _categoryId = int.tryParse(budget?.categoryId ?? '') ?? preset?.categoryId;
    _period =
        const {
          'weekly',
          'monthly',
          'yearly',
          'custom',
        }.contains(budget?.period.toLowerCase())
        ? budget!.period.toLowerCase()
        : 'monthly';
    _startDate = _parseDate(budget?.startDate) ?? DateTime.now();
    _endDate =
        _parseDate(budget?.endDate) ??
        (_period == 'custom' ? null : _automaticEndDate(_startDate, _period));
    _thresholds = {
      ...(budget?.alertThresholds.isNotEmpty == true
          ? budget!.alertThresholds
          : const [80, 100]),
    };
    _active = budget?.status.toLowerCase() != 'inactive';
    _loadCategories();
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _notes.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final categories = await fetchCategories();
      if (!mounted) return;
      setState(() {
        _categories = categories;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error.toString();
        _loading = false;
      });
    }
  }

  void _changeType(String type) {
    if (_type == type) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _type = type;
      _categoryId = null;
      _submitted = false;
      _saveError = null;
    });
  }

  Future<void> _pickCategory() async {
    FocusScope.of(context).unfocus();
    final selected = await showAppCategoryPicker(
      context: context,
      title: _type == 'income'
          ? 'Choose income category'
          : 'Choose spending category',
      selected: _categoryId?.toString(),
      categories: [
        for (final category in _availableCategories)
          AppCategoryOption(
            id: '${category.id}',
            name: category.name,
            type: category.type,
            group: _isParentCategory(category)
                ? 'Category groups'
                : category.parentName,
            subtitle: _isParentCategory(category)
                ? 'Includes all subcategories'
                : null,
            icon: categoryIcon(category.icon),
          ),
      ],
    );
    if (selected != null && mounted) {
      setState(() => _categoryId = int.tryParse(selected));
    }
  }

  Future<void> _pickPeriod() async {
    FocusScope.of(context).unfocus();
    const choices = [
      _Choice(value: 'weekly', label: 'Weekly', icon: Icons.view_week_outlined),
      _Choice(
        value: 'monthly',
        label: 'Monthly',
        icon: Icons.calendar_view_month_outlined,
      ),
      _Choice(
        value: 'yearly',
        label: 'Yearly',
        icon: Icons.calendar_today_outlined,
      ),
      _Choice(
        value: 'custom',
        label: 'Custom range',
        icon: Icons.date_range_outlined,
      ),
    ];
    final selected = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      backgroundColor: AppColors.card,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: AppRadii.sheetRadius),
      ),
      builder: (context) => _ChoiceSheet<String>(
        title: 'Budget period',
        choices: choices,
        selected: _period,
        emptyMessage: '',
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _period = selected;
      _endDate = _period == 'custom'
          ? null
          : _automaticEndDate(_startDate, _period);
    });
  }

  Future<void> _pickDate({required bool end}) async {
    FocusScope.of(context).unfocus();
    final picked = await showDatePicker(
      context: context,
      initialDate: end ? (_endDate ?? _startDate) : _startDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (end) {
        _endDate = picked;
      } else {
        _startDate = picked;
        if (_period == 'custom') {
          if (_endDate != null && _endDate!.isBefore(picked)) _endDate = null;
        } else {
          _endDate = _automaticEndDate(picked, _period);
        }
      }
    });
  }

  Future<void> _save() async {
    if (_saving || _loading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _submitted = true;
      _saveError = null;
    });
    if (!_formKey.currentState!.validate()) {
      _scrollToTop();
      return;
    }
    if (_period == 'custom' && _endDate == null) {
      setState(() => _saveError = 'Choose an end date for the custom period.');
      _scrollToTop();
      return;
    }
    if (_endDate != null && _endDate!.isBefore(_startDate)) {
      setState(
        () => _saveError = 'End date must be on or after the start date.',
      );
      _scrollToTop();
      return;
    }

    setState(() => _saving = true);
    try {
      final thresholds = _thresholds.toList()..sort();
      final values = (
        name: _name.text.trim(),
        amount: double.parse(_amount.text.trim()),
        categoryId: '$_categoryId',
        period: _period,
        budgetType: _type,
        startDate: _dateToken(_startDate),
        endDate: _endDate == null ? null : _dateToken(_endDate!),
        alertThresholds: thresholds,
        notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        status: _active ? 'active' : 'inactive',
      );
      if (_editing) {
        await updateBudget(
          id: widget.budget!.id,
          name: values.name,
          amount: values.amount,
          categoryId: values.categoryId,
          period: values.period,
          budgetType: values.budgetType,
          startDate: values.startDate,
          endDate: values.endDate,
          alertThresholds: values.alertThresholds,
          notes: values.notes,
          status: values.status,
        );
      } else {
        await createBudget(
          name: values.name,
          amount: values.amount,
          categoryId: values.categoryId,
          period: values.period,
          budgetType: values.budgetType,
          startDate: values.startDate,
          endDate: values.endDate,
          alertThresholds: values.alertThresholds,
          notes: values.notes,
          status: values.status,
        );
      }
      if (!mounted) return;
      setState(() => _saving = false);
      await WidgetsBinding.instance.endOfFrame;
      AppHaptics.success();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = error.toString();
      });
    }
  }

  void _scrollToTop() {
    _scrollController.animateTo(
      0,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = !_loading && _loadError == null;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: AppColors.pageBackground,
        appBar: AppBar(
          backgroundColor: AppColors.pageBackground,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          centerTitle: true,
          systemOverlayStyle: SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: AppColors.card,
            systemNavigationBarIconBrightness: Brightness.dark,
          ),
          leading: IconButton(
            onPressed: _saving ? null : () => goBackOrTo(context, '/budget'),
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(
            _editing ? 'Edit budget' : 'New budget',
            style: ink(AppTextSizes.title, weight: FontWeight.w600),
          ),
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                )
              : _loadError != null
              ? _loadFailure()
              : _form(),
        ),
        bottomNavigationBar:
            ready && MediaQuery.viewInsetsOf(context).bottom == 0
            ? _saveBar()
            : null,
      ),
    );
  }

  Widget _form() {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            controller: _scrollController,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _editorWidth),
                child: AbsorbPointer(
                  absorbing: _saving,
                  child: Form(
                    key: _formKey,
                    autovalidateMode: _submitted
                        ? AutovalidateMode.onUserInteraction
                        : AutovalidateMode.disabled,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _typeSelector(),
                        const SizedBox(height: 16),
                        _amountCard(),
                        const SizedBox(height: 24),
                        _sectionLabel('PLAN DETAILS'),
                        const SizedBox(height: 10),
                        _planCard(),
                        const SizedBox(height: 24),
                        _sectionLabel('MAKE IT YOURS'),
                        const SizedBox(height: 10),
                        _detailsCard(),
                        const SizedBox(height: 24),
                        _sectionLabel('NOTIFICATIONS'),
                        const SizedBox(height: 10),
                        _alertsCard(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (keyboardOpen) _saveBar(),
      ],
    );
  }

  Widget _typeSelector() => _whiteCard(
    Padding(
      padding: const EdgeInsets.all(5),
      child: Row(
        children: [
          _typeOption(
            value: 'expense',
            label: 'Spending limit',
            icon: Icons.trending_down_rounded,
          ),
          _typeOption(
            value: 'income',
            label: 'Income target',
            icon: Icons.trending_up_rounded,
          ),
        ],
      ),
    ),
  );

  Widget _typeOption({
    required String value,
    required String label,
    required IconData icon,
  }) {
    final selected = _type == value;
    return Expanded(
      child: Semantics(
        selected: selected,
        child: Material(
          color: selected ? _accent : Colors.transparent,
          borderRadius: AppRadii.card,
          child: InkWell(
            onTap: () => _changeType(value),
            borderRadius: AppRadii.card,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 20,
                    color: selected ? Colors.white : AppColors.bodyText,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: ink(
                      AppTextSizes.small,
                      weight: FontWeight.w600,
                      color: selected ? Colors.white : AppColors.bodyText,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _amountCard() => Container(
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
    decoration: BoxDecoration(
      color: _type == 'income'
          ? AppColors.successSoft
          : AppColors.primarySoft.withValues(alpha: .6),
      borderRadius: AppRadii.pagePanel,
    ),
    child: Column(
      children: [
        Text(
          _type == 'income' ? 'How much do you expect?' : 'Set your limit',
          style: ink(
            AppTextSizes.label,
            weight: FontWeight.w500,
            color: AppColors.bodyText,
          ),
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.next,
          textAlign: TextAlign.center,
          style: ink(
            AppTextSizes.hero,
            weight: FontWeight.w600,
            color: _accent,
          ).copyWith(letterSpacing: -1),
          cursorColor: _accent,
          validator: (value) {
            final parsed = double.tryParse(value?.trim() ?? '');
            return parsed == null || !parsed.isFinite || parsed <= 0
                ? 'Enter an amount greater than zero.'
                : null;
          },
          decoration: InputDecoration(
            prefixIcon: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                '₹',
                style: ink(
                  AppTextSizes.displayLarge,
                  weight: FontWeight.w500,
                  color: _accent,
                ),
              ),
            ),
            prefixIconConstraints: const BoxConstraints(minWidth: 32),
            hintText: '0.00',
            hintStyle: ink(
              AppTextSizes.hero,
              weight: FontWeight.w600,
              color: _accent.withValues(alpha: .35),
            ),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            errorBorder: InputBorder.none,
            focusedErrorBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 8),
            errorMaxLines: 2,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'INR · Indian rupee',
          style: ink(AppTextSizes.small, color: AppColors.bodyText),
        ),
      ],
    ),
  );

  Widget _planCard() {
    final category = _availableCategories
        .where((item) => item.id == _categoryId)
        .firstOrNull;
    return _whiteCard(
      Column(
        children: [
          FormField<int>(
            key: ValueKey('$_type-$_categoryId'),
            initialValue: _categoryId,
            validator: (value) =>
                value == null ? 'Choose a category to continue.' : null,
            builder: (field) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SelectionRow(
                  title: 'Category',
                  value: category?.displayName ?? 'Choose a category',
                  icon: category == null
                      ? Icons.category_outlined
                      : categoryIcon(category.icon),
                  selected: category != null,
                  onTap: _pickCategory,
                ),
                if (field.hasError)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                    child: Text(
                      field.errorText!,
                      style: ink(
                        AppTextSizes.small,
                        color: AppColors.dangerInk,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, indent: 62, color: AppColors.line),
          _SelectionRow(
            title: 'Repeats',
            value: _periodLabel(_period),
            icon: Icons.autorenew_rounded,
            selected: true,
            onTap: _pickPeriod,
          ),
          const Divider(height: 1, indent: 62, color: AppColors.line),
          _SelectionRow(
            title: 'Starts on',
            value: DateFormat('EEE, d MMM yyyy').format(_startDate),
            icon: Icons.calendar_today_outlined,
            selected: true,
            onTap: () => _pickDate(end: false),
          ),
          const Divider(height: 1, indent: 62, color: AppColors.line),
          _SelectionRow(
            title: _period == 'custom'
                ? 'Ends on · Required'
                : 'Ends on · Auto-filled',
            value: _endDate == null
                ? 'Choose an end date'
                : DateFormat('EEE, d MMM yyyy').format(_endDate!),
            icon: Icons.event_available_outlined,
            selected: _endDate != null,
            onTap: () => _pickDate(end: true),
          ),
        ],
      ),
    );
  }

  Widget _detailsCard() => _whiteCard(
    Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          TextFormField(
            controller: _name,
            maxLength: 100,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.next,
            style: ink(AppTextSizes.body),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Give this budget a memorable name.'
                : null,
            decoration: _decoration(
              'Budget name',
              _type == 'income' ? 'e.g. Monthly salary' : 'e.g. Dining out',
            ).copyWith(counterText: ''),
          ),
          const SizedBox(height: 18),
          TextFormField(
            controller: _notes,
            maxLength: 2000,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            style: ink(AppTextSizes.body),
            decoration: _decoration(
              'Notes (optional)',
              'What is this budget helping you achieve?',
            ).copyWith(counterText: ''),
          ),
        ],
      ),
    ),
  );

  Widget _alertsCard() => _whiteCard(
    Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Alert me when I reach',
            style: ink(AppTextSizes.body, weight: FontWeight.w600),
          ),
          const SizedBox(height: 5),
          Text(
            'Pick the milestones where you want a gentle heads-up.',
            style: ink(AppTextSizes.small, color: AppColors.bodyText),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final threshold in _thresholdOptions)
                FilterChip(
                  label: Text('$threshold%'),
                  selected: _thresholds.contains(threshold),
                  selectedColor: AppColors.primarySoft,
                  checkmarkColor: AppColors.primary,
                  labelStyle: textStyle(
                    AppTextSizes.small,
                    weight: FontWeight.w600,
                    color: _thresholds.contains(threshold)
                        ? AppColors.primaryStrong
                        : AppColors.ink,
                  ),
                  side: BorderSide(
                    color: _thresholds.contains(threshold)
                        ? AppColors.primary.withValues(alpha: .25)
                        : AppColors.line,
                  ),
                  onSelected: (selected) => setState(() {
                    final next = {..._thresholds};
                    selected ? next.add(threshold) : next.remove(threshold);
                    _thresholds = next;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(color: AppColors.line),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: _active,
            activeTrackColor: AppColors.primary,
            title: Text(
              'Start tracking now',
              style: ink(AppTextSizes.body, weight: FontWeight.w600),
            ),
            subtitle: Text(
              _active
                  ? 'This budget will be active as soon as it is created.'
                  : 'Save it as inactive and turn it on later.',
              style: ink(AppTextSizes.small, color: AppColors.bodyText),
            ),
            onChanged: (value) => setState(() => _active = value),
          ),
        ],
      ),
    ),
  );

  Widget _saveBar() => Material(
    color: AppColors.card,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _editorWidth),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_saveError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      _saveError!,
                      style: ink(
                        AppTextSizes.small,
                        color: AppColors.dangerInk,
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                FilledButton.icon(
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    disabledBackgroundColor: AppColors.primary.withValues(
                      alpha: .6,
                    ),
                    disabledForegroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(54),
                    shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
                  ),
                  icon: _saving
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          _editing ? Icons.check_rounded : Icons.add_rounded,
                          size: 22,
                        ),
                  label: Text(
                    _saving
                        ? 'Saving…'
                        : _editing
                        ? 'Save changes'
                        : 'Create budget',
                    style: textStyle(
                      AppTextSizes.bodyLarge,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _loadFailure() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            size: 40,
            color: AppColors.primary,
          ),
          const SizedBox(height: 16),
          Text(
            _editing
                ? 'Couldn’t load this budget'
                : 'Couldn’t load budget details',
            textAlign: TextAlign.center,
            style: ink(AppTextSizes.title, weight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(
            _loadError!,
            textAlign: TextAlign.center,
            style: ink(AppTextSizes.label, color: AppColors.bodyText),
          ),
          const SizedBox(height: 18),
          FilledButton.tonalIcon(
            onPressed: _loadCategories,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Try again'),
          ),
        ],
      ),
    ),
  );
}

class _Choice<T> {
  final T value;
  final String label;
  final IconData icon;
  final String? group;

  const _Choice({
    required this.value,
    required this.label,
    required this.icon,
    this.group,
  });
}

class _ChoiceSheet<T> extends StatelessWidget {
  final String title;
  final List<_Choice<T>> choices;
  final T? selected;
  final String emptyMessage;

  const _ChoiceSheet({
    required this.title,
    required this.choices,
    required this.selected,
    required this.emptyMessage,
  });

  @override
  Widget build(BuildContext context) {
    final rows = <Object>[];
    String? previousGroup;
    for (final choice in choices) {
      if (choice.group != null && choice.group != previousGroup) {
        rows.add(_ChoiceGroup(choice.group!));
      }
      rows.add(choice);
      previousGroup = choice.group;
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: ink(AppTextSizes.title, weight: FontWeight.w600)),
          const SizedBox(height: 14),
          if (choices.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Text(
                emptyMessage,
                textAlign: TextAlign.center,
                style: ink(AppTextSizes.label, color: AppColors.bodyText),
              ),
            )
          else
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  if (row is _ChoiceGroup) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(4, 14, 4, 7),
                      child: Text(
                        row.name.toUpperCase(),
                        style: ink(
                          AppTextSizes.caption,
                          weight: FontWeight.w700,
                          color: AppColors.muted,
                        ).copyWith(letterSpacing: 1.1),
                      ),
                    );
                  }
                  final choice = row as _Choice<T>;
                  final isSelected = choice.value == selected;
                  return AppSelectionOptionTile(
                    title: choice.label,
                    fallbackIcon: choice.icon,
                    selected: isSelected,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    onTap: () => Navigator.pop(context, choice.value),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _ChoiceGroup {
  final String name;

  const _ChoiceGroup(this.name);
}

class _SelectionRow extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _SelectionRow({
    required this.title,
    required this.value,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
      child: Row(
        children: [
          AppOptionIcon(
            fallbackIcon: icon,
            size: 36,
            backgroundColor: AppColors.primarySoft.withValues(alpha: .6),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: ink(AppTextSizes.small, color: AppColors.bodyText),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: ink(
                    AppTextSizes.body,
                    weight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? AppColors.ink : AppColors.bodyText,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
        ],
      ),
    ),
  );
}

Widget _whiteCard(Widget child) => Material(
  color: AppColors.card,
  borderRadius: AppRadii.card,
  clipBehavior: Clip.antiAlias,
  child: child,
);

Widget _sectionLabel(String label) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 4),
  child: Text(
    label,
    style: ink(
      AppTextSizes.caption,
      weight: FontWeight.w600,
      color: AppColors.bodyText,
    ).copyWith(letterSpacing: 1.2),
  ),
);

InputDecoration _decoration(String label, String hint) => InputDecoration(
  labelText: label,
  hintText: hint,
  floatingLabelBehavior: FloatingLabelBehavior.always,
  labelStyle: ink(
    AppTextSizes.body,
    weight: FontWeight.w600,
    color: AppColors.bodyText,
  ),
  hintStyle: ink(AppTextSizes.label, color: AppColors.muted),
  fillColor: AppColors.fieldBackground,
  contentPadding: const EdgeInsets.all(16),
  errorMaxLines: 2,
);

String _periodLabel(String period) => switch (period) {
  'weekly' => 'Weekly',
  'yearly' => 'Yearly',
  'custom' => 'Custom range',
  _ => 'Monthly',
};

DateTime? _parseDate(String? value) {
  if (value == null || value.trim().isEmpty) return null;
  return DateTime.tryParse(value)?.toLocal();
}

DateTime _automaticEndDate(DateTime start, String period) => switch (period) {
  'weekly' => start.add(const Duration(days: 7)),
  'yearly' => _dateInMonth(start.year + 1, start.month, start.day),
  _ => _dateInMonth(start.year, start.month + 1, start.day),
};

DateTime _dateInMonth(int year, int month, int day) {
  final normalizedMonth = DateTime(year, month);
  final lastDay = DateTime(
    normalizedMonth.year,
    normalizedMonth.month + 1,
    0,
  ).day;
  return DateTime(
    normalizedMonth.year,
    normalizedMonth.month,
    day.clamp(1, lastDay),
  );
}

String _dateToken(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

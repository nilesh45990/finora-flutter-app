import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../services/dashboard_api.dart';
import '../theme/app_colors.dart';
import '../utils/navigation.dart';

const _expense = 'expense';
const _income = 'income';
const _transfer = 'transfer';
const _accountDestination = 'ACCOUNT';
const _goalDestination = 'GOAL';
const _editorWidth = 560.0;
const _firstTransactionYear = 2020;
const _types = [
  (value: _expense, label: 'Expense', icon: Icons.north_east_rounded),
  (value: _income, label: 'Income', icon: Icons.south_west_rounded),
  (value: _transfer, label: 'Transfer', icon: Icons.swap_horiz_rounded),
];

/// Shared add/edit experience; routes retain their existing names and return
/// true after a successful save so their callers can refresh activity.
class TransactionEditor extends StatefulWidget {
  final TransactionDetail? transaction;
  final String initialType;

  const TransactionEditor({
    super.key,
    this.transaction,
    this.initialType = _expense,
  });

  @override
  State<TransactionEditor> createState() => _TransactionEditorState();
}

class _TransactionEditorState extends State<TransactionEditor> {
  final _formKey = GlobalKey<FormState>();
  final _scrollController = ScrollController();
  late final TextEditingController _amount;
  late final TextEditingController _note;
  late final TextEditingController _description;
  late String _type;
  late DateTime _date;
  int? _categoryId;
  int? _accountId;
  int? _destinationId;
  String _destinationType = _accountDestination;
  List<CategoryOption> _categories = [];
  List<AccountOption> _accounts = [];
  List<GoalOption> _goals = [];
  List<LiabilityOption> _liabilities = [];
  int? _liabilityId;
  bool _loading = true;
  bool _saving = false;
  bool _submitted = false;
  String? _loadError;
  String? _saveError;

  bool get _editing => widget.transaction != null;
  bool get _isTransfer => _type == _transfer;
  Color get _accent =>
      _type == _income ? AppColors.successInk : AppColors.primary;
  List<CategoryOption> get _typeCategories =>
      _categories.where((c) => c.type == _type).toList();

  @override
  void initState() {
    super.initState();
    final transaction = widget.transaction;
    final initialType = transaction?.type ?? widget.initialType;
    _type = _types.any((t) => t.value == initialType) ? initialType : _expense;
    _amount = TextEditingController(
      text: transaction?.amount.toStringAsFixed(2) ?? '',
    );
    _note = TextEditingController(text: transaction?.note ?? '');
    _description = TextEditingController(text: transaction?.description ?? '');
    _date = transaction != null && transaction.date > 0
        ? DateTime.fromMillisecondsSinceEpoch(transaction.date)
        : DateTime.now();
    _destinationType = transaction?.destinationType == _goalDestination
        ? _goalDestination
        : _accountDestination;
    _loadOptions();
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    _description.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final results = await Future.wait([
        fetchCategories(),
        fetchAccounts(),
        fetchGoalOptions(),
        fetchLiabilities(),
      ]);
      if (!mounted) return;
      setState(() {
        _categories = results[0] as List<CategoryOption>;
        _accounts = results[1] as List<AccountOption>;
        _goals = results[2] as List<GoalOption>;
        _liabilities = results[3] as List<LiabilityOption>;
        final transaction = widget.transaction;
        _categoryId = _knownId(
          _typeCategories.map((c) => c.id),
          transaction?.categoryId,
        );
        _accountId = transaction == null
            ? _accounts.where((a) => a.isDefault).firstOrNull?.id
            : _knownId(_accounts.map((a) => a.id), transaction.sourceAccountId);
        _destinationId = _knownId(
          _destinationType == _goalDestination
              ? _goals.map((g) => g.id)
              : _accounts.map((a) => a.id),
          transaction?.destinationId,
        );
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

  int? _knownId(Iterable<int> available, String? raw) {
    final id = int.tryParse(raw ?? '');
    return available.contains(id) ? id : null;
  }

  void _changeType(String type) {
    if (_type == type) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _type = type;
      _categoryId = null;
      _destinationId = null;
      _liabilityId = null;
      _submitted = false;
      _saveError = null;
    });
  }

  Future<void> _pickDate() async {
    FocusScope.of(context).unfocus();
    final earliest = DateTime(_firstTransactionYear);
    final latest = DateTime.now().add(const Duration(days: 1));
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: _date.isBefore(earliest) ? _date : earliest,
      lastDate: _date.isAfter(latest) ? _date : latest,
    );
    if (picked == null || !mounted) return;
    setState(
      () => _date = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _date.hour,
        _date.minute,
      ),
    );
  }

  Future<void> _pickTime() async {
    FocusScope.of(context).unfocus();
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_date),
    );
    if (picked == null || !mounted) return;
    setState(
      () => _date = DateTime(
        _date.year,
        _date.month,
        _date.day,
        picked.hour,
        picked.minute,
      ),
    );
  }

  Future<void> _pick({
    required String title,
    required List<_Option> options,
    required int? selected,
    required String emptyMessage,
    required ValueChanged<int> onSelected,
  }) async {
    FocusScope.of(context).unfocus();
    final value = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.card,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _SelectionSheet(
        title: title,
        options: options,
        selected: selected,
        emptyMessage: emptyMessage,
      ),
    );
    if (value != null && mounted) setState(() => onSelected(value));
  }

  List<_Option> _accountOptions({bool destination = false}) => [
    for (final account in _accounts)
      if (!destination || account.id != _accountId)
        _Option(
          account.id,
          account.name,
          subtitle:
              '${formatCurrency(account.balance)} available${account.isDefault ? ' · Default' : ''}',
          icon: Icons.account_balance_wallet_outlined,
        ),
  ];

  Future<void> _save() async {
    if (_saving || _loading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _submitted = true;
      _saveError = null;
    });
    if (!_formKey.currentState!.validate()) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
      return;
    }
    final amount = double.parse(_amount.text.trim());
    setState(() => _saving = true);
    try {
      final hasLiability = _liabilityId != null && _categoryId == 10;
      if (_editing) {
        await updateTransaction(
          widget.transaction!.id,
          amount: amount,
          type: _type,
          note: _note.text.trim(),
          description: _description.text.trim(),
          date: _date.millisecondsSinceEpoch,
          categoryId: _isTransfer ? null : _categoryId,
          sourceAccountId: _accountId,
          destinationId: hasLiability
              ? _liabilityId
              : (_isTransfer ? _destinationId : null),
          destinationType: hasLiability
              ? 'LIABILITY'
              : (_isTransfer ? _destinationType : null),
        );
      } else {
        await createTransactionApi(
          amount: amount,
          type: _type,
          note: _note.text.trim(),
          description: _description.text.trim().isEmpty
              ? null
              : _description.text.trim(),
          date: _date.millisecondsSinceEpoch,
          categoryId: _isTransfer ? null : _categoryId,
          sourceAccountId: _accountId,
          destinationId: hasLiability
              ? _liabilityId
              : (_isTransfer ? _destinationId : null),
          destinationType: hasLiability
              ? 'LIABILITY'
              : (_isTransfer ? _destinationType : null),
        );
      }
      if (!mounted) return;
      setState(() => _saving = false);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_editing ? 'Transaction updated' : 'Transaction added'),
        ),
      );
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = error.toString();
      });
    }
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
            onPressed: _saving
                ? null
                : () => goBackOrTo(context, '/transactions'),
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(
            _editing ? 'Edit transaction' : 'New transaction',
            style: _style(18, weight: FontWeight.w700),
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
        // A footer inside the resized body stays above the keyboard; unlike a
        // floating button it never covers the last field.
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
                        _dateTimeCard(),
                        const SizedBox(height: 20),
                        _sectionLabel(
                          _isTransfer
                              ? 'TRANSFER DETAILS'
                              : 'TRANSACTION DETAILS',
                        ),
                        const SizedBox(height: 10),
                        _whiteCard(
                          Column(
                            children: [
                              _accountField(),
                              const Divider(
                                height: 1,
                                indent: 62,
                                color: AppColors.line,
                              ),
                              if (_isTransfer)
                                _destinationFields()
                              else
                                _categoryField(),
                              if (!_isTransfer && _categoryId == 10)
                                _buildLiabilityField(),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        _amountCard(),
                        const SizedBox(height: 24),
                        _sectionLabel('A LITTLE CONTEXT'),
                        const SizedBox(height: 10),
                        _whiteCard(
                          Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextFormField(
                                  controller: _note,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  textInputAction: TextInputAction.next,
                                  style: _style(14),
                                  validator: (value) =>
                                      value == null || value.trim().isEmpty
                                      ? 'Add a short note for this transaction.'
                                      : null,
                                  decoration: _decoration(
                                    'Note',
                                    _isTransfer
                                        ? 'e.g. Monthly savings'
                                        : _type == _income
                                        ? 'e.g. September salary'
                                        : 'e.g. Lunch with the team',
                                  ),
                                ),
                                const SizedBox(height: 18),
                                TextFormField(
                                  controller: _description,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  minLines: 2,
                                  maxLines: 4,
                                  style: _style(14),
                                  decoration: _decoration(
                                    'Description (optional)',
                                    'Anything else you’d like to remember',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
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
          for (final type in _types)
            Expanded(
              child: Semantics(
                selected: _type == type.value,
                child: Material(
                  color: _type == type.value ? _accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    onTap: () => _changeType(type.value),
                    borderRadius: BorderRadius.circular(16),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 14,
                        horizontal: 4,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            type.icon,
                            size: 20,
                            color: _type == type.value
                                ? Colors.white
                                : AppColors.bodyText,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            type.label,
                            textAlign: TextAlign.center,
                            style: _style(
                              12,
                              weight: FontWeight.w600,
                              color: _type == type.value
                                  ? Colors.white
                                  : AppColors.bodyText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _amountCard() => Container(
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
    decoration: BoxDecoration(
      color: _type == _income
          ? AppColors.successSoft
          : AppColors.primarySoft.withValues(alpha: .6),
      borderRadius: BorderRadius.circular(28),
    ),
    child: Column(
      children: [
        Text(
          _isTransfer
              ? 'Amount to transfer'
              : _type == _income
              ? 'Amount received'
              : 'How much did you spend?',
          style: _style(13, weight: FontWeight.w500, color: AppColors.bodyText),
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.done,
          textAlign: TextAlign.center,
          style: _style(
            40,
            weight: FontWeight.w700,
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
                style: _style(32, weight: FontWeight.w500, color: _accent),
              ),
            ),
            prefixIconConstraints: const BoxConstraints(minWidth: 32),
            hintText: '0.00',
            hintStyle: _style(
              40,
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
          style: _style(11, color: AppColors.bodyText),
        ),
      ],
    ),
  );

  Widget _accountField() {
    final account = _accounts.where((a) => a.id == _accountId).firstOrNull;
    final title = _type == _income ? 'To account' : 'From account';
    return _selectionField(
      fieldKey: '$_type-source-$_accountId',
      title: title,
      value: account?.name,
      subtitle: account == null
          ? 'Choose an account'
          : '${formatCurrency(account.balance)} available',
      icon: Icons.account_balance_wallet_outlined,
      id: _accountId,
      missingMessage: 'Choose an account to continue.',
      onTap: () => _pick(
        title: title,
        options: _accountOptions(),
        selected: _accountId,
        emptyMessage: 'No accounts available. Add an account before recording a transaction.',
        onSelected: (id) {
          _accountId = id;
          if (_destinationType == _accountDestination && _destinationId == id) {
            _destinationId = null;
          }
        },
      ),
    );
  }

  Widget _categoryField() {
    final category = _typeCategories
        .where((c) => c.id == _categoryId)
        .firstOrNull;
    return _selectionField(
      fieldKey: '$_type-category-$_categoryId',
      title: 'Category',
      value: category?.name,
      subtitle: _type == _income
          ? 'Choose an income category'
          : 'Choose a spending category',
      icon: Icons.category_outlined,
      id: _categoryId,
      missingMessage: 'Choose a category to continue.',
      onTap: () => _pick(
        title: 'Choose category',
        options: [
          for (final c in _typeCategories)
            _Option(c.id, c.name, icon: Icons.category_outlined),
        ],
        selected: _categoryId,
        emptyMessage: 'No categories available for this transaction type.',
        onSelected: (id) => _categoryId = id,
      ),
    );
  }

  Widget _buildLiabilityField() {
    final liability = _liabilities.where((l) => l.id == _liabilityId).firstOrNull;
    return FormField<int>(
      key: const ValueKey('_liability'),
      initialValue: _liabilityId,
      autovalidateMode: _submitted
          ? AutovalidateMode.always
          : AutovalidateMode.disabled,
      validator: (value) =>
          _categoryId == 10 && value == null
              ? 'Select a liability to continue.'
              : null,
      builder: (field) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel('LIABILITY'),
          const SizedBox(height: 10),
          _SelectionRow(
            title: 'Liability',
            value: liability?.name ?? 'Select a liability',
            subtitle: liability != null
                ? '${formatCurrency(liability.currentBalance)} outstanding · ${liability.liabilityType}'
                : null,
            icon: Icons.credit_card_rounded,
            selected: _liabilityId != null,
            onTap: () => _pick(
              title: 'Choose liability',
              options: [
                for (final l in _liabilities)
                  _Option(
                    l.id,
                    l.name,
                    subtitle:
                        '${formatCurrency(l.currentBalance)} outstanding · ${l.liabilityType}',
                    icon: Icons.credit_card_rounded,
                  ),
              ],
              selected: _liabilityId,
              emptyMessage:
                  'No liabilities found. Add a liability first.',
              onSelected: (id) => setState(() => _liabilityId = id),
            ),
          ),
          if (field.hasError)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              child: Text(
                field.errorText!,
                style: _style(12, color: AppColors.dangerInk),
              ),
            ),
        ],
      ),
    );
  }

  Widget _destinationFields() {
    final goal = _destinationType == _goalDestination;
    final name = goal
        ? _goals.where((g) => g.id == _destinationId).firstOrNull?.name
        : _accounts.where((a) => a.id == _destinationId).firstOrNull?.name;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 4),
          child: Wrap(
            spacing: 8,
            children: [
              for (final type in [_accountDestination, _goalDestination])
                ChoiceChip(
                  label: Text(
                    type == _accountDestination ? 'To an account' : 'To a goal',
                  ),
                  selected: _destinationType == type,
                  selectedColor: AppColors.primarySoft,
                  backgroundColor: AppColors.card,
                  labelStyle: _style(
                    12,
                    weight: FontWeight.w600,
                    color: _destinationType == type
                        ? AppColors.primaryStrong
                        : AppColors.bodyText,
                  ),
                  side: BorderSide(
                    color: _destinationType == type
                        ? AppColors.primarySoft
                        : AppColors.line,
                  ),
                  onSelected: (_) {
                    if (_destinationType == type) return;
                    setState(() {
                      _destinationType = type;
                      _destinationId = null;
                    });
                  },
                ),
            ],
          ),
        ),
        _selectionField(
          fieldKey: '$_destinationType-destination-$_destinationId',
          title: goal ? 'Destination goal' : 'To account',
          value: name,
          subtitle: goal
              ? 'Choose a savings goal'
              : 'Choose the receiving account',
          icon: goal ? Icons.flag_outlined : Icons.account_balance_outlined,
          id: _destinationId,
          missingMessage: 'Choose a destination to continue.',
          onTap: () => _pick(
            title: goal ? 'Choose goal' : 'To account',
            selected: _destinationId,
            options: goal
                ? [
                    for (final g in _goals)
                      _Option(
                        g.id,
                        g.name,
                        subtitle:
                            '${formatCurrency(g.contributedAmount)} of ${formatCurrency(g.targetAmount)}',
                        icon: Icons.flag_outlined,
                      ),
                  ]
                : _accountOptions(destination: true),
            emptyMessage: goal
                ? 'No active goals available.'
                : 'Choose a different account to receive the transfer.',
            onSelected: (id) => _destinationId = id,
          ),
        ),
      ],
    );
  }

  Widget _selectionField({
    required String fieldKey,
    required String title,
    required String? value,
    required String subtitle,
    required IconData icon,
    required int? id,
    required String missingMessage,
    required VoidCallback onTap,
  }) => FormField<int>(
    key: ValueKey(fieldKey),
    initialValue: id,
    autovalidateMode: _submitted
        ? AutovalidateMode.always
        : AutovalidateMode.disabled,
    validator: (value) => value == null ? missingMessage : null,
    builder: (field) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SelectionRow(
          title: title,
          value: value ?? subtitle,
          subtitle: value != null && title.contains('account')
              ? subtitle
              : null,
          icon: icon,
          selected: value != null,
          onTap: onTap,
        ),
        if (field.hasError)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
            child: Text(
              field.errorText!,
              style: _style(12, color: AppColors.dangerInk),
            ),
          ),
      ],
    ),
  );

  Widget _dateTimeCard() => _whiteCard(
    Column(
      children: [
        _SelectionRow(
          title: 'Date',
          value: DateFormat('EEE, d MMM yyyy').format(_date),
          icon: Icons.calendar_today_outlined,
          selected: true,
          onTap: _pickDate,
        ),
        const Divider(height: 1, indent: 62, color: AppColors.line),
        _SelectionRow(
          title: 'Time',
          value: TimeOfDay.fromDateTime(_date).format(context),
          icon: Icons.schedule_rounded,
          selected: true,
          onTap: _pickTime,
        ),
      ],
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
                      style: _style(12, color: AppColors.dangerInk),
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
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 16,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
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
                        : _isTransfer
                        ? 'Save transfer'
                        : 'Add ${_type == _income ? 'income' : 'expense'}',
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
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
            'Couldn’t load transaction details',
            textAlign: TextAlign.center,
            style: _style(18, weight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            _loadError!,
            textAlign: TextAlign.center,
            style: _style(13, color: AppColors.bodyText),
          ),
          const SizedBox(height: 18),
          FilledButton.tonalIcon(
            onPressed: _loadOptions,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Try again'),
          ),
        ],
      ),
    ),
  );
}

TextStyle _style(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = AppColors.ink,
}) => GoogleFonts.inter(fontSize: size, fontWeight: weight, color: color);

Widget _whiteCard(Widget child) => Material(
  color: AppColors.card,
  borderRadius: BorderRadius.circular(24),
  clipBehavior: Clip.antiAlias,
  child: child,
);

Widget _sectionLabel(String label) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 4),
  child: Text(
    label,
    style: _style(
      10,
      weight: FontWeight.w700,
      color: AppColors.bodyText,
    ).copyWith(letterSpacing: 1.2),
  ),
);

InputDecoration _decoration(String label, String hint) => InputDecoration(
  labelText: label,
  hintText: hint,
  floatingLabelBehavior: FloatingLabelBehavior.always,
  labelStyle: _style(14, weight: FontWeight.w600, color: AppColors.bodyText),
  hintStyle: _style(13, color: AppColors.muted),
  fillColor: AppColors.fieldBackground,
  contentPadding: const EdgeInsets.all(16),
  errorMaxLines: 2,
);

class _SelectionRow extends StatelessWidget {
  final String title;
  final String value;
  final String? subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  const _SelectionRow({
    required this.title,
    required this.value,
    this.subtitle,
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
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.primarySoft.withValues(alpha: .6),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: AppColors.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: _style(11, color: AppColors.bodyText)),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: _style(
                    14,
                    weight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected ? AppColors.ink : AppColors.bodyText,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(subtitle!, style: _style(11, color: AppColors.bodyText)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: AppColors.muted,
          ),
        ],
      ),
    ),
  );
}

class _Option {
  final int id;
  final String name;
  final String? subtitle;
  final IconData icon;
  const _Option(this.id, this.name, {this.subtitle, required this.icon});
}

class _SelectionSheet extends StatefulWidget {
  final String title;
  final List<_Option> options;
  final int? selected;
  final String emptyMessage;
  const _SelectionSheet({
    required this.title,
    required this.options,
    required this.selected,
    required this.emptyMessage,
  });

  @override
  State<_SelectionSheet> createState() => _SelectionSheetState();
}

class _SelectionSheetState extends State<_SelectionSheet> {
  final _search = TextEditingController();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final options = widget.options
        .where((o) => o.name.toLowerCase().contains(query))
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .65,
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
                      style: _style(20, weight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                style: _style(14),
                decoration: InputDecoration(
                  hintText: 'Search',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: query.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () => setState(_search.clear),
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: options.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          widget.options.isEmpty
                              ? widget.emptyMessage
                              : 'No matches. Try another search.',
                          textAlign: TextAlign.center,
                          style: _style(14, color: AppColors.bodyText),
                        ),
                      ),
                    )
                  : ListView.separated(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(
                        12,
                        0,
                        12,
                        MediaQuery.paddingOf(context).bottom + 20,
                      ),
                      itemCount: options.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 4),
                      itemBuilder: (context, index) {
                        final option = options[index];
                        final selected = option.id == widget.selected;
                        return ListTile(
                          selected: selected,
                          selectedTileColor: AppColors.primarySoft.withValues(
                            alpha: .5,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          minVerticalPadding: 14,
                          leading: CircleAvatar(
                            backgroundColor: AppColors.primarySoft,
                            child: Icon(
                              option.icon,
                              size: 20,
                              color: AppColors.primary,
                            ),
                          ),
                          title: Text(
                            option.name,
                            style: _style(14, weight: FontWeight.w600),
                          ),
                          subtitle: option.subtitle == null
                              ? null
                              : Text(
                                  option.subtitle!,
                                  style: _style(12, color: AppColors.bodyText),
                                ),
                          trailing: selected
                              ? const Icon(
                                  Icons.check_circle_rounded,
                                  color: AppColors.primary,
                                )
                              : null,
                          onTap: () => Navigator.of(context).pop(option.id),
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

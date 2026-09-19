import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../constants/liabilities.dart';
import '../services/dashboard_api.dart' show AccountOption, fetchAccounts;
import '../services/liabilities_api.dart';
import '../theme/app_colors.dart';
import '../utils/navigation.dart';
import 'filter_controls.dart';
import 'selection_controls.dart';

const double _editorWidth = 640;

class LiabilityEditor extends StatefulWidget {
  final Liability? liability;

  const LiabilityEditor({super.key, this.liability});

  @override
  State<LiabilityEditor> createState() => _LiabilityEditorState();
}

class _LiabilityEditorState extends State<LiabilityEditor> {
  final _formKey = GlobalKey<FormState>();
  final _scrollController = ScrollController();
  late final TextEditingController _name;
  late final TextEditingController _balance;
  late final TextEditingController _originalAmount;
  late final TextEditingController _lender;
  late final TextEditingController _interestRate;
  late final TextEditingController _paymentAmount;
  late final TextEditingController _minimumPayment;
  late final TextEditingController _creditLimit;
  late final TextEditingController _dueDay;
  late final TextEditingController _notes;
  late String _type;
  late String _model;
  late String _linkedAccountId;
  String _schedule = 'NONE';
  String _sourceAccountId = '';
  DateTime? _nextDueDate;
  List<AccountOption> _accounts = const [];
  bool _loading = true;
  bool _saving = false;
  bool _submitted = false;
  String? _loadError;
  String? _saveError;

  bool get _editing => widget.liability != null;
  LiabilityTypeOption get _selectedType => liabilityTypeFor(_type);

  @override
  void initState() {
    super.initState();
    final item = widget.liability;
    _type = item?.liabilityType ?? 'HOME_LOAN';
    _model = item?.repaymentModel ?? 'AMORTIZED';
    _name = TextEditingController(text: item?.name ?? '');
    _balance = TextEditingController(
      text: item == null ? '' : item.currentBalance.toStringAsFixed(2),
    );
    _originalAmount = TextEditingController(
      text: item?.originalAmount?.toString() ?? '',
    );
    _lender = TextEditingController(text: item?.lenderName ?? '');
    _interestRate = TextEditingController(
      text: item?.interestRate?.toString() ?? '',
    );
    _paymentAmount = TextEditingController(
      text: item?.regularPaymentAmount?.toString() ?? '',
    );
    _minimumPayment = TextEditingController(
      text: item?.minimumPayment?.toString() ?? '',
    );
    _creditLimit = TextEditingController(
      text: item?.creditLimit?.toString() ?? '',
    );
    _dueDay = TextEditingController(text: item?.dueDay?.toString() ?? '');
    _notes = TextEditingController(text: item?.notes ?? '');
    _linkedAccountId = item?.linkedAccountId?.toString() ?? '';
    _nextDueDate = _parseDate(item?.nextDueDate);
    _loadAccounts();
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _balance,
      _originalAmount,
      _lender,
      _interestRate,
      _paymentAmount,
      _minimumPayment,
      _creditLimit,
      _dueDay,
      _notes,
    ]) {
      controller.dispose();
    }
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadAccounts() async {
    if (!_loading || _loadError != null) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final accounts = await fetchAccounts();
      if (!mounted) return;
      setState(() {
        _accounts = accounts;
        _loadError = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = '$error';
        _loading = false;
      });
    }
  }

  DateTime? _parseDate(String? value) {
    if (value == null || value.isEmpty) return null;
    final iso = DateTime.tryParse(value);
    if (iso != null) return iso;
    final pieces = value.split('-');
    if (pieces.length != 3) return null;
    return DateTime.tryParse('${pieces[2]}-${pieces[1]}-${pieces[0]}');
  }

  TextStyle _style(
    double size, {
    FontWeight weight = FontWeight.w500,
    Color color = AppColors.ink,
  }) => GoogleFonts.inter(fontSize: size, fontWeight: weight, color: color);

  double? _optionalValue(TextEditingController controller) =>
      controller.text.trim().isEmpty
      ? null
      : double.tryParse(controller.text.trim());

  void _changeType(String value) {
    final option = liabilityTypeFor(value);
    setState(() {
      _type = value;
      _model = option.model;
      if (_type != 'CREDIT_CARD') _linkedAccountId = '';
      if (!const ['AMORTIZED', 'INSTALLMENT'].contains(_model)) {
        _originalAmount.clear();
      }
      if (_model != 'REVOLVING') {
        _creditLimit.clear();
        _minimumPayment.clear();
      }
      if (_model == 'REVOLVING' && _schedule == 'AUTO_CREATE') {
        _schedule = 'REMINDER';
      }
    });
  }

  Future<void> _pickType() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .82,
        maxChildSize: .94,
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
          children: [
            Text(
              'Choose liability type',
              style: _style(19, weight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            for (final group
                in liabilityTypeOptions.map((e) => e.group).toSet()) ...[
              _sectionLabel(group.toUpperCase()),
              const SizedBox(height: 8),
              ...liabilityTypeOptions
                  .where((option) => option.group == group)
                  .map(
                    (option) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AppSelectionOptionTile(
                        title: option.label,
                        glyph: option.icon,
                        fallbackIcon: Icons.credit_card_outlined,
                        selected: option.value == _type,
                        onTap: () => Navigator.pop(context, option.value),
                      ),
                    ),
                  ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
    if (selected != null && mounted) _changeType(selected);
  }

  Future<void> _pickDueDate() async {
    FocusScope.of(context).unfocus();
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _nextDueDate ?? now,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 50),
    );
    if (picked != null && mounted) setState(() => _nextDueDate = picked);
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _submitted = true;
      _saveError = null;
    });
    if (!_formKey.currentState!.validate()) return;
    final values = <String, dynamic>{
      'name': _name.text.trim(),
      'liability_type': _type,
      'repayment_model': _model,
      'original_amount': _optionalValue(_originalAmount),
      if (!_editing) 'current_balance': double.parse(_balance.text.trim()),
      'currency_code': widget.liability?.currencyCode ?? 'INR',
      'interest_rate': _optionalValue(_interestRate),
      'minimum_payment': _optionalValue(_minimumPayment),
      'regular_payment_amount': _optionalValue(_paymentAmount),
      'due_day': int.tryParse(_dueDay.text.trim()),
      'next_due_date': _nextDueDate == null
          ? null
          : DateFormat('yyyy-MM-dd').format(_nextDueDate!),
      'lender_name': _lender.text.trim().isEmpty ? null : _lender.text.trim(),
      'credit_limit': _model == 'REVOLVING'
          ? _optionalValue(_creditLimit)
          : null,
      'linked_account_id': _type == 'CREDIT_CARD'
          ? int.tryParse(_linkedAccountId)
          : null,
      'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      if (!_editing) 'schedule_recurring': _schedule != 'NONE',
      if (!_editing && _sourceAccountId.isNotEmpty)
        'source_account_id': int.parse(_sourceAccountId),
      if (!_editing && _schedule != 'NONE') 'recurring_create_mode': _schedule,
    };
    setState(() => _saving = true);
    try {
      if (_editing) {
        await updateLiability(widget.liability!.id, values);
      } else {
        await createLiability(values);
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = '$error';
        });
      }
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
                : () => goBackOrTo(context, '/liabilities'),
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(
            _editing ? 'Edit liability' : 'New liability',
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
        bottomNavigationBar:
            ready && MediaQuery.viewInsetsOf(context).bottom == 0
            ? _saveBar()
            : null,
      ),
    );
  }

  Widget _loadFailure() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_rounded, size: 40, color: AppColors.muted),
          const SizedBox(height: 12),
          Text(
            'Could not prepare this form',
            style: _style(17, weight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            _loadError!,
            textAlign: TextAlign.center,
            style: _style(13, color: AppColors.muted),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _loadAccounts,
            child: const Text('Try again'),
          ),
        ],
      ),
    ),
  );

  Widget _form() {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            controller: _scrollController,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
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
                        _amountCard(),
                        const SizedBox(height: 24),
                        _sectionLabel('LIABILITY DETAILS'),
                        const SizedBox(height: 10),
                        _whiteCard(_identityFields()),
                        const SizedBox(height: 24),
                        _sectionLabel('PAYMENT DETAILS'),
                        const SizedBox(height: 10),
                        _whiteCard(_paymentFields()),
                        if (!_editing) ...[
                          const SizedBox(height: 24),
                          _sectionLabel('MONTHLY PAYMENT SETUP'),
                          const SizedBox(height: 10),
                          _scheduleCard(),
                        ],
                        const SizedBox(height: 24),
                        _sectionLabel('A LITTLE CONTEXT'),
                        const SizedBox(height: 10),
                        _whiteCard(
                          Padding(
                            padding: const EdgeInsets.all(18),
                            child: TextFormField(
                              controller: _notes,
                              minLines: 3,
                              maxLines: 5,
                              textCapitalization: TextCapitalization.sentences,
                              decoration: const InputDecoration(
                                labelText: 'Notes (optional)',
                                hintText: 'Anything useful to remember',
                              ),
                            ),
                          ),
                        ),
                        if (_saveError != null) ...[
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: AppColors.dangerSoft,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.error_outline,
                                  color: AppColors.dangerInk,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _saveError!,
                                    style: _style(
                                      12,
                                      color: AppColors.dangerInk,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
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

  Widget _amountCard() => Container(
    padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
    decoration: BoxDecoration(
      color: AppColors.primarySoft.withValues(alpha: .68),
      borderRadius: BorderRadius.circular(28),
    ),
    child: Column(
      children: [
        Text(
          _editing ? 'Current outstanding balance' : 'How much do you owe?',
          style: _style(13, color: AppColors.bodyText),
        ),
        const SizedBox(height: 7),
        TextFormField(
          controller: _balance,
          enabled: !_editing,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textAlign: TextAlign.center,
          style: _style(
            38,
            weight: FontWeight.w700,
            color: AppColors.primaryStrong,
          ).copyWith(letterSpacing: -1),
          validator: (value) {
            final amount = double.tryParse(value?.trim() ?? '');
            return amount == null || !amount.isFinite || amount < 0
                ? 'Enter a valid amount.'
                : null;
          },
          decoration: InputDecoration(
            prefixIcon: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                '₹',
                style: _style(
                  30,
                  weight: FontWeight.w500,
                  color: AppColors.primaryStrong,
                ),
              ),
            ),
            prefixIconConstraints: const BoxConstraints(minWidth: 30),
            hintText: '0.00',
            hintStyle: _style(
              38,
              weight: FontWeight.w600,
              color: AppColors.primary.withValues(alpha: .32),
            ),
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
            errorBorder: InputBorder.none,
            focusedErrorBorder: InputBorder.none,
          ),
        ),
        Text(
          _editing
              ? 'Change this through payments or adjustments'
              : 'INR · Opening balance',
          textAlign: TextAlign.center,
          style: _style(11, color: AppColors.bodyText),
        ),
      ],
    ),
  );

  Widget _identityFields() => Padding(
    padding: const EdgeInsets.all(18),
    child: Column(
      children: [
        InkWell(
          onTap: _pickType,
          borderRadius: BorderRadius.circular(14),
          child: InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Liability type',
              suffixIcon: Icon(Icons.keyboard_arrow_down_rounded),
            ),
            child: Row(
              children: [
                AppOptionIcon(
                  glyph: _selectedType.icon,
                  fallbackIcon: Icons.credit_card_outlined,
                  size: 32,
                  iconSize: 18,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    _selectedType.label,
                    style: _style(14, weight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'Name',
            hintText: 'e.g. Home loan or GST due',
          ),
          validator: (value) => value == null || value.trim().isEmpty
              ? 'Liability name is required.'
              : null,
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _lender,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'Lender or person owed',
            hintText: 'Optional',
          ),
        ),
        if (_type == 'CREDIT_CARD') ...[
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _linkedAccountId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Linked credit-card account',
              helperText: 'The balance stays authoritative in Accounts.',
            ),
            items: [
              const DropdownMenuItem(
                value: '',
                child: Text('Select card account'),
              ),
              ..._accounts
                  .where((account) => account.type == 'credit_card')
                  .map(
                    (account) => DropdownMenuItem(
                      value: '${account.id}',
                      child: _accountOption(account),
                    ),
                  ),
            ],
            onChanged: (value) {
              final selected = _accounts
                  .where((account) => '${account.id}' == value)
                  .firstOrNull;
              setState(() {
                _linkedAccountId = value ?? '';
                if (!_editing && selected != null) {
                  _balance.text = selected.balance.abs().toStringAsFixed(2);
                }
              });
            },
            validator: (value) => value == null || value.isEmpty
                ? 'Choose the linked credit-card account.'
                : null,
          ),
        ],
        if (const ['AMORTIZED', 'INSTALLMENT'].contains(_model)) ...[
          const SizedBox(height: 16),
          TextFormField(
            controller: _originalAmount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Original amount',
              prefixText: '₹ ',
            ),
            validator: (value) {
              final amount = double.tryParse(value?.trim() ?? '');
              if (amount == null || !amount.isFinite || amount <= 0) {
                return 'Original amount is required.';
              }
              final balance = double.tryParse(_balance.text.trim());
              return balance != null && balance > amount
                  ? 'Original amount cannot be below the balance.'
                  : null;
            },
          ),
        ],
        if (_model != 'BALANCE_ONLY') ...[
          const SizedBox(height: 16),
          TextFormField(
            controller: _interestRate,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'APR (optional)',
              suffixText: '%',
            ),
            validator: (value) => _validateOptionalPositiveNumber(
              value,
              fieldName: 'APR',
              allowZero: true,
            ),
          ),
        ],
        if (_model == 'REVOLVING') ...[
          const SizedBox(height: 16),
          TextFormField(
            controller: _creditLimit,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Credit limit',
              prefixText: '₹ ',
            ),
            validator: (value) => _validateOptionalPositiveNumber(
              value,
              fieldName: 'credit limit',
            ),
          ),
        ],
      ],
    ),
  );

  Widget _paymentFields() => Padding(
    padding: const EdgeInsets.all(18),
    child: Column(
      children: [
        if (_model == 'REVOLVING') ...[
          TextFormField(
            controller: _minimumPayment,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Minimum due',
              prefixText: '₹ ',
            ),
            validator: (value) => _validateOptionalPositiveNumber(
              value,
              fieldName: 'minimum due',
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (_editing) ...[
          _paymentAmountField(scheduled: false),
          const SizedBox(height: 16),
        ],
        InkWell(
          onTap: _pickDueDate,
          borderRadius: BorderRadius.circular(14),
          child: InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Next due date (optional)',
              suffixIcon: Icon(Icons.calendar_today_outlined),
            ),
            child: Text(
              _nextDueDate == null
                  ? 'Not set'
                  : DateFormat('EEE, d MMM yyyy').format(_nextDueDate!),
              style: _style(14, weight: FontWeight.w600),
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _dueDay,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Usual due day (optional)',
            hintText: '1–31',
          ),
          validator: (value) {
            if (value == null || value.trim().isEmpty) return null;
            final day = int.tryParse(value);
            return day == null || day < 1 || day > 31
                ? 'Use a day from 1 to 31.'
                : null;
          },
        ),
      ],
    ),
  );

  Widget _paymentAmountField({required bool scheduled}) => TextFormField(
    controller: _paymentAmount,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(
      labelText: scheduled
          ? 'Monthly payment amount'
          : 'Monthly payment amount (optional)',
      helperText: scheduled ? 'Required for the monthly schedule.' : null,
      prefixText: '₹ ',
    ),
    validator: (value) {
      final text = value?.trim() ?? '';
      if (text.isEmpty) {
        return scheduled ? 'Enter the monthly payment amount.' : null;
      }
      return _validateOptionalPositiveNumber(text, fieldName: 'payment amount');
    },
  );

  String? _validateOptionalPositiveNumber(
    String? value, {
    required String fieldName,
    bool allowZero = false,
  }) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    final amount = double.tryParse(text);
    if (amount == null ||
        !amount.isFinite ||
        (allowZero ? amount < 0 : amount <= 0)) {
      return 'Enter a valid $fieldName.';
    }
    return null;
  }

  Widget _scheduleCard() => _whiteCard(
    Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'How should Finora help each month?',
            style: _style(14, weight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            'You can record payments yourself, get a reminder, or create the expense automatically.',
            style: _style(12, color: AppColors.muted),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in [
                const ('NONE', 'No schedule'),
                const ('REMINDER', 'Remind me'),
                if (_model != 'REVOLVING')
                  const ('AUTO_CREATE', 'Record automatically'),
              ])
                AppFilterChoice(
                  label: option.$2,
                  selected: _schedule == option.$1,
                  onSelected: () => setState(() => _schedule = option.$1),
                ),
            ],
          ),
          if (_model == 'REVOLVING') ...[
            const SizedBox(height: 8),
            Text(
              'Revolving balances can use reminders, but payments must be recorded after the statement split is known.',
              style: _style(11, color: AppColors.muted),
            ),
          ],
          const SizedBox(height: 16),
          _paymentAmountField(scheduled: _schedule != 'NONE'),
          if (_schedule != 'NONE') ...[
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _sourceAccountId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Pay from',
                helperText: 'Required for the monthly reminder.',
              ),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('Select account'),
                ),
                ..._accounts
                    .where((account) => account.type != 'credit_card')
                    .map(
                      (account) => DropdownMenuItem(
                        value: '${account.id}',
                        child: _accountOption(account),
                      ),
                    ),
              ],
              onChanged: (value) =>
                  setState(() => _sourceAccountId = value ?? ''),
              validator: (value) => value == null || value.isEmpty
                  ? 'Choose the account used for payments.'
                  : null,
            ),
          ],
        ],
      ),
    ),
  );

  Widget _accountOption(AccountOption account) {
    return AppDropdownOption(
      label: account.name,
      glyph: account.icon,
      fallbackIcon: Icons.account_balance_wallet_outlined,
    );
  }

  Widget _saveBar() => Material(
    color: AppColors.card,
    elevation: 12,
    shadowColor: const Color(0x1F211D35),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _editorWidth),
            child: FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(_editing ? Icons.check_rounded : Icons.add_rounded),
              label: Text(
                _saving
                    ? 'Saving…'
                    : _editing
                    ? 'Save changes'
                    : 'Add liability',
              ),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(54),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _whiteCard(Widget child) => Container(
    decoration: BoxDecoration(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: AppColors.cardBorder),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0A211D35),
          blurRadius: 18,
          offset: Offset(0, 6),
        ),
      ],
    ),
    child: child,
  );

  Widget _sectionLabel(String label) => Text(
    label,
    style: _style(
      11,
      weight: FontWeight.w800,
      color: AppColors.muted,
    ).copyWith(letterSpacing: .8),
  );
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../constants/liabilities.dart';
import '../services/dashboard_api.dart'
    show AccountOption, fetchAccounts, formatCurrency;
import '../services/liabilities_api.dart';
import '../theme/app_colors.dart';
import '../utils/navigation.dart';
import 'filter_controls.dart';
import 'selection_controls.dart';

const double _editorWidth = 640;
const int _maxTenureMonths = 600;

const _repaymentModelOptions = [
  (
    value: 'AMORTIZED',
    label: 'Regular loan payments',
    description: 'A loan repaid with regular payments',
    icon: Icons.trending_down_rounded,
  ),
  (
    value: 'REVOLVING',
    label: 'Reusable credit',
    description: 'A credit card, credit line, or overdraft',
    icon: Icons.sync_alt_rounded,
  ),
  (
    value: 'INSTALLMENT',
    label: 'Fixed instalments',
    description: 'A purchase or balance repaid over time',
    icon: Icons.calendar_view_month_rounded,
  ),
  (
    value: 'BALANCE_ONLY',
    label: 'Just track what I owe',
    description: 'Track the amount without a fixed payment plan',
    icon: Icons.account_balance_wallet_outlined,
  ),
];

class LiabilityEditor extends StatefulWidget {
  final Liability? liability;
  final String? presetId;

  const LiabilityEditor({super.key, this.liability, this.presetId});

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
  late final TextEditingController _tenureMonths;
  late final TextEditingController _accountLastFour;
  late final TextEditingController _notes;
  late String _type;
  late String _model;
  late String _paymentFrequency;
  late String _linkedAccountId;
  String _schedule = 'NONE';
  String _sourceAccountId = '';
  DateTime? _nextDueDate;
  DateTime? _startDate;
  DateTime? _expectedEndDate;
  List<AccountOption> _accounts = const [];
  late bool _setupComplete;
  bool _loading = true;
  bool _saving = false;
  bool _submitted = false;
  String? _loadError;
  String? _saveError;

  bool get _editing => widget.liability != null;
  bool get _linkedCardEmi =>
      _editing &&
      widget.liability!.sourceTransactionId != null &&
      widget.liability!.linkedAccountId != null &&
      const [
        'CREDIT_CARD_EMI',
        'NO_COST_EMI',
      ].contains(widget.liability!.liabilityType);
  LiabilityTypeOption get _selectedType => liabilityTypeFor(_type);
  String get _repaymentModelLabel => _repaymentModelOptions
      .firstWhere((option) => option.value == _model)
      .label;

  @override
  void initState() {
    super.initState();
    final item = widget.liability;
    final preset = item == null ? liabilityPresetById(widget.presetId) : null;
    _setupComplete = item != null || preset != null;
    _type = item?.liabilityType ?? preset?.liabilityType ?? 'HOME_LOAN';
    _model = item?.repaymentModel ?? preset?.repaymentModel ?? 'AMORTIZED';
    _paymentFrequency =
        item?.paymentFrequency ?? preset?.paymentFrequency ?? 'FLEXIBLE';
    _name = TextEditingController(text: item?.name ?? preset?.name ?? '');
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
    _tenureMonths = TextEditingController(
      text: item?.tenureMonths?.toString() ?? '',
    );
    _accountLastFour = TextEditingController(
      text: item?.accountNumberLastFour ?? '',
    );
    _notes = TextEditingController(text: item?.notes ?? '');
    _linkedAccountId = item?.linkedAccountId?.toString() ?? '';
    _nextDueDate = _parseDate(item?.nextDueDate);
    _startDate = _parseDate(item?.startDate);
    _expectedEndDate = _parseDate(item?.expectedEndDate);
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
      _tenureMonths,
      _accountLastFour,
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
  }) => GoogleFonts.dmSans(fontSize: size, fontWeight: weight, color: color);

  double? _optionalValue(TextEditingController controller) =>
      controller.text.trim().isEmpty
      ? null
      : double.tryParse(controller.text.trim());

  void _changeType(String value) {
    final option = liabilityTypeFor(value);
    setState(() {
      _type = value;
      _model = option.model;
      if (!const ['CREDIT_CARD', 'CREDIT_CARD_EMI'].contains(_type)) {
        _linkedAccountId = '';
      }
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

  void _changeRepaymentModel(String value) {
    setState(() {
      _model = value;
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

  void _useLinkedAccount(AccountOption account, {bool completeSetup = false}) {
    setState(() {
      _type = 'CREDIT_CARD';
      _model = 'REVOLVING';
      _linkedAccountId = '${account.id}';
      _lender.text = account.name;
      if (!_editing) {
        _balance.text = account.balance.abs().toStringAsFixed(2);
      }
      _creditLimit.text = account.creditLimit?.toStringAsFixed(2) ?? '';
      if (completeSetup) _setupComplete = true;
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
              'What kind of debt is it?',
              style: _style(19, weight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            for (final group
                in liabilityTypeOptions.map((e) => e.group).toSet()) ...[
              _sectionLabel(group.toUpperCase()),
              const SizedBox(height: 8),
              ...liabilityTypeOptions
                  .where((option) => option.group == group)
                  .where((option) => option.value != 'CREDIT_CARD_EMI')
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

  Future<void> _pickRepaymentModel() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .72,
        maxChildSize: .92,
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            Text(
              'How is this repaid?',
              style: _style(19, weight: FontWeight.w800),
            ),
            const SizedBox(height: 14),
            for (final option in _repaymentModelOptions)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppSelectionOptionTile(
                  title: option.label,
                  subtitle: option.description,
                  fallbackIcon: option.icon,
                  selected: option.value == _model,
                  onTap: () => Navigator.pop(context, option.value),
                ),
              ),
          ],
        ),
      ),
    );
    if (selected != null && mounted) _changeRepaymentModel(selected);
  }

  Future<void> _pickDueDate() async {
    await _pickDate(
      current: _nextDueDate,
      onChanged: (value) => _nextDueDate = value,
    );
  }

  Future<void> _pickDate({
    required DateTime? current,
    required ValueChanged<DateTime?> onChanged,
  }) async {
    FocusScope.of(context).unfocus();
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current ?? now,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 50),
    );
    if (picked != null && mounted) setState(() => onChanged(picked));
  }

  String? _formattedDate(DateTime? value) =>
      value == null ? null : DateFormat('yyyy-MM-dd').format(value);

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _submitted = true;
      _saveError = null;
    });
    if (!_formKey.currentState!.validate()) return;
    if (_paymentFrequency == 'MONTHLY' && _dueDay.text.trim().isEmpty) {
      setState(
        () => _saveError = 'Choose the usual due day for monthly payments.',
      );
      return;
    }
    if (_paymentFrequency == 'YEARLY' && _nextDueDate == null) {
      setState(
        () => _saveError = 'Choose the next due date for yearly payments.',
      );
      return;
    }
    final current = widget.liability;
    if (_linkedCardEmi &&
        current != null &&
        (int.tryParse(_tenureMonths.text.trim()) ?? 0) <
            current.installmentsPaid + (current.currentBalance > 0 ? 1 : 0)) {
      setState(
        () => _saveError =
            'Tenure must allow for paid instalments and the remaining balance.',
      );
      return;
    }
    final values = <String, dynamic>{
      'name': _name.text.trim(),
      'liability_type': _type,
      'repayment_model': _model,
      'payment_frequency': _paymentFrequency,
      'original_amount': _optionalValue(_originalAmount),
      if (!_editing) 'current_balance': double.parse(_balance.text.trim()),
      'currency_code': widget.liability?.currencyCode ?? 'INR',
      'interest_rate': _optionalValue(_interestRate),
      'minimum_payment': _optionalValue(_minimumPayment),
      'regular_payment_amount': _optionalValue(_paymentAmount),
      'due_day': _paymentFrequency == 'MONTHLY'
          ? int.tryParse(_dueDay.text.trim())
          : null,
      'tenure_months': int.tryParse(_tenureMonths.text.trim()),
      'next_due_date': _paymentFrequency == 'MONTHLY'
          ? null
          : _formattedDate(_nextDueDate),
      'lender_name': _lender.text.trim().isEmpty ? null : _lender.text.trim(),
      'account_number_last_four': _accountLastFour.text.trim().isEmpty
          ? null
          : _accountLastFour.text.trim(),
      'start_date': _formattedDate(_startDate),
      'expected_end_date': _formattedDate(_expectedEndDate),
      'credit_limit': _model == 'REVOLVING'
          ? _optionalValue(_creditLimit)
          : null,
      'linked_account_id':
          const ['CREDIT_CARD', 'CREDIT_CARD_EMI'].contains(_type)
          ? int.tryParse(_linkedAccountId)
          : null,
      'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      if (!_editing)
        'schedule_recurring':
            _paymentFrequency != 'FLEXIBLE' && _schedule != 'NONE',
      if (!_editing && _sourceAccountId.isNotEmpty)
        'source_account_id': int.parse(_sourceAccountId),
      if (!_editing && _schedule != 'NONE') 'recurring_create_mode': _schedule,
    };
    if (_linkedCardEmi) {
      for (final field in [
        'liability_type',
        'repayment_model',
        'payment_frequency',
        'original_amount',
        'linked_account_id',
        'start_date',
      ]) {
        values.remove(field);
      }
    }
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
                : () {
                    if (!_editing &&
                        _setupComplete &&
                        widget.presetId == null) {
                      setState(() => _setupComplete = false);
                      return;
                    }
                    goBackOrTo(context, '/liabilities');
                  },
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(
            _editing ? 'Edit loan or debt' : 'Add a loan or debt',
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
              : !_setupComplete
              ? _linkSetup()
              : _form(),
        ),
        bottomNavigationBar:
            ready &&
                _setupComplete &&
                MediaQuery.viewInsetsOf(context).bottom == 0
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

  Widget _linkSetup() {
    final cardAccounts = _accounts
        .where((account) => account.type == 'credit_card')
        .toList();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _editorWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Link an existing account?',
                style: _style(24, weight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                'Choose a credit-card account to fill in its details, or add another loan or debt yourself.',
                style: _style(13, color: AppColors.bodyText),
              ),
              const SizedBox(height: 24),
              _sectionLabel('YOUR CREDIT-CARD ACCOUNTS'),
              const SizedBox(height: 10),
              _whiteCard(
                cardAccounts.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(18),
                        child: Row(
                          children: [
                            const AppOptionIcon(
                              fallbackIcon: Icons.credit_card_off_outlined,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'No credit-card accounts found. You can continue with manual entry.',
                                style: _style(13, color: AppColors.bodyText),
                              ),
                            ),
                          ],
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Column(
                          children: [
                            for (final account in cardAccounts)
                              AppSelectionOptionTile(
                                title: account.name,
                                subtitle:
                                    '${formatCurrency(account.balance.abs())} outstanding',
                                glyph: account.icon,
                                fallbackIcon: Icons.credit_card_outlined,
                                selected: false,
                                onTap: () => _useLinkedAccount(
                                  account,
                                  completeSetup: true,
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => setState(() => _setupComplete = true),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Add another loan or debt'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Linked card balances stay synchronized with Accounts. Prefilled details can still be reviewed before saving.',
                textAlign: TextAlign.center,
                style: _style(12, color: AppColors.muted),
              ),
            ],
          ),
        ),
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
                        _sectionLabel('WHAT DO YOU OWE?'),
                        const SizedBox(height: 10),
                        _whiteCard(_identityFields()),
                        const SizedBox(height: 24),
                        _sectionLabel('BALANCE DETAILS'),
                        const SizedBox(height: 10),
                        _amountCard(),
                        if (_model != 'BALANCE_ONLY') ...[
                          const SizedBox(height: 10),
                          _whiteCard(_balanceFields()),
                        ],
                        const SizedBox(height: 24),
                        _sectionLabel('PAYMENT DETAILS'),
                        const SizedBox(height: 10),
                        _whiteCard(_paymentFields()),
                        if (!_editing && _paymentFrequency != 'FLEXIBLE') ...[
                          const SizedBox(height: 24),
                          _sectionLabel('$_paymentFrequency PAYMENT SETUP'),
                          const SizedBox(height: 10),
                          _scheduleCard(),
                        ],
                        const SizedBox(height: 24),
                        _financeTermsCard(),
                        const SizedBox(height: 10),
                        _advancedCard(),
                        if (_saveError != null) ...[
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: AppColors.dangerSoft,
                              borderRadius: AppRadii.card,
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

  Widget _advancedCard() => _whiteCard(
    ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
      title: Text('More options', style: _style(14, weight: FontWeight.w700)),
      subtitle: Text(
        'Optional settings for how this debt is tracked',
        style: _style(12, color: AppColors.muted),
      ),
      children: [
        if (_editing) ...[
          InkWell(
            onTap: _linkedCardEmi ? null : _pickRepaymentModel,
            borderRadius: AppRadii.card,
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: 'How is this repaid?',
                helperText: _linkedCardEmi
                    ? 'Set by the card purchase.'
                    : 'Finora selected this from the debt type.',
                suffixIcon: _linkedCardEmi
                    ? null
                    : const Icon(Icons.keyboard_arrow_down_rounded),
              ),
              child: Text(
                _repaymentModelLabel,
                style: _style(14, weight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        TextFormField(
          controller: _accountLastFour,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(4),
          ],
          decoration: const InputDecoration(
            labelText: 'Account last four (optional)',
            hintText: '1234',
          ),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _notes,
          minLines: 3,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Notes (optional)',
            hintText: 'Anything useful to remember',
          ),
        ),
      ],
    ),
  );

  Widget _amountCard() => Container(
    padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
    decoration: BoxDecoration(
      color: AppColors.primarySoft.withValues(alpha: .68),
      borderRadius: AppRadii.pagePanel,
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
          style: _style(12, color: AppColors.bodyText),
        ),
      ],
    ),
  );

  Widget _identityFields() => Padding(
    padding: const EdgeInsets.all(18),
    child: Column(
      children: [
        InkWell(
          onTap: _linkedCardEmi ? null : _pickType,
          borderRadius: AppRadii.card,
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: 'What kind of debt is it?',
              suffixIcon: _linkedCardEmi
                  ? null
                  : const Icon(Icons.keyboard_arrow_down_rounded),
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
        if (_type == 'CREDIT_CARD') ...[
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
              if (selected != null) {
                _useLinkedAccount(selected);
              } else {
                setState(() => _linkedAccountId = '');
              }
            },
            validator: (value) => value == null || value.isEmpty
                ? 'Choose the linked credit-card account.'
                : null,
          ),
          const SizedBox(height: 16),
        ],
        if (_linkedCardEmi) ...[
          InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Linked credit-card account',
              helperText:
                  'This EMI stays linked to its original card purchase.',
            ),
            child: Text(
              _accounts
                      .where((account) => '${account.id}' == _linkedAccountId)
                      .map((account) => account.name)
                      .firstOrNull ??
                  _linkedAccountId,
              style: _style(14, weight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 16),
        ],
        TextFormField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'Name',
            hintText: 'e.g. Home loan or GST due',
          ),
          validator: (value) => value == null || value.trim().isEmpty
              ? 'Enter a name for this loan or debt.'
              : null,
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _lender,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: 'Bank or person you owe (optional)',
            hintText: 'Optional',
          ),
        ),
      ],
    ),
  );

  Widget _balanceFields() => Padding(
    padding: const EdgeInsets.all(18),
    child: Column(
      children: [
        if (const ['AMORTIZED', 'INSTALLMENT'].contains(_model)) ...[
          TextFormField(
            controller: _originalAmount,
            enabled: !_linkedCardEmi,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Amount originally borrowed',
              prefixText: '₹ ',
            ),
            validator: (value) {
              final amount = double.tryParse(value?.trim() ?? '');
              if (amount == null || !amount.isFinite || amount <= 0) {
                return 'Enter the amount originally borrowed.';
              }
              final balance = double.tryParse(_balance.text.trim());
              return balance != null && balance > amount
                  ? 'The original amount cannot be below the amount still owed.'
                  : null;
            },
          ),
        ],
        if (_model == 'REVOLVING') ...[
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
        if (_model != 'BALANCE_ONLY') ...[
          const SizedBox(height: 16),
          TextFormField(
            controller: _interestRate,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Yearly interest rate (APR, optional)',
              suffixText: '%',
              helperText: 'APR is the yearly cost of borrowing. Leave it blank if you do not know it.',
            ),
            validator: (value) => _validateOptionalPositiveNumber(
              value,
              fieldName: 'APR',
              allowZero: true,
            ),
          ),
        ],
      ],
    ),
  );

  Widget _financeTermsCard() => _whiteCard(
    ExpansionTile(
      shape: const Border(),
      collapsedShape: const Border(),
      tilePadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
      childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
      title: Text(
        'Finance terms explained',
        style: _style(14, weight: FontWeight.w700),
      ),
      subtitle: Text(
        'Plain-language help for APR, EMI, tenure, and credit limits',
        style: _style(12, color: AppColors.muted),
      ),
      children: const [
        _FinanceTerm(
          term: 'APR',
          meaning: 'The yearly interest rate charged on borrowed money.',
        ),
        _FinanceTerm(
          term: 'EMI',
          meaning: 'A fixed instalment usually paid every month.',
        ),
        _FinanceTerm(
          term: 'Tenure',
          meaning: 'The total number of months or years allowed for repayment.',
        ),
        _FinanceTerm(
          term: 'Credit-limit usage',
          meaning:
              'How much of your available card limit is currently being used.',
        ),
      ],
    ),
  );

  Widget _paymentFields() => Padding(
    padding: const EdgeInsets.all(18),
    child: Column(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Payment schedule',
            style: _style(13, weight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 10),
        if (!_linkedCardEmi)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in [
                const ('FLEXIBLE', 'Flexible'),
                const ('MONTHLY', 'Monthly'),
                const ('YEARLY', 'Yearly'),
              ])
                AppFilterChoice(
                  label: option.$2,
                  selected: _paymentFrequency == option.$1,
                  onSelected: () => setState(() {
                    _paymentFrequency = option.$1;
                    if (_paymentFrequency == 'FLEXIBLE') _schedule = 'NONE';
                    if (_paymentFrequency == 'MONTHLY') {
                      _nextDueDate = null;
                    } else {
                      _dueDay.clear();
                    }
                  }),
                ),
            ],
          )
        else
          Text('Monthly', style: _style(14, weight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(
          _paymentFrequency == 'FLEXIBLE'
              ? 'Record payments whenever they happen.'
              : _paymentFrequency == 'MONTHLY'
              ? 'Payment is expected each month.'
              : 'Payment is expected each year. Set the next due date below.',
          style: _style(12, color: AppColors.muted),
        ),
        const SizedBox(height: 16),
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
        _paymentAmountField(
          scheduled:
              !_editing &&
              _paymentFrequency != 'FLEXIBLE' &&
              _schedule != 'NONE',
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _tenureMonths,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            labelText: 'Tenure (months, optional)',
            helperText: 'Planned term; does not change the payment schedule.',
          ),
          validator: (value) {
            final text = value?.trim() ?? '';
            if (text.isEmpty) {
              return _linkedCardEmi ? 'Enter the EMI tenure.' : null;
            }
            final months = int.tryParse(text);
            final minimum = _linkedCardEmi
                ? widget.liability!.installmentsPaid +
                      (widget.liability!.currentBalance > 0 ? 1 : 0)
                : 1;
            return months == null ||
                    months < minimum ||
                    months > _maxTenureMonths
                ? 'Use $minimum–$_maxTenureMonths months.'
                : null;
          },
        ),
        const SizedBox(height: 16),
        if (_paymentFrequency == 'MONTHLY')
          TextFormField(
            controller: _dueDay,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Usual due day',
              hintText: '1–31',
              helperText: 'The next due date is calculated automatically.',
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Choose the usual due day.';
              }
              final day = int.tryParse(value);
              return day == null || day < 1 || day > 31
                  ? 'Use a day from 1 to 31.'
                  : null;
            },
          )
        else
          _dateField(
            label: _paymentFrequency == 'YEARLY'
                ? 'Next due date'
                : 'Due date (optional)',
            value: _nextDueDate,
            onPick: _pickDueDate,
            onClear: () => setState(() => _nextDueDate = null),
          ),
        if (_editing && !_linkedCardEmi) ...[
          const SizedBox(height: 16),
          _dateField(
            label: 'Start date (optional)',
            value: _startDate,
            onPick: () => _pickDate(
              current: _startDate,
              onChanged: (value) => _startDate = value,
            ),
            onClear: () => setState(() => _startDate = null),
          ),
        ],
        if (_editing) ...[
          const SizedBox(height: 16),
          _dateField(
            label: 'Expected end date (optional)',
            value: _expectedEndDate,
            onPick: () => _pickDate(
              current: _expectedEndDate,
              onChanged: (value) => _expectedEndDate = value,
            ),
            onClear: () => setState(() => _expectedEndDate = null),
          ),
        ],
      ],
    ),
  );

  Widget _dateField({
    required String label,
    required DateTime? value,
    required VoidCallback onPick,
    required VoidCallback onClear,
  }) => InkWell(
    onTap: onPick,
    borderRadius: AppRadii.card,
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: value == null
            ? const Icon(Icons.calendar_today_outlined)
            : IconButton(
                tooltip: 'Clear date',
                onPressed: onClear,
                icon: const Icon(Icons.close_rounded),
              ),
      ),
      child: Text(
        value == null ? 'Not set' : DateFormat('EEE, d MMM yyyy').format(value),
        style: _style(14, weight: FontWeight.w600),
      ),
    ),
  );

  Widget _paymentAmountField({required bool scheduled}) => TextFormField(
    controller: _paymentAmount,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(
      labelText: scheduled
          ? 'Expected payment amount'
          : 'Expected payment amount (optional)',
      helperText: scheduled ? 'Required for the recurring payment.' : null,
      prefixText: '₹ ',
    ),
    validator: (value) {
      final text = value?.trim() ?? '';
      if (text.isEmpty) {
        return scheduled ? 'Enter the expected payment amount.' : null;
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
            'How should Finora help with ${_paymentFrequency.toLowerCase()} payments?',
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
              'Reusable credit can use reminders, but payments must be recorded after the statement breakdown is known.',
              style: _style(12, color: AppColors.muted),
            ),
          ],
          if (_schedule != 'NONE') ...[
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _sourceAccountId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Pay from',
                helperText: 'Required for the recurring payment.',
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
                    : 'Add loan or debt',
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
      borderRadius: AppRadii.card,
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

class _FinanceTerm extends StatelessWidget {
  final String term;
  final String meaning;

  const _FinanceTerm({required this.term, required this.meaning});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 112,
          child: Text(
            term,
            style: GoogleFonts.dmSans(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            meaning,
            style: GoogleFonts.dmSans(
              fontSize: 12,
              height: 1.45,
              color: AppColors.muted,
            ),
          ),
        ),
      ],
    ),
  );
}

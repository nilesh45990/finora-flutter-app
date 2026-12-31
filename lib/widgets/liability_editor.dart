import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../utils/haptics.dart';
import '../constants/liabilities.dart';
import '../services/dashboard_api.dart' show AccountOption, fetchAccounts;
import '../services/liabilities_api.dart';
import '../theme/app_colors.dart';
import '../utils/navigation.dart';

const _deferredTypes = {
  'CREDIT_CARD',
  'CREDIT_CARD_EMI',
  'NO_COST_EMI',
  'LINE_OF_CREDIT',
  'OVERDRAFT',
};

class LiabilityEditor extends StatefulWidget {
  final Liability? liability;
  final String? presetId;

  const LiabilityEditor({super.key, this.liability, this.presetId});

  @override
  State<LiabilityEditor> createState() => _LiabilityEditorState();
}

class _LiabilityEditorState extends State<LiabilityEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _lender;
  late final TextEditingController _originalAmount;
  late final TextEditingController _payment;
  late final TextEditingController _interestRate;
  late final TextEditingController _dueDay;
  late final TextEditingController _paymentCount;
  late final TextEditingController _lastFour;
  late final TextEditingController _notes;
  late String _type;
  late String _frequency;
  int? _sourceAccountId;
  DateTime? _nextDueDate;
  DateTime? _startDate;
  DateTime? _endDate;
  List<AccountOption> _accounts = const [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  bool get _editing => widget.liability != null;
  List<LiabilityTypeOption> get _types => liabilityTypeOptions
      .where((option) => !_deferredTypes.contains(option.value))
      .toList();

  @override
  void initState() {
    super.initState();
    final item = widget.liability;
    final preset = item == null ? liabilityPresetById(widget.presetId) : null;
    _type = item?.liabilityType ?? preset?.liabilityType ?? 'HOME_LOAN';
    if (_deferredTypes.contains(_type)) _type = 'OTHER_LIABILITY';
    _frequency = item?.paymentFrequency == 'YEARLY' ? 'YEARLY' : 'MONTHLY';
    _name = TextEditingController(text: item?.name ?? preset?.name ?? '');
    _lender = TextEditingController(text: item?.lenderName ?? '');
    _originalAmount = TextEditingController(
      text: item?.originalAmount?.toStringAsFixed(2) ?? '',
    );
    _payment = TextEditingController(
      text: item?.regularPaymentAmount?.toStringAsFixed(2) ?? '',
    );
    _interestRate = TextEditingController(
      text: item?.interestRate?.toString() ?? '',
    );
    _dueDay = TextEditingController(text: item?.dueDay?.toString() ?? '');
    _paymentCount = TextEditingController(
      text: item?.tenureMonths?.toString() ?? '',
    );
    _lastFour = TextEditingController(text: item?.accountNumberLastFour ?? '');
    _notes = TextEditingController(text: item?.notes ?? '');
    _nextDueDate = _parseDate(item?.nextDueDate);
    _startDate = _parseDate(item?.startDate);
    _endDate = _parseDate(item?.expectedEndDate);
    _loadAccounts();
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _lender,
      _originalAmount,
      _payment,
      _interestRate,
      _dueDay,
      _paymentCount,
      _lastFour,
      _notes,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  DateTime? _parseDate(String? value) =>
      value == null ? null : DateTime.tryParse(value);
  String? _date(DateTime? value) =>
      value == null ? null : DateFormat('yyyy-MM-dd').format(value);

  void _recalculateEndDate({DateTime? startDate, String? tenureText}) {
    final start = startDate ?? _startDate;
    final tenure = int.tryParse(tenureText ?? _paymentCount.text.trim());
    if (start == null || tenure == null || tenure < 1 || tenure > 600) {
      _endDate = null;
      return;
    }
    final targetMonth = start.month - 1 + tenure;
    final year = start.year + targetMonth ~/ 12;
    final month = targetMonth % 12 + 1;
    final lastDay = DateTime(year, month + 1, 0).day;
    _endDate = DateTime(year, month, start.day.clamp(1, lastDay));
  }

  Future<void> _loadAccounts() async {
    try {
      final rows = await fetchAccounts();
      if (!mounted) return;
      final liquid = rows
          .where(
            (account) =>
                const {'bank', 'cash', 'wallet'}.contains(account.type),
          )
          .toList();
      setState(() {
        _accounts = liquid;
        _sourceAccountId =
            liquid.where((account) => account.isDefault).firstOrNull?.id ??
            liquid.firstOrNull?.id;
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = '$error';
          _loading = false;
        });
      }
    }
  }

  Future<void> _pickDate(
    DateTime? current,
    ValueChanged<DateTime> onChanged,
  ) async {
    final now = DateTime.now();
    final value = await showDatePicker(
      context: context,
      initialDate: current ?? now,
      firstDate: DateTime(now.year - 10),
      lastDate: DateTime(now.year + 50),
    );
    if (value != null && mounted) setState(() => onChanged(value));
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    if (!_editing && _sourceAccountId == null) {
      setState(() => _error = 'Choose the account you usually pay from.');
      return;
    }
    if (_frequency == 'YEARLY' && _nextDueDate == null) {
      setState(() => _error = 'Choose the next due date.');
      return;
    }
    if (_startDate != null &&
        _endDate != null &&
        _endDate!.isBefore(_startDate!)) {
      setState(() => _error = 'End date must be on or after the start date.');
      return;
    }
    final values = <String, dynamic>{
      'name': _name.text.trim(),
      'liability_type': _type,
      'original_amount': double.parse(_originalAmount.text.trim()),
      'payment_frequency': _frequency,
      'regular_payment_amount': double.parse(_payment.text.trim()),
      'interest_rate': _interestRate.text.trim().isEmpty
          ? null
          : double.parse(_interestRate.text.trim()),
      'due_day': _frequency == 'MONTHLY'
          ? int.parse(_dueDay.text.trim())
          : null,
      'next_due_date': _frequency == 'YEARLY' ? _date(_nextDueDate) : null,
      'lender_name': _lender.text.trim().isEmpty ? null : _lender.text.trim(),
      'account_number_last_four': _lastFour.text.trim().isEmpty
          ? null
          : _lastFour.text.trim(),
      'start_date': _date(_startDate),
      'expected_end_date': _date(_endDate),
      'tenure_months': int.tryParse(_paymentCount.text.trim()),
      'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      if (!_editing) 'source_account_id': _sourceAccountId,
    };
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_editing) {
        await updateLiability(widget.liability!.id, values);
      } else {
        await createLiability(values);
      }
      AppHaptics.success();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      backgroundColor: AppColors.pageBackground,
      appBar: AppBar(
        backgroundColor: AppColors.pageBackground,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        leading: IconButton(
          onPressed: _saving ? null : () => goBackOrTo(context, '/liabilities'),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: Text(
          _editing ? 'Edit payment commitment' : 'Add payment commitment',
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
                children: [
                  const Text(
                    'Track the original liability amount and what you expect to pay. Recorded payments do not change the original amount.',
                  ),
                  const SizedBox(height: 18),
                  _card([
                    DropdownButtonFormField<String>(
                      initialValue: _type,
                      decoration: const InputDecoration(
                        labelText: 'Commitment type',
                      ),
                      items: _types
                          .map(
                            (option) => DropdownMenuItem(
                              value: option.value,
                              child: Text('${option.icon}  ${option.label}'),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setState(() => _type = value ?? _type),
                    ),
                    _field(_name, 'Name', required: true),
                    _field(
                      _originalAmount,
                      'Original liability amount',
                      required: true,
                      decimal: true,
                      helperText: 'For reference only. Recorded payments won’t change this amount.',
                    ),
                    _field(_lender, 'Lender or person (optional)'),
                    _field(
                      _lastFour,
                      'Last four digits (optional)',
                      digits: true,
                      maxLength: 4,
                    ),
                  ]),
                  const SizedBox(height: 16),
                  _card([
                    _field(
                      _payment,
                      'Expected payment',
                      required: true,
                      decimal: true,
                    ),
                    TextFormField(
                      controller: _interestRate,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Interest rate % (optional)',
                        helperText: 'For reference only; it does not change balances or split payments.',
                      ),
                      validator: (value) {
                        final text = value?.trim() ?? '';
                        if (text.isEmpty) return null;
                        final rate = double.tryParse(text);
                        return rate == null || rate < 0 || rate > 100
                            ? 'Enter a rate from 0 to 100.'
                            : null;
                      },
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: _frequency,
                      decoration: const InputDecoration(labelText: 'Frequency'),
                      items: const [
                        DropdownMenuItem(
                          value: 'MONTHLY',
                          child: Text('Monthly'),
                        ),
                        DropdownMenuItem(
                          value: 'YEARLY',
                          child: Text('Yearly'),
                        ),
                      ],
                      onChanged: (value) =>
                          setState(() => _frequency = value ?? _frequency),
                    ),
                    if (_frequency == 'MONTHLY')
                      _field(
                        _dueDay,
                        'Usual due day',
                        required: true,
                        digits: true,
                        min: 1,
                        max: 31,
                      )
                    else
                      _dateTile(
                        'Next due date',
                        _nextDueDate,
                        (value) => _nextDueDate = value,
                      ),
                    if (!_editing)
                      DropdownButtonFormField<int>(
                        initialValue: _sourceAccountId,
                        decoration: const InputDecoration(
                          labelText: 'Usually paid from',
                        ),
                        items: _accounts
                            .map(
                              (account) => DropdownMenuItem(
                                value: account.id,
                                child: Text(account.name),
                              ),
                            )
                            .toList(),
                        onChanged: (value) =>
                            setState(() => _sourceAccountId = value),
                      ),
                    _dateTile('Loan start date (optional)', _startDate, (
                      value,
                    ) {
                      _startDate = value;
                      _recalculateEndDate(startDate: value);
                    }),
                    TextFormField(
                      controller: _paymentCount,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Tenure in months (optional)',
                      ),
                      onChanged: (value) => setState(
                        () => _recalculateEndDate(tenureText: value),
                      ),
                      validator: (value) {
                        final text = value?.trim() ?? '';
                        if (text.isEmpty) return null;
                        final tenure = int.tryParse(text);
                        return tenure == null || tenure < 1 || tenure > 600
                            ? 'Enter a tenure from 1 to 600 months.'
                            : null;
                      },
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Expected end date'),
                      subtitle: Text(
                        _endDate == null
                            ? 'Add a start date and tenure'
                            : DateFormat('d MMM yyyy').format(_endDate!),
                      ),
                      trailing: const Icon(Icons.calculate_outlined),
                    ),
                    TextFormField(
                      controller: _notes,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Notes (optional)',
                      ),
                    ),
                  ]),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(
                        _error!,
                        style: const TextStyle(color: AppColors.dangerInk),
                      ),
                    ),
                ],
              ),
            ),
      bottomNavigationBar: _loading
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(
                    _saving
                        ? 'Saving…'
                        : _editing
                        ? 'Save commitment'
                        : 'Add commitment',
                  ),
                ),
              ),
            ),
    ),
  );

  Widget _card(List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          for (var index = 0; index < children.length; index++) ...[
            children[index],
            if (index < children.length - 1) const SizedBox(height: 14),
          ],
        ],
      ),
    ),
  );

  Widget _field(
    TextEditingController controller,
    String label, {
    bool required = false,
    bool digits = false,
    bool decimal = false,
    int? maxLength,
    int? min,
    int? max,
    String? helperText,
  }) => TextFormField(
    controller: controller,
    maxLength: maxLength,
    keyboardType: digits || decimal
        ? TextInputType.numberWithOptions(decimal: decimal)
        : null,
    inputFormatters: digits ? [FilteringTextInputFormatter.digitsOnly] : null,
    decoration: InputDecoration(labelText: label, helperText: helperText),
    validator: (value) {
      final text = value?.trim() ?? '';
      if (required && text.isEmpty) return '$label is required.';
      if (decimal && (double.tryParse(text) ?? 0) <= 0) {
        return 'Enter an amount greater than zero.';
      }
      if (digits && text.isNotEmpty) {
        final number = int.tryParse(text);
        if (number == null ||
            (min != null && number < min) ||
            (max != null && number > max)) {
          return 'Enter a valid value.';
        }
      }
      return null;
    },
  );

  Widget _dateTile(
    String label,
    DateTime? value,
    ValueChanged<DateTime> onChanged,
  ) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: Text(
      value == null ? 'Not set' : DateFormat('d MMM yyyy').format(value),
    ),
    trailing: const Icon(Icons.calendar_today_outlined),
    onTap: () => _pickDate(value, onChanged),
  );
}

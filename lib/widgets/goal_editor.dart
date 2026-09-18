import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../constants/goals.dart';
import '../services/dashboard_api.dart' show formatCurrency;
import '../services/goals_api.dart';
import '../theme/app_colors.dart';
import '../utils/navigation.dart';

const double _editorWidth = 640;

Color goalColor(String value) {
  final normalized = value.replaceFirst('#', '');
  final parsed = int.tryParse(normalized, radix: 16);
  return parsed == null
      ? AppColors.primary
      : Color(0xFF000000 | parsed & 0x00FFFFFF);
}

class GoalEditor extends StatefulWidget {
  final Goal? goal;
  final String? presetId;

  const GoalEditor({super.key, this.goal, this.presetId});

  @override
  State<GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends State<GoalEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _amount;
  late final TextEditingController _notes;
  DateTime? _targetDate;
  String _priority = 'MEDIUM';
  String _status = 'ACTIVE';
  String _icon = '🎯';
  String _color = '#6C5CE7';
  bool _saving = false;
  bool _submitted = false;
  String? _error;

  bool get _editing => widget.goal != null;
  TextStyle _style(double size, {FontWeight? weight, Color? color}) =>
      GoogleFonts.inter(
        fontSize: size,
        fontWeight: weight,
        color: color ?? AppColors.ink,
      );

  @override
  void initState() {
    super.initState();
    final goal = widget.goal;
    final preset = goal == null ? goalPresetById(widget.presetId) : null;
    _name = TextEditingController(text: goal?.name ?? preset?.name ?? '');
    _amount = TextEditingController(
      text: goal != null
          ? goal.targetAmount.toStringAsFixed(2)
          : preset?.targetAmount.toStringAsFixed(0) ?? '',
    );
    _notes = TextEditingController(text: goal?.notes ?? preset?.notes ?? '');
    _targetDate = _parseDate(goal?.targetDate);
    if (preset != null) {
      _targetDate = addGoalMonths(DateTime.now(), preset.months);
    }
    _priority = goal?.priority ?? preset?.priority ?? 'MEDIUM';
    _status = goal?.status ?? 'ACTIVE';
    _icon = goal?.icon ?? preset?.icon ?? '🎯';
    _color = goal?.color ?? preset?.color ?? '#6C5CE7';
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  DateTime? _parseDate(String? value) =>
      value == null || value.isEmpty ? null : DateTime.tryParse(value);

  Future<void> _pickDate() async {
    FocusScope.of(context).unfocus();
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _targetDate ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 50),
    );
    if (picked != null && mounted) setState(() => _targetDate = picked);
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (!_formKey.currentState!.validate()) return;
    final values = <String, dynamic>{
      'name': _name.text.trim(),
      'target_amount': double.parse(_amount.text.trim()),
      'target_date': _targetDate == null
          ? null
          : DateFormat('yyyy-MM-dd').format(_targetDate!),
      'priority': _priority,
      'status': _status,
      'icon': _icon,
      'color': _color,
      'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
    };
    setState(() => _saving = true);
    try {
      if (_editing) {
        await updateGoal(widget.goal!.id, values);
      } else {
        await createGoal(values);
      }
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
  Widget build(BuildContext context) {
    final accent = goalColor(_color);
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: AppColors.pageBackground,
        appBar: AppBar(
          backgroundColor: AppColors.pageBackground,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          centerTitle: true,
          systemOverlayStyle: SystemUiOverlayStyle.dark,
          leading: IconButton(
            onPressed: _saving ? null : () => goBackOrTo(context, '/goals'),
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: Text(
            _editing ? 'Edit goal' : 'New goal',
            style: _style(18, weight: FontWeight.w700),
          ),
        ),
        body: SafeArea(
          top: false,
          child: Form(
            key: _formKey,
            autovalidateMode: _submitted
                ? AutovalidateMode.always
                : AutovalidateMode.disabled,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: _editorWidth),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _preview(accent),
                        const SizedBox(height: 14),
                        _section(
                          title: 'Goal details',
                          subtitle: 'Set the target you want to work toward.',
                          children: [
                            _label('Goal name'),
                            TextFormField(
                              controller: _name,
                              textCapitalization: TextCapitalization.words,
                              onChanged: (_) => setState(() {}),
                              decoration: _input('Emergency Fund'),
                              validator: (value) =>
                                  value == null || value.trim().isEmpty
                                  ? 'Enter a goal name.'
                                  : null,
                            ),
                            const SizedBox(height: 16),
                            _label('Target amount'),
                            TextFormField(
                              controller: _amount,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r'^\d*\.?\d{0,2}'),
                                ),
                              ],
                              onChanged: (_) => setState(() {}),
                              decoration: _input('100000', prefix: '₹ '),
                              validator: (value) {
                                final amount = double.tryParse(
                                  value?.trim() ?? '',
                                );
                                return amount == null || amount <= 0
                                    ? 'Enter an amount greater than zero.'
                                    : null;
                              },
                            ),
                            const SizedBox(height: 16),
                            _label('Target date (optional)'),
                            _pickerField(
                              value: _targetDate == null
                                  ? 'No target date'
                                  : DateFormat('d MMM yyyy')
                                        .format(_targetDate!),
                              icon: Icons.event_outlined,
                              onTap: _pickDate,
                              trailing: _targetDate == null
                                  ? null
                                  : IconButton(
                                      tooltip: 'Clear date',
                                      onPressed: () =>
                                          setState(() => _targetDate = null),
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 19,
                                      ),
                                    ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        _section(
                          title: 'Style and tracking',
                          subtitle: 'Make this goal easy to recognize.',
                          children: [
                            _label('Icon'),
                            Wrap(
                              spacing: 9,
                              runSpacing: 9,
                              children: [
                                for (final icon in goalIcons)
                                  _iconChoice(icon, accent),
                              ],
                            ),
                            const SizedBox(height: 18),
                            _label('Color'),
                            Wrap(
                              spacing: 11,
                              runSpacing: 11,
                              children: [
                                for (final color in goalColors)
                                  _colorChoice(color),
                              ],
                            ),
                            const SizedBox(height: 18),
                            _label('Priority'),
                            _segments(
                              values: const ['LOW', 'MEDIUM', 'HIGH'],
                              selected: _priority,
                              onSelected: (value) =>
                                  setState(() => _priority = value),
                            ),
                            const SizedBox(height: 18),
                            _label('Status'),
                            _segments(
                              values: const [
                                'ACTIVE',
                                'PAUSED',
                                'COMPLETED',
                                'CANCELLED',
                              ],
                              selected: _status,
                              onSelected: (value) =>
                                  setState(() => _status = value),
                            ),
                            const SizedBox(height: 18),
                            _label('Notes (optional)'),
                            TextFormField(
                              controller: _notes,
                              minLines: 3,
                              maxLines: 5,
                              textCapitalization: TextCapitalization.sentences,
                              decoration: _input(
                                'Add a short note about why this goal matters.',
                              ),
                            ),
                          ],
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 14),
                          _errorBox(_error!),
                        ],
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: _saving ? null : _save,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(54),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          icon: _saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.check_rounded),
                          label: Text(
                            _saving
                                ? 'Saving…'
                                : _editing
                                ? 'Save changes'
                                : 'Create goal',
                            style: _style(
                              14,
                              weight: FontWeight.w800,
                              color: Colors.white,
                            ),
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
    );
  }

  Widget _preview(Color accent) {
    final amount = double.tryParse(_amount.text) ?? 0;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [accent, Color.lerp(accent, Colors.black, .18)!],
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: .22),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .18),
              borderRadius: BorderRadius.circular(17),
            ),
            child: Text(_icon, style: const TextStyle(fontSize: 27)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'GOAL PREVIEW',
                  style: _style(
                    10,
                    weight: FontWeight.w800,
                    color: Colors.white.withValues(alpha: .72),
                  ).copyWith(letterSpacing: 1.1),
                ),
                const SizedBox(height: 4),
                Text(
                  _name.text.trim().isEmpty
                      ? 'Your savings goal'
                      : _name.text.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _style(
                    17,
                    weight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  formatCurrency(amount),
                  style: _style(
                    13,
                    weight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _section({
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: AppColors.card,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: AppColors.cardBorder),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0D211D35),
          blurRadius: 20,
          offset: Offset(0, 7),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: _style(16, weight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(subtitle, style: _style(12, color: AppColors.muted)),
        const SizedBox(height: 20),
        ...children,
      ],
    ),
  );

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: _style(12, weight: FontWeight.w700)),
  );

  InputDecoration _input(String hint, {String? prefix}) => InputDecoration(
    hintText: hint,
    prefixText: prefix,
    filled: true,
    fillColor: AppColors.fieldBackground,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.fieldBorder),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: AppColors.fieldBorder),
    ),
  );

  Widget _pickerField({
    required String value,
    required IconData icon,
    required VoidCallback onTap,
    Widget? trailing,
  }) => Material(
    color: AppColors.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: AppColors.fieldBorder),
    ),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.only(left: 14, right: 6, top: 7, bottom: 7),
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppColors.primary),
            const SizedBox(width: 11),
            Expanded(
              child: Text(value, style: _style(13, weight: FontWeight.w600)),
            ),
            trailing ??
                const Icon(Icons.chevron_right_rounded, color: AppColors.muted),
          ],
        ),
      ),
    ),
  );

  Widget _iconChoice(String icon, Color accent) {
    final selected = _icon == icon;
    return InkWell(
      onTap: () => setState(() => _icon = icon),
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 46,
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: .12)
              : AppColors.statBackground,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? accent : AppColors.line,
            width: selected ? 2 : 1,
          ),
        ),
        child: Text(icon, style: const TextStyle(fontSize: 21)),
      ),
    );
  }

  Widget _colorChoice(String value) {
    final selected = _color == value;
    final color = goalColor(value);
    return InkWell(
      onTap: () => setState(() => _color = value),
      customBorder: const CircleBorder(),
      child: Container(
        width: 38,
        height: 38,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? color : Colors.transparent,
            width: 2,
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: selected
              ? const Icon(Icons.check_rounded, size: 18, color: Colors.white)
              : null,
        ),
      ),
    );
  }

  Widget _segments({
    required List<String> values,
    required String selected,
    required ValueChanged<String> onSelected,
  }) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final value in values)
        ChoiceChip(
          label: Text(
            value[0] + value.substring(1).toLowerCase(),
            style: _style(
              11,
              weight: FontWeight.w700,
              color: selected == value ? AppColors.primary : AppColors.bodyText,
            ),
          ),
          selected: selected == value,
          selectedColor: AppColors.primarySoft,
          backgroundColor: AppColors.statBackground,
          side: BorderSide(
            color: selected == value ? AppColors.primary : AppColors.line,
          ),
          showCheckmark: false,
          onSelected: (_) => onSelected(value),
        ),
    ],
  );

  Widget _errorBox(String message) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: AppColors.errorBackground,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.errorBorder),
    ),
    child: Row(
      children: [
        const Icon(Icons.error_outline_rounded, color: AppColors.errorText),
        const SizedBox(width: 10),
        Expanded(
          child: Text(message, style: _style(12, color: AppColors.errorText)),
        ),
      ],
    ),
  );
}

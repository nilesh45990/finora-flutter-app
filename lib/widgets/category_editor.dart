import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../utils/haptics.dart';
import '../services/categories_api.dart';
import '../theme/app_colors.dart';
import '../utils/navigation.dart';

const _editorWidth = 560.0;
const _defaultColor = '#0868B2';
const _icons = [
  '🍔',
  '🍽️',
  '🛒',
  '🚌',
  '✈️',
  '🏠',
  '🧾',
  '💡',
  '🎬',
  '🩺',
  '📚',
  '💼',
  '🐷',
  '🚗',
  '🎓',
  '❤️',
  '🎁',
  '⭐',
];
const _colors = [
  '#0868B2',
  '#3B82F6',
  '#14B8A6',
  '#22C55E',
  '#F59E0B',
  '#EF4444',
  '#EC4899',
  '#8B5CF6',
];

class CategoryEditor extends StatefulWidget {
  final Category? category;

  const CategoryEditor({super.key, this.category});

  @override
  State<CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends State<CategoryEditor> {
  final _formKey = GlobalKey<FormState>();
  final _scrollController = ScrollController();
  late final TextEditingController _name;
  late final TextEditingController _icon;
  late final TextEditingController _color;
  bool _saving = false;
  bool _submitted = false;
  String? _error;

  bool get _editing => widget.category != null;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.category?.name ?? '');
    _icon = TextEditingController(text: widget.category?.icon ?? _icons.first);
    _color = TextEditingController(
      text: _normalizedColor(widget.category?.colorCode) ?? _defaultColor,
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _icon.dispose();
    _color.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  String? _normalizedColor(String? value) {
    final color = value?.trim().toUpperCase();
    return color != null && RegExp(r'^#[0-9A-F]{6}$').hasMatch(color)
        ? color
        : null;
  }

  Color _previewColor() {
    final value = _normalizedColor(_color.text) ?? _defaultColor;
    return Color(int.parse('FF${value.substring(1)}', radix: 16));
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _submitted = true;
      _error = null;
    });
    if (!_formKey.currentState!.validate()) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final name = _name.text.trim();
      final icon = _icon.text.trim();
      final color = _normalizedColor(_color.text)!;
      if (_editing) {
        await updateCategory(
          widget.category!.id,
          name: name,
          icon: icon,
          colorCode: color,
        );
      } else {
        await createCategory(name: name, icon: icon, colorCode: color);
      }
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(_editing ? 'Category updated' : 'Category created'),
        ),
      );
      AppHaptics.success();
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = '$error';
      });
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
        elevation: 0,
        centerTitle: true,
        systemOverlayStyle: SystemUiOverlayStyle.dark.copyWith(
          statusBarColor: Colors.transparent,
          systemNavigationBarColor: AppColors.card,
        ),
        leading: IconButton(
          onPressed: _saving ? null : () => goBackOrTo(context, '/categories'),
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: Text(
          _editing ? 'Edit category' : 'New category',
          style: ink(AppTextSizes.title, weight: FontWeight.w600),
        ),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                controller: _scrollController,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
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
                            _preview(),
                            const SizedBox(height: 24),
                            _label('CATEGORY DETAILS'),
                            const SizedBox(height: 10),
                            _card(
                              Padding(
                                padding: const EdgeInsets.all(18),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    TextFormField(
                                      controller: _name,
                                      autofocus: !_editing,
                                      maxLength: 100,
                                      textCapitalization:
                                          TextCapitalization.words,
                                      style: ink(AppTextSizes.body),
                                      onChanged: (_) => setState(() {}),
                                      validator: (value) =>
                                          value == null || value.trim().isEmpty
                                          ? 'Enter a category name.'
                                          : null,
                                      decoration: _decoration(
                                        'Category name',
                                        'e.g. Pet care',
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    TextFormField(
                                      controller: _icon,
                                      maxLength: 50,
                                      style: ink(AppTextSizes.body),
                                      onChanged: (_) => setState(() {}),
                                      validator: (value) =>
                                          value == null || value.trim().isEmpty
                                          ? 'Choose or enter an icon.'
                                          : null,
                                      decoration: _decoration(
                                        'Icon',
                                        'Choose below or enter an emoji',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),
                            _label('CHOOSE AN ICON'),
                            const SizedBox(height: 10),
                            _card(
                              Padding(
                                padding: const EdgeInsets.all(14),
                                child: Wrap(
                                  spacing: 10,
                                  runSpacing: 10,
                                  children: [
                                    for (final icon in _icons)
                                      _iconChoice(icon),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),
                            _label('CATEGORY COLOR'),
                            const SizedBox(height: 10),
                            _card(
                              Padding(
                                padding: const EdgeInsets.all(18),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Wrap(
                                      spacing: 12,
                                      runSpacing: 12,
                                      children: [
                                        for (final color in _colors)
                                          _colorChoice(color),
                                      ],
                                    ),
                                    const SizedBox(height: 18),
                                    TextFormField(
                                      controller: _color,
                                      maxLength: 7,
                                      textCapitalization:
                                          TextCapitalization.characters,
                                      inputFormatters: [
                                        FilteringTextInputFormatter.allow(
                                          RegExp(r'[#0-9a-fA-F]'),
                                        ),
                                      ],
                                      style: ink(AppTextSizes.body),
                                      onChanged: (_) => setState(() {}),
                                      validator: (value) =>
                                          _normalizedColor(value) == null
                                          ? 'Use a 6-digit hex color, such as #0868B2.'
                                          : null,
                                      decoration: _decoration(
                                        'Custom color',
                                        '#0868B2',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: 18),
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: AppColors.errorBackground,
                                  borderRadius: AppRadii.card,
                                  border: Border.all(
                                    color: AppColors.errorBorder,
                                  ),
                                ),
                                child: Text(
                                  _error!,
                                  style: ink(
                                    AppTextSizes.small,
                                    color: AppColors.errorText,
                                  ),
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
            _saveBar(),
          ],
        ),
      ),
    ),
  );

  Widget _preview() => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      color: _previewColor().withValues(alpha: .10),
      borderRadius: AppRadii.pagePanel,
    ),
    child: Row(
      children: [
        Container(
          width: 62,
          height: 62,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _previewColor(),
            borderRadius: AppRadii.card,
          ),
          child: Text(
            _icon.text.trim().isEmpty ? '🏷️' : _icon.text.trim(),
            maxLines: 1,
            style: const TextStyle(
              fontSize: AppTextSizes.displayLarge,
              color: Colors.white,
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _name.text.trim().isEmpty ? 'Your category' : _name.text.trim(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ink(AppTextSizes.titleLarge, weight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Custom expense category',
                style: ink(AppTextSizes.small, color: AppColors.bodyText),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _iconChoice(String icon) {
    final selected = _icon.text.trim() == icon;
    return InkWell(
      onTap: () => setState(() => _icon.text = icon),
      borderRadius: AppRadii.card,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 48,
        height: 48,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.primarySoft : AppColors.pageBackground,
          borderRadius: AppRadii.card,
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.cardBorder,
            width: selected ? 2 : 1,
          ),
        ),
        child: Text(
          icon,
          style: const TextStyle(fontSize: AppTextSizes.headline),
        ),
      ),
    );
  }

  Widget _colorChoice(String color) {
    final value = Color(int.parse('FF${color.substring(1)}', radix: 16));
    final selected = _normalizedColor(_color.text) == color;
    return InkWell(
      onTap: () => setState(() => _color.text = color),
      customBorder: const CircleBorder(),
      child: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: value,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: [
            BoxShadow(
              color: selected ? value.withValues(alpha: .55) : AppColors.line,
              blurRadius: selected ? 0 : 2,
              spreadRadius: selected ? 3 : 1,
            ),
          ],
        ),
        child: selected
            ? const Icon(Icons.check_rounded, color: Colors.white, size: 22)
            : null,
      ),
    );
  }

  Widget _saveBar() => Material(
    color: AppColors.card,
    child: SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.line)),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _editorWidth),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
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
                      : 'Create category',
                  style: ink(
                    AppTextSizes.body,
                    weight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _card(Widget child) => Container(
    decoration: BoxDecoration(
      color: AppColors.card,
      borderRadius: AppRadii.card,
      border: Border.all(color: AppColors.cardBorder),
      boxShadow: const [
        BoxShadow(
          color: AppColors.shadowSubtle,
          blurRadius: 20,
          offset: Offset(0, 7),
        ),
      ],
    ),
    child: child,
  );

  Widget _label(String text) => Text(
    text,
    style: ink(
      AppTextSizes.caption,
      weight: FontWeight.w700,
      color: AppColors.muted,
    ).copyWith(letterSpacing: 1.2),
  );

  InputDecoration _decoration(String label, String hint) => InputDecoration(
    labelText: label,
    hintText: hint,
    counterText: '',
    labelStyle: ink(AppTextSizes.label, color: AppColors.fieldLabel),
    hintStyle: ink(AppTextSizes.label, color: AppColors.fieldPlaceholder),
    filled: true,
    fillColor: AppColors.fieldBackground,
    border: OutlineInputBorder(
      borderRadius: AppRadii.card,
      borderSide: const BorderSide(color: AppColors.fieldBorder),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: AppRadii.card,
      borderSide: const BorderSide(color: AppColors.fieldBorder),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: AppRadii.card,
      borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
    ),
  );
}

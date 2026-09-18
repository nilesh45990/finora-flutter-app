import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/app_colors.dart';

/// Shared building blocks for feature filter sheets. Keeping the frame,
/// labels, choices, and actions here gives every list screen the same filter
/// behavior while still allowing each feature to supply its own fields.
class AppFilterSheet extends StatelessWidget {
  final String title;
  final Widget child;
  final VoidCallback onReset;
  final VoidCallback onApply;
  final VoidCallback? onCancel;
  final String applyLabel;

  const AppFilterSheet({
    super.key,
    required this.title,
    required this.child,
    required this.onReset,
    required this.onApply,
    this.onCancel,
    this.applyLabel = 'Apply filters',
  });

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                TextButton(onPressed: onReset, child: const Text('Reset')),
                Expanded(
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close filters',
                  onPressed: onCancel ?? () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
            const SizedBox(height: 12),
            child,
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed:
                        onCancel ?? () => Navigator.of(context).pop(false),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      side: const BorderSide(color: AppColors.fieldBorder),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: onApply,
                    child: Text(applyLabel),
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

class AppFilterSectionLabel extends StatelessWidget {
  final String label;

  const AppFilterSectionLabel(this.label, {super.key});

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: GoogleFonts.inter(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      color: AppColors.fieldLabel,
    ),
  );
}

class AppFilterChoice extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onSelected;

  const AppFilterChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) => ChoiceChip(
    label: Text(label),
    selected: selected,
    onSelected: (_) => onSelected(),
    selectedColor: AppColors.primarySoft,
    side: BorderSide(
      color: selected ? AppColors.primary : AppColors.fieldBorder,
    ),
    labelStyle: GoogleFonts.inter(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: selected ? AppColors.primaryStrong : AppColors.fieldLabel,
    ),
    showCheckmark: false,
  );
}

class AppFilterSwitch extends StatelessWidget {
  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const AppFilterSwitch({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
    contentPadding: EdgeInsets.zero,
    title: Text(label, style: GoogleFonts.inter(fontWeight: FontWeight.w600)),
    subtitle: subtitle == null ? null : Text(subtitle!),
    value: value,
    activeTrackColor: AppColors.primary,
    onChanged: onChanged,
  );
}

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/app_colors.dart';

/// Standard icon treatment for selectable domain objects.
///
/// Emoji/text glyphs take precedence over [fallbackIcon]. This allows accounts
/// and liabilities to retain their configured identity while categories and
/// generic choices can use Material icons.
class AppOptionIcon extends StatelessWidget {
  final String? glyph;
  final IconData fallbackIcon;
  final double size;
  final double iconSize;
  final Color backgroundColor;
  final Color foregroundColor;
  final double borderRadius;

  const AppOptionIcon({
    super.key,
    this.glyph,
    required this.fallbackIcon,
    this.size = 40,
    this.iconSize = 20,
    this.backgroundColor = AppColors.primarySoft,
    this.foregroundColor = AppColors.primary,
    this.borderRadius = 12,
  });

  @override
  Widget build(BuildContext context) {
    final visibleGlyph = glyph?.trim();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(borderRadius),
        ),
        child: visibleGlyph?.isNotEmpty == true
            ? Text(
                visibleGlyph!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: iconSize - 1, height: 1),
              )
            : Icon(fallbackIcon, size: iconSize, color: foregroundColor),
      ),
    );
  }
}

/// Compact option presentation for `DropdownMenuItem` children.
class AppDropdownOption extends StatelessWidget {
  final String label;
  final String? glyph;
  final IconData fallbackIcon;

  const AppDropdownOption({
    super.key,
    required this.label,
    this.glyph,
    required this.fallbackIcon,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        AppOptionIcon(
          glyph: glyph,
          fallbackIcon: fallbackIcon,
          size: 28,
          iconSize: 16,
          borderRadius: 9,
        ),
        const SizedBox(width: 9),
        Expanded(child: Text(label, overflow: TextOverflow.ellipsis)),
      ],
    );
  }
}

/// Standard row for searchable sheets and other option lists.
class AppSelectionOptionTile extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? glyph;
  final IconData fallbackIcon;
  final bool selected;
  final VoidCallback onTap;
  final EdgeInsetsGeometry contentPadding;

  const AppSelectionOptionTile({
    super.key,
    required this.title,
    this.subtitle,
    this.glyph,
    required this.fallbackIcon,
    required this.selected,
    required this.onTap,
    this.contentPadding = const EdgeInsets.symmetric(horizontal: 12),
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      selected: selected,
      selectedTileColor: AppColors.primarySoft.withValues(alpha: .5),
      shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
      contentPadding: contentPadding,
      minVerticalPadding: 12,
      leading: AppOptionIcon(glyph: glyph, fallbackIcon: fallbackIcon),
      title: Text(
        title,
        style: GoogleFonts.dmSans(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: AppColors.ink,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: GoogleFonts.dmSans(
                fontSize: 12,
                color: AppColors.bodyText,
              ),
            ),
      trailing: selected
          ? const Icon(Icons.check_circle_rounded, color: AppColors.primary)
          : null,
      onTap: onTap,
    );
  }
}

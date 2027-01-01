import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Emoji that were stored without Unicode support come back as question marks.
final _unreadableGlyph = RegExp(r'^[?\uFFFD]+$');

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
    final showGlyph =
        visibleGlyph?.isNotEmpty == true &&
        !_unreadableGlyph.hasMatch(visibleGlyph!);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(borderRadius),
        ),
        child: showGlyph
            ? Text(
                visibleGlyph,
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
        style: textStyle(
          AppTextSizes.body,
          weight: FontWeight.w600,
          color: AppColors.ink,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: textStyle(AppTextSizes.small, color: AppColors.bodyText),
            ),
      trailing: selected
          ? const Icon(Icons.check_circle_rounded, color: AppColors.primary)
          : null,
      onTap: onTap,
    );
  }
}

class AppTypeTab {
  final String value;
  final String label;
  final String? semanticsLabel;
  final IconData icon;

  /// Fill of the tab while it is selected.
  final Color color;

  const AppTypeTab({
    required this.value,
    required this.label,
    this.semanticsLabel,
    required this.icon,
    this.color = AppColors.primary,
  });
}

/// Tabs that choose what kind of record a form creates.
class AppTypeTabs extends StatelessWidget {
  final List<AppTypeTab> tabs;
  final String selected;
  final ValueChanged<String> onSelected;

  /// Hides the icons when the keyboard leaves little room.
  final bool compact;

  const AppTypeTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.card,
    borderRadius: AppRadii.card,
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: EdgeInsets.all(compact ? 3 : 5),
      child: Row(children: [for (final tab in tabs) _tab(context, tab)]),
    ),
  );

  Widget _tab(BuildContext context, AppTypeTab tab) {
    final isSelected = tab.value == selected;
    final foreground = isSelected ? Colors.white : AppColors.bodyText;
    return Expanded(
      child: Semantics(
        button: true,
        selected: isSelected,
        child: Material(
          color: isSelected ? tab.color : Colors.transparent,
          borderRadius: AppRadii.card,
          child: InkWell(
            onTap: () => onSelected(tab.value),
            borderRadius: AppRadii.card,
            child: Padding(
              padding: EdgeInsets.symmetric(
                vertical: compact ? 11 : 14,
                horizontal: 4,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!compact) ...[
                    Icon(tab.icon, size: 20, color: foreground),
                    const SizedBox(height: 6),
                  ],
                  Text(
                    tab.label,
                    semanticsLabel: tab.semanticsLabel,
                    textAlign: TextAlign.center,
                    textScaler: MediaQuery.textScalerOf(
                      context,
                    ).clamp(maxScaleFactor: AppTextSizes.maxTabLabelTextScale),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textStyle(
                      AppTextSizes.small,
                      weight: FontWeight.w600,
                      color: foreground,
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
}

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/app_colors.dart';

class SearchFilterBar extends StatelessWidget {
  /// A 44dp control keeps the toolbar compact while preserving the minimum
  /// recommended touch target.
  static const double _controlHeight = 44;
  static const BorderRadius _controlRadius = BorderRadius.all(
    AppRadii.cardRadius,
  );

  final TextEditingController controller;
  final String hintText;
  final String filterTooltip;
  final int activeFilterCount;
  final Color accentColor;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback onClear;
  final VoidCallback onFilterPressed;

  const SearchFilterBar({
    super.key,
    required this.controller,
    required this.hintText,
    required this.filterTooltip,
    required this.activeFilterCount,
    this.accentColor = AppColors.primary,
    required this.onChanged,
    required this.onClear,
    required this.onFilterPressed,
    this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _controlHeight,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SizedBox(
            height: _controlHeight,
            child: TextField(
              controller: controller,
              textInputAction: TextInputAction.search,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              style: GoogleFonts.dmSans(fontSize: 13, color: AppColors.ink),
              decoration: InputDecoration(
                constraints: const BoxConstraints.tightFor(
                  height: _controlHeight,
                ),
                isDense: true,
                hintText: hintText,
                hintStyle: GoogleFonts.dmSans(
                  fontSize: 13,
                  color: AppColors.fieldPlaceholder,
                ),
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                prefixIconConstraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: _controlHeight,
                ),
                suffixIcon: controller.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          controller.clear();
                          onClear();
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                suffixIconConstraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: _controlHeight,
                ),
                filled: true,
                fillColor: AppColors.card,
                contentPadding: const EdgeInsets.only(right: 14),
                border: const OutlineInputBorder(
                  borderRadius: _controlRadius,
                  borderSide: BorderSide(color: AppColors.fieldBorder),
                ),
                enabledBorder: const OutlineInputBorder(
                  borderRadius: _controlRadius,
                  borderSide: BorderSide(color: AppColors.fieldBorder),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: _controlRadius,
                  borderSide: BorderSide(color: accentColor, width: 1.5),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox.square(
          dimension: _controlHeight,
          child: Tooltip(
            message: filterTooltip,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: Material(
                    color: accentColor,
                    borderRadius: _controlRadius,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onFilterPressed,
                      borderRadius: _controlRadius,
                      child: const Center(
                        child: Icon(
                          Icons.tune_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ),
                if (activeFilterCount > 0)
                  Positioned(
                    top: -4,
                    right: -4,
                    child: Badge(
                      label: Text('$activeFilterCount'),
                      backgroundColor: AppColors.danger,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// Shared sticky header for list-page search and filter controls.
///
/// Summary/stat cards should be placed in earlier slivers so they scroll away,
/// while this delegate keeps the controls available above the result list.
class PinnedFilterHeaderDelegate extends SliverPersistentHeaderDelegate {
  final double height;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color backgroundColor;

  const PinnedFilterHeaderDelegate({
    required this.height,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.backgroundColor = AppColors.shellBackground,
  });

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => Material(
    color: backgroundColor,
    elevation: overlapsContent ? 2 : 0,
    shadowColor: const Color(0x18211D35),
    child: Padding(
      padding: padding,
      child: SizedBox.expand(child: child),
    ),
  );

  @override
  bool shouldRebuild(covariant PinnedFilterHeaderDelegate oldDelegate) =>
      height != oldDelegate.height ||
      child != oldDelegate.child ||
      padding != oldDelegate.padding ||
      backgroundColor != oldDelegate.backgroundColor;
}

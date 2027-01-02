import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';

/// Hisabniti's shared visual language: calm financial blue, cool neutral
/// surfaces, and DM Sans for clear numbers and compact mobile labels.
class AppTheme {
  AppTheme._();

  static ThemeData light() {
    final base = ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: AppColors.pageBackground,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.primary,
        primary: AppColors.primary,
        surface: AppColors.card,
      ),
    );

    return base.copyWith(
      textTheme: GoogleFonts.dmSansTextTheme(base.textTheme).copyWith(
        displayLarge: GoogleFonts.dmSans(
          fontSize: AppTextSizes.hero,
          height: 1.1,
          letterSpacing: -0.5,
          color: AppColors.loginInk,
        ),
        headlineLarge: GoogleFonts.dmSans(
          fontSize: AppTextSizes.headlineLarge,
          fontWeight: FontWeight.w600,
          color: AppColors.ink,
        ),
        headlineMedium: GoogleFonts.dmSans(
          fontSize: AppTextSizes.titleLarge,
          fontWeight: FontWeight.w600,
          color: AppColors.ink,
        ),
        headlineSmall: GoogleFonts.dmSans(
          fontSize: AppTextSizes.title,
          fontWeight: FontWeight.w600,
          color: AppColors.ink,
        ),
        titleLarge: GoogleFonts.dmSans(
          fontSize: AppTextSizes.bodyLarge,
          fontWeight: FontWeight.w600,
          color: AppColors.ink,
        ),
        titleMedium: GoogleFonts.dmSans(
          fontSize: AppTextSizes.body,
          fontWeight: FontWeight.w600,
          color: AppColors.ink,
        ),
        titleSmall: GoogleFonts.dmSans(
          fontSize: AppTextSizes.label,
          fontWeight: FontWeight.w600,
          color: AppColors.ink,
        ),
        bodyLarge: GoogleFonts.dmSans(
          fontSize: AppTextSizes.bodyLarge,
          color: AppColors.bodyText,
        ),
        bodyMedium: GoogleFonts.dmSans(
          fontSize: AppTextSizes.body,
          color: AppColors.bodyText,
        ),
        bodySmall: GoogleFonts.dmSans(
          fontSize: AppTextSizes.small,
          color: AppColors.muted,
        ),
        labelLarge: GoogleFonts.dmSans(
          fontSize: AppTextSizes.body,
          fontWeight: FontWeight.w600,
          color: AppColors.ink,
        ),
        labelMedium: GoogleFonts.dmSans(
          fontSize: AppTextSizes.small,
          fontWeight: FontWeight.w600,
          color: AppColors.muted,
        ),
        labelSmall: GoogleFonts.dmSans(
          fontSize: AppTextSizes.caption,
          fontWeight: FontWeight.w500,
          color: AppColors.muted,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.fieldBackground,
        hintStyle: GoogleFonts.dmSans(
          color: AppColors.fieldPlaceholder,
          fontSize: AppTextSizes.body,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 15,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: AppRadii.control,
          borderSide: const BorderSide(color: AppColors.fieldBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadii.control,
          borderSide: const BorderSide(color: AppColors.fieldBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadii.control,
          borderSide: const BorderSide(color: AppColors.primary, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadii.control,
          borderSide: const BorderSide(color: AppColors.errorText),
        ),
      ),
      cardTheme: CardThemeData(
        color: AppColors.card,
        elevation: 0.7,
        shadowColor: AppColors.shadowMedium,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadii.card,
          side: const BorderSide(color: AppColors.cardBorder),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size(44, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          textStyle: GoogleFonts.dmSans(
            fontSize: AppTextSizes.label,
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(borderRadius: AppRadii.control),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 4,
        shape: CircleBorder(),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.card,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: AppRadii.sheetRadius),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppColors.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: AppRadii.card),
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.line,
        thickness: 1,
        space: 1,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.primary,
        linearTrackColor: AppColors.trackBackground,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(54),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          textStyle: GoogleFonts.dmSans(
            fontSize: AppTextSizes.body,
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(borderRadius: AppRadii.control),
          elevation: 2,
          shadowColor: AppColors.primary.withValues(alpha: 0.24),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          side: const BorderSide(color: AppColors.primary),
          minimumSize: const Size(44, 48),
          textStyle: GoogleFonts.dmSans(fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: AppRadii.control),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.primary,
          textStyle: GoogleFonts.dmSans(fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: AppRadii.compact),
        ),
      ),
      // Selected and resting colours match the chips below.
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          // A disabled control still shows which segment is chosen.
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (!states.contains(WidgetState.selected)) return AppColors.card;
            return states.contains(WidgetState.disabled)
                ? AppColors.primary.withValues(alpha: .6)
                : AppColors.primary;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return Colors.white;
            return states.contains(WidgetState.disabled)
                ? AppColors.muted
                : AppColors.bodyText;
          }),
          side: const WidgetStatePropertyAll(
            BorderSide(color: AppColors.cardBorder),
          ),
          shape: const WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: AppRadii.card),
          ),
          textStyle: WidgetStatePropertyAll(
            GoogleFonts.dmSans(
              fontSize: AppTextSizes.small,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: AppColors.primarySoft,
        selectedColor: AppColors.primary,
        side: const BorderSide(color: AppColors.cardBorder),
        shape: RoundedRectangleBorder(borderRadius: AppRadii.compact),
        checkmarkColor: Colors.white,
        // Selected chips sit on the primary fill, so their label turns white.
        labelStyle: WidgetStateTextStyle.resolveWith(
          (states) => GoogleFonts.dmSans(
            fontSize: AppTextSizes.small,
            fontWeight: FontWeight.w600,
            color: states.contains(WidgetState.selected)
                ? Colors.white
                : AppColors.ink,
          ),
        ),
      ),
    );
  }

  /// Large DM Sans heading used on the login, signup and recovery pages.
  static TextStyle authHeading(double size) => GoogleFonts.dmSans(
    fontSize: size,
    fontWeight: FontWeight.w700,
    height: 1.1,
    letterSpacing: -0.5,
    color: AppColors.loginInk,
  );
}

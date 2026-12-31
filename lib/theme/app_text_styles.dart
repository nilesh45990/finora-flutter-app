import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';

/// Shared DM Sans text style. Pass a size from [AppTextSizes]; a null
/// [weight] or [color] inherits from the surrounding text style (for example
/// a button's foreground color).
TextStyle textStyle(double size, {FontWeight? weight, Color? color}) =>
    GoogleFonts.dmSans(fontSize: size, fontWeight: weight, color: color);

/// Primary text, defaulting to regular [AppColors.ink].
TextStyle ink(
  double size, {
  FontWeight weight = FontWeight.w400,
  Color color = AppColors.ink,
}) => textStyle(size, weight: weight, color: color);

/// Secondary text in [AppColors.muted].
TextStyle muted(double size, {FontWeight weight = FontWeight.w400}) =>
    textStyle(size, weight: weight, color: AppColors.muted);

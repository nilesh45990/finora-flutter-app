import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../constants/branding.dart';
import '../theme/app_colors.dart';

class AppLogoMark extends StatelessWidget {
  final double size;

  const AppLogoMark({super.key, required this.size});

  @override
  Widget build(BuildContext context) => Image.asset(
    Branding.logoAsset,
    width: size,
    height: size,
    filterQuality: FilterQuality.medium,
    excludeFromSemantics: true,
  );
}

class AppWordmark extends StatelessWidget {
  final double fontSize;

  const AppWordmark({super.key, required this.fontSize});

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: Branding.wordmarkPrimary,
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w700,
            color: AppColors.loginInk,
          ),
        ),
        TextSpan(
          text: Branding.wordmarkAccent,
          style: GoogleFonts.poppins(
            fontWeight: FontWeight.w500,
            color: AppColors.logoAccent,
          ),
        ),
      ],
      style: TextStyle(fontSize: fontSize, letterSpacing: -fontSize * .02),
    ),
    semanticsLabel: Branding.productName,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );
}

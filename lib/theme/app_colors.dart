import 'package:flutter/material.dart';

/// Colors extracted from https://finora-web-six.vercel.app/login
/// (see `.login-page`, `.login-panel`, `.login-showcase` in the web CSS).
class AppColors {
  AppColors._();

  // Brand / login tokens
  static const loginInk = Color(0xFF171529);
  static const loginMuted = Color(0xFF6D687D);
  static const loginPurple = Color(0xFF6C5CE7);
  static const loginPurpleDark = Color(0xFF4333BA);
  static const loginPurpleSoft = Color(0xFFF6F3FF);
  static const loginPurpleBorder = Color(0xFFD8D1F6);

  // Page + card
  static const pageBackground = Color(0xFFF5F2EC);
  static const card = Colors.white;
  static const cardBorder = Color(0x17171529); // #17152917

  // Form
  static const fieldLabel = Color(0xFF4F4A5F);
  static const fieldBackground = Color(0xFFFBFAFC);
  static const fieldBorder = Color(0xFFDEDBE6);
  static const fieldPlaceholder = Color(0xFFAAA6B3);

  // Showcase (right / bottom dark panel)
  static const showcaseStart = Color(0xFF26203F);
  static const showcaseEnd = Color(0xFF171529);
  static const showcaseKicker = Color(0xFFC9C1FF);
  static const showcaseBody = Color(0x9EFFFFFF);

  // Overview / insight cards inside showcase
  static const overviewBadgeBackground = Color(0xFFEEEAFD);
  static const trackBackground = Color(0xFFECEAF1);
  static const statBackground = Color(0xFFF8F7FA);
  static const statCaption = Color(0xFF888394);

  // States
  static const errorText = Color(0xFF9E3333);
  static const errorBackground = Color(0xFFFFF1F1);
  static const errorBorder = Color(0xFFF2C6C6);
  static const recoveryTitle = Color(0xFF30266C);
  static const recoveryBody = Color(0xFF706987);
  static const lockoutBorder = Color(0xFFEDC6B7);
  static const lockoutBackground = Color(0xFFFFF5F1);
  static const lockoutTitle = Color(0xFF873F2F);
  static const lockoutBody = Color(0xFF815C53);
  static const lockoutLink = Color(0xFF7C3C72);

  // The approved mobile design uses an ivory canvas and white card surfaces.
  static const shellBackground = pageBackground;
  static const balanceGradientStart = Color(0xFF7968EE);
  static const balanceGradientEnd = Color(0xFF5848D6);
  static const balancePositive = Color(0xFFBFF5D2);
  static const balanceNegative = Color(0xFFFFD8D8);
  static const successInk = Color(0xFF14804A);
  static const dangerInk = Color(0xFFBD3030);
  static const ink = Color(0xFF1A1D29);
  static const muted = Color(0xFF8A8FA3);
  static const line = Color(0xFFEEF0F5);
  static const primary = Color(0xFF6C5CE7);
  static const primarySoft = Color(0xFFEEE9FE);
  static const primaryStrong = Color(0xFF5848D6);
  static const success = Color(0xFF22C55E);
  static const successSoft = Color(0xFFE7F8EE);
  static const danger = Color(0xFFEF4444);
  static const dangerSoft = Color(0xFFFDECEC);
  static const warning = Color(0xFFF59E0B);
  static const warningSoft = Color(0xFFFFF2DD);
  static const info = Color(0xFF3B82F6);
  static const infoSoft = Color(0xFFE5EEFE);
  static const avatarGradientStart = Color(0xFFFCA5A5);
  static const avatarGradientEnd = Color(0xFFF472B6);
  static const logoGradientEnd = Color(0xFFA48BFA);
  static const upgradeCardBackground = Color(0xFFF8F7FF);
  static const upgradeCardBorder = Color(0xFFE8E3FB);
  static const bodyText = Color(0xFF5F6478);

  // Signup / recovery showcase + success states (mirrors Signup.css and
  // PasswordRecovery.css tokens).
  static const signupGreen = Color(0xFF2B9B73);
  static const signupGreenSoft = Color(0xFFE2F3EC);
  static const signupGreenDark = Color(0xFF277D60);
  static const signupShowcaseStart = Color(0xFF20443B);
  static const signupShowcaseEnd = Color(0xFF162E2A);
  static const signupShowcaseKicker = Color(0xFF9DE0C6);
  static const signupSuccessBorder = Color(0xFFB9DFD0);
  static const signupSuccessBackground = Color(0xFFECF8F3);
  static const signupSuccessText = Color(0xFF215F4A);
  static const signupSuccessAction = Color(0xFF176448);
  static const recoverySuccessBorder = Color(0xFFCAE7DC);
  static const recoverySuccessBackground = Color(0xFFF1FAF6);
  static const recoverySuccessTitle = Color(0xFF236C53);
  static const recoverySuccessBody = Color(0xFF64776F);
}

import 'package:flutter/material.dart';

export 'app_radii.dart';
export 'app_text_sizes.dart';
export 'app_text_styles.dart';

/// Colors extracted from https://finora-web-six.vercel.app/login
/// (see `.login-page`, `.login-panel`, `.login-showcase` in the web CSS).
class AppColors {
  AppColors._();

  // Brand / login tokens
  static const loginInk = Color(0xFF102A43);
  static const loginMuted = Color(0xFF66788A);
  static const loginPrimary = Color(0xFF0868B2);
  static const loginPrimaryDark = Color(0xFF07568F);
  static const loginPrimarySoft = Color(0xFFEAF4FB);
  static const loginPrimaryBorder = Color(0xFFCFE3F2);

  // Page + card
  static const pageBackground = Color(0xFFF3F6F9);
  static const card = Colors.white;
  static const cardBorder = Color(0xFFE3EAF0);

  // Form
  static const fieldLabel = Color(0xFF42566A);
  static const fieldBackground = Color(0xFFFFFFFF);
  static const fieldBorder = Color(0xFFD9E3EB);
  static const fieldPlaceholder = Color(0xFF6E7E8F);

  // Showcase (right / bottom dark panel)
  static const showcaseStart = Color(0xFF0C3E66);
  static const showcaseEnd = Color(0xFF072F50);
  static const showcaseKicker = Color(0xFFB9DDF4);
  static const showcaseBody = Color(0x9EFFFFFF);

  // Overview / insight cards inside showcase
  static const overviewBadgeBackground = Color(0xFFEAF4FB);
  static const trackBackground = Color(0xFFE8EEF3);
  static const statBackground = Color(0xFFF6F8FA);
  static const statCaption = Color(0xFF5F6F7F);

  // States
  static const errorText = Color(0xFF9E3333);
  static const errorBackground = Color(0xFFFFF1F1);
  static const errorBorder = Color(0xFFF2C6C6);
  static const recoveryTitle = Color(0xFF0C3E66);
  static const recoveryBody = Color(0xFF5F6F7F);
  static const lockoutBorder = Color(0xFFEDC6B7);
  static const lockoutBackground = Color(0xFFFFF5F1);
  static const lockoutTitle = Color(0xFF873F2F);
  static const lockoutBody = Color(0xFF815C53);
  static const lockoutLink = Color(0xFF873F2F);

  // Mobile shell: cool gray canvas with crisp white card surfaces.
  static const shellBackground = pageBackground;
  static const balanceGradientStart = Color(0xFF0874C9);
  static const balanceGradientEnd = Color(0xFF07558F);
  static const balancePositive = Color(0xFFBFF5D2);
  static const balanceNegative = Color(0xFFFFD8D8);
  static const successInk = Color(0xFF047857);
  static const dangerInk = Color(0xFFBD3030);
  static const ink = Color(0xFF102A43);
  static const muted = Color(0xFF5F6F7F);
  static const line = Color(0xFFE5EBF0);
  static const primary = Color(0xFF0868B2);
  static const primarySoft = Color(0xFFEAF4FB);
  static const primaryStrong = Color(0xFF07558F);
  static const success = Color(0xFF10B981);
  static const successSoft = Color(0xFFE8F8F2);
  static const danger = Color(0xFFEF4444);
  static const dangerSoft = Color(0xFFFDECEC);
  static const warning = Color(0xFFF59E0B);
  static const warningSoft = Color(0xFFFFF2DD);
  static const warningInk = Color(0xFFB45309);
  static const info = Color(0xFF1583C9);
  static const infoSoft = Color(0xFFE7F3FA);
  static const avatarGradientStart = Color(0xFF1787CA);
  static const avatarGradientEnd = Color(0xFF07558F);
  static const logoAccent = Color(0xFF1167C4);
  static const logoGradientEnd = Color(0xFF1594D0);
  static const upgradeCardBackground = Color(0xFFF0F7FC);
  static const upgradeCardBorder = Color(0xFFD5E8F5);
  static const bodyText = Color(0xFF536779);

  // Neutral surfaces, borders and shadows (ink-tinted, no purple cast).
  static const surfaceSubtle = Color(0xFFF9FBFC);
  static const surfaceGradientStart = Color(0xFFF7FBFE);
  static const bottomBarBackground = Color(0xF7FFFFFF);
  static const successBorder = Color(0x3310B981);
  static const dangerBorder = Color(0x33EF4444);
  static const shadowSubtle = Color(0x0D102A43);
  static const shadowMedium = Color(0x18102A43);
  static const shadowStrong = Color(0x24102A43);
  static const primaryShadow = Color(0x260868B2);
  static const primaryGlow = Color(0x470868B2);
  static const primaryTint = Color(0x1A0868B2);

  // Text and dividers on the blue balance card.
  static const balanceSubtext = Color(0xFFD6ECFA);
  static const balanceHighlight = Color(0xFFFFE9A8);
  static const balanceDivider = Color(0x38FFFFFF);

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

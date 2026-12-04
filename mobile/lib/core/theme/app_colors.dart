import 'package:flutter/material.dart';

import '../design/cmms_colors.dart';

/// Transitional colour aliases bridged to [CmmsColors].
/// Removed in UX-6 once all screens consume [CmmsColors.of(context)] directly.
class AppColors {
  // Dark surface tokens
  static const Color darkNavy = Color(0xFF0B1220);
  static const Color slateCard = Color(0xFF131D2E);
  static const Color slateBorder = Color(0xFF23324A);
  static const Color slateLight = Color(0xFF334155);

  // Official Energya Cables Visual Identity Tokens
  static const Color energyaPrimaryBlue = Color(0xFF0C4595);
  static const Color energyaAccentOrange = Color(0xFFF04E37);
  static const Color energyaDeepNavy = Color(0xFF082957);
  static const Color energyaSecondaryDeepBlue = Color(0xFF093777);
  static const Color energyaLightBg = Color(0xFFF4F6FA);
  static const Color energyaLightSurface = Color(0xFFEBF0F7);
  static const Color energyaWhite = Color(0xFFFFFFFF);
  static const Color energyaTextPrimary = Color(0xFF0F172A);
  static const Color energyaTextMuted = Color(0xFF475569);
  static const Color energyaBorder = Color(0xFFD6DFEC);

  // Light Palette aliases
  static const Color lightBg = energyaLightBg;
  static const Color lightCard = energyaWhite;
  static const Color lightBorder = energyaBorder;
  static const Color lightTextPrimary = energyaTextPrimary;
  static const Color lightTextSecondary = energyaTextMuted;
  static const Color lightTextMuted = energyaTextMuted;

  // Accents
  static const Color electricBlue = Color(0xFF38BDF8);
  static const Color cyberCyan = Color(0xFF38BDF8);

  // Machine Status Colors
  static const Color runningEmerald = Color(0xFF0E7A46);
  static const Color idleAmber = Color(0xFFB45309);
  static const Color downProcessOrange = Color(0xFFF04E37);
  static const Color downMaintenanceRed = Color(0xFFDC2626);
  static const Color underRepairPurple = Color(0xFF6D28D9);
  static const Color subduedViolet = Color(0xFF6D28D9);

  // Text Colors (Dark Mode Defaults)
  static const Color textPrimary = Color(0xFFF1F5F9);
  static const Color textSecondary = Color(0xFF94A3B8);
  static const Color textMuted = Color(0xFF94A3B8);

  // Priority Colors
  static const Color priorityLow = Color(0xFF0369A1);
  static const Color priorityMedium = Color(0xFFB45309);
  static const Color priorityHigh = Color(0xFFF04E37);
  static const Color priorityCritical = Color(0xFFDC2626);
}

extension AppThemeContextExtension on BuildContext {
  bool get isDarkMode => Theme.of(this).brightness == Brightness.dark;
  bool get isLightMode => !isDarkMode;

  Color get scaffoldBg => CmmsColors.of(this).bg;
  Color get cardBg => CmmsColors.of(this).surface;
  Color get borderColor => CmmsColors.of(this).border;
  Color get textPrimaryColor => CmmsColors.of(this).ink;
  Color get textSecondaryColor => CmmsColors.of(this).inkMuted;
  Color get textMutedColor => CmmsColors.of(this).inkMuted;
  Color get brandPrimary => CmmsColors.of(this).brand;
  Color get brandAccent => CmmsColors.of(this).accent;
  Color get brandNavy => CmmsColors.of(this).brandStrong;
  Color get surfaceContainer => CmmsColors.of(this).surfaceAlt;
}

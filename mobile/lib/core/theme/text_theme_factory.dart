import 'package:flutter/material.dart';
import '../design/app_typography.dart';
import '../design/cmms_colors.dart';

class TextThemeFactory {
  static TextTheme buildTextTheme({
    required Brightness brightness,
    required Locale locale,
    required Color textColor,
  }) {
    final colors = brightness == Brightness.dark
        ? CmmsColors.dark
        : CmmsColors.light;
    return buildCmmsTextTheme(
      locale: locale,
      colors: colors.copyWith(ink: textColor),
    );
  }
}

import 'package:flutter/material.dart';
import 'cmms_colors.dart';

/// Resolves the bundled offline font family for [locale].
///
/// Uses `Cairo` for Arabic (`ar`) and `Inter` for English and all other locales.
String fontFamilyForLocale(Locale locale) =>
    locale.languageCode == 'ar' ? 'Cairo' : 'Inter';

/// Builds the Material 3 [TextTheme] using the 6 CMMS typography scales and
/// bundled offline fonts (no runtime Google Fonts HTTP fetches).
TextTheme buildCmmsTextTheme({
  required Locale locale,
  required CmmsColors colors,
}) {
  final family = fontFamilyForLocale(locale);
  TextStyle style(
    double size,
    FontWeight weight, {
    double? height,
    Color? color,
  }) {
    return TextStyle(
      fontFamily: family,
      fontSize: size,
      fontWeight: weight,
      height: height,
      color: color ?? colors.ink,
    );
  }

  final display = style(28, FontWeight.w700, height: 1.25);
  final title = style(20, FontWeight.w700, height: 1.3);
  final heading = style(16, FontWeight.w700, height: 1.35);
  final body = style(15, FontWeight.w400, height: 1.45);
  final label = style(13, FontWeight.w600, height: 1.3);
  final caption = style(12, FontWeight.w500, height: 1.35, color: colors.inkMuted);

  return TextTheme(
    displayLarge: display,
    displayMedium: display,
    displaySmall: display,
    headlineLarge: title,
    headlineMedium: title,
    headlineSmall: title,
    titleLarge: title,
    titleMedium: heading,
    titleSmall: label,
    bodyLarge: body,
    bodyMedium: body,
    bodySmall: caption,
    labelLarge: label,
    labelMedium: label,
    labelSmall: caption,
  );
}

/// Six semantic typography accessors used across the redesigned UI.
abstract final class AppText {
  static TextStyle display(BuildContext context, {Color? color}) =>
      Theme.of(context).textTheme.displaySmall!.copyWith(
        color: color ?? CmmsColors.of(context).ink,
      );

  static TextStyle title(BuildContext context, {Color? color}) =>
      Theme.of(context).textTheme.titleLarge!.copyWith(
        color: color ?? CmmsColors.of(context).ink,
      );

  static TextStyle heading(BuildContext context, {Color? color}) =>
      Theme.of(context).textTheme.titleMedium!.copyWith(
        color: color ?? CmmsColors.of(context).ink,
      );

  static TextStyle body(BuildContext context, {Color? color}) =>
      Theme.of(context).textTheme.bodyMedium!.copyWith(
        color: color ?? CmmsColors.of(context).ink,
      );

  static TextStyle label(BuildContext context, {Color? color}) =>
      Theme.of(context).textTheme.labelLarge!.copyWith(
        color: color ?? CmmsColors.of(context).ink,
      );

  static TextStyle caption(BuildContext context, {Color? color}) =>
      Theme.of(context).textTheme.bodySmall!.copyWith(
        color: color ?? CmmsColors.of(context).inkMuted,
      );
}

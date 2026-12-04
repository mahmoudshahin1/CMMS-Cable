import 'package:flutter/material.dart';
import '../design/app_typography.dart';
import '../design/cmms_colors.dart';
import '../design/tokens.dart';

/// Unified Material 3 theme builder for CMMS-Cable.
///
/// Both light (default) and dark brightnesses are generated from the same
/// [CmmsColors] tokens and bundled [buildCmmsTextTheme] typography.
class AppTheme {
  static ThemeData build(
    Brightness brightness, [
    Locale locale = const Locale('ar'),
  ]) {
    final isDark = brightness == Brightness.dark;
    final colors = isDark ? CmmsColors.dark : CmmsColors.light;
    final colorScheme = colors.toColorScheme(brightness);
    final textTheme = buildCmmsTextTheme(locale: locale, colors: colors);
    final buttonTextStyle = textTheme.labelLarge!.copyWith(
      inherit: false,
      fontSize: 15,
      fontWeight: FontWeight.w700,
    );

    OutlineInputBorder border(Color color, {double width = 1}) =>
        OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colors.bg,
      canvasColor: colors.surface,
      dividerColor: colors.border,
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[colors],
      appBarTheme: AppBarTheme(
        backgroundColor: colors.brandStrong,
        foregroundColor: Colors.white,
        elevation: AppElevation.none,
        scrolledUnderElevation: AppElevation.none,
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge!.copyWith(color: Colors.white),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      cardTheme: CardThemeData(
        color: colors.surface,
        elevation: AppElevation.none,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.lgAll,
          side: BorderSide(color: colors.border, width: 1),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.brand,
          foregroundColor: colors.onBrand,
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg,
            vertical: AppSpace.sm,
          ),
          elevation: AppElevation.none,
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
          textStyle: buttonTextStyle,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.brand,
          foregroundColor: colors.onBrand,
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg,
            vertical: AppSpace.sm,
          ),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
          textStyle: buttonTextStyle,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.ink,
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg,
            vertical: AppSpace.sm,
          ),
          side: BorderSide(color: colors.border, width: 1.2),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
          textStyle: buttonTextStyle,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.brand,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: AppSpace.sm,
          ),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
          textStyle: buttonTextStyle,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceAlt,
        isDense: false,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpace.md,
          vertical: 14,
        ),
        labelStyle: textTheme.labelLarge!.copyWith(color: colors.inkMuted),
        hintStyle: textTheme.bodyMedium!.copyWith(
          color: colors.inkMuted.withValues(alpha: 0.75),
        ),
        helperStyle: textTheme.bodySmall!.copyWith(color: colors.inkMuted),
        errorStyle: textTheme.bodySmall!.copyWith(color: colors.danger),
        border: border(colors.border),
        enabledBorder: border(colors.border),
        focusedBorder: border(colors.brand, width: 1.6),
        errorBorder: border(colors.danger, width: 1.4),
        focusedErrorBorder: border(colors.danger, width: 1.8),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.surfaceAlt,
        selectedColor: colors.brand.withValues(alpha: isDark ? 0.24 : 0.14),
        labelStyle: textTheme.labelLarge!,
        secondaryLabelStyle: textTheme.labelLarge!.copyWith(color: colors.brand),
        side: BorderSide(color: colors.border),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.pillAll),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm,
          vertical: AppSpace.xs,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: AppElevation.raised,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: AppElevation.raised,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.lgAll,
          side: BorderSide(color: colors.border),
        ),
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark ? colors.surfaceAlt : colors.brandStrong,
        contentTextStyle: textTheme.bodyMedium!.copyWith(color: Colors.white),
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: colors.inkMuted,
        textColor: colors.ink,
        minVerticalPadding: AppSpace.sm,
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: colors.brand.withValues(alpha: isDark ? 0.22 : 0.14),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return textTheme.bodySmall!.copyWith(
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? colors.brand : colors.inkMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: AppIconSize.lg,
            color: selected ? colors.brand : colors.inkMuted,
          );
        }),
      ),
      dividerTheme: DividerThemeData(
        color: colors.border,
        thickness: 1,
        space: 1,
      ),
    );
  }

  /// Compatibility aliases retained for callers and tests.
  static ThemeData getLightTheme({
    Locale locale = const Locale('ar'),
    Color? primaryColor,
    Color? secondaryColor,
  }) => build(Brightness.light, locale);

  static ThemeData getDarkTheme({
    Locale locale = const Locale('ar'),
    Color? primaryColor,
    Color? secondaryColor,
  }) => build(Brightness.dark, locale);

  static ThemeData get industrialDarkTheme => build(Brightness.dark);
  static ThemeData get industrialLightTheme => build(Brightness.light);
}

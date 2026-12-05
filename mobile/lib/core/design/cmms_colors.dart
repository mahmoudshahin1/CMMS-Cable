import 'package:flutter/material.dart';
import 'cmms_colors.dart';

/// Semantic colour tokens for CMMS-Cable (single Energya brand palette).
///
/// Light mode is the default; dark mode shares the exact same semantic roles.
/// All ink/background pairs meet WCAG AA (>= 4.5:1) and status colours on
/// surface meet >= 3:1 contrast.
@immutable
class CmmsColors extends ThemeExtension<CmmsColors> {
  final Color bg;
  final Color surface;
  final Color surfaceAlt;
  final Color border;
  final Color ink;
  final Color inkMuted;
  final Color brand;
  final Color brandStrong;
  final Color accent;
  final Color info;
  final Color success;
  final Color warning;
  final Color danger;
  final Color onBrand;

  const CmmsColors({
    required this.bg,
    required this.surface,
    required this.surfaceAlt,
    required this.border,
    required this.ink,
    required this.inkMuted,
    required this.brand,
    required this.brandStrong,
    required this.accent,
    required this.info,
    required this.success,
    required this.warning,
    required this.danger,
    required this.onBrand,
  });

  /// Calm industrial light surface palette (default).
  static const CmmsColors light = CmmsColors(
    bg: Color(0xFFF3F6FA),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEAF0F7),
    border: Color(0xFFD5DFEC),
    ink: Color(0xFF0B1F3A),
    inkMuted: Color(0xFF4B5E78),
    brand: Color(0xFF0C4595), // Energya brand blue
    brandStrong: Color(0xFF082957), // Energya navy
    accent: Color(0xFFD63B25), // High-contrast Energya orange-red (>= 4.5:1 on white)
    info: Color(0xFF026AA2), // Sky-blue darkened for >= 4.5:1 on white
    success: Color(0xFF157A46), // Emerald >= 4.5:1 on white
    warning: Color(0xFFB45309), // Amber >= 4.5:1 on white
    danger: Color(0xFFC81E1E), // Red >= 4.5:1 on white
    onBrand: Color(0xFFFFFFFF),
  );

  /// Real dark palette built from the same Energya semantic roles.
  static const CmmsColors dark = CmmsColors(
    bg: Color(0xFF091426),
    surface: Color(0xFF102038),
    surfaceAlt: Color(0xFF172C4A),
    border: Color(0xFF274066),
    ink: Color(0xFFF2F6FC),
    inkMuted: Color(0xFFA7B8D0),
    brand: Color(0xFF38BDF8), // Energya sky on dark surfaces
    brandStrong: Color(0xFF0C4595), // Header navy/blue band
    accent: Color(0xFFF3634D), // Energya orange readable on dark
    info: Color(0xFF38BDF8),
    success: Color(0xFF34D399),
    warning: Color(0xFFFBBF24),
    danger: Color(0xFFF87171),
    onBrand: Color(0xFF071529),
  );

  /// Looks up [CmmsColors] from [Theme.of(context)], falling back to light/dark
  /// based on theme brightness.
  static CmmsColors of(BuildContext context) {
    final ext = Theme.of(context).extension<CmmsColors>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  /// Builds a Material 3 [ColorScheme] derived directly from these tokens.
  ColorScheme toColorScheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return ColorScheme(
      brightness: brightness,
      primary: brand,
      onPrimary: onBrand,
      primaryContainer: isDark ? const Color(0xFF133666) : const Color(0xFFDCE9FA),
      onPrimaryContainer: isDark ? ink : brandStrong,
      secondary: accent,
      onSecondary: Colors.white,
      secondaryContainer: isDark ? const Color(0xFF4A1D17) : const Color(0xFFFEE5E1),
      onSecondaryContainer: isDark ? const Color(0xFFFFCFC8) : const Color(0xFF7A1E10),
      tertiary: info,
      onTertiary: isDark ? const Color(0xFF071529) : Colors.white,
      error: danger,
      onError: isDark ? const Color(0xFF2D0A0A) : Colors.white,
      errorContainer: isDark ? const Color(0xFF4C1414) : const Color(0xFFFDE8E8),
      onErrorContainer: isDark ? const Color(0xFFFECACA) : const Color(0xFF7F1D1D),
      surface: surface,
      onSurface: ink,
      surfaceContainerLowest: isDark ? const Color(0xFF060E1B) : Colors.white,
      surfaceContainerLow: bg,
      surfaceContainer: surface,
      surfaceContainerHigh: surfaceAlt,
      surfaceContainerHighest: isDark ? const Color(0xFF1F385C) : const Color(0xFFDFE7F2),
      onSurfaceVariant: inkMuted,
      outline: border,
      outlineVariant: border.withValues(alpha: 0.6),
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: isDark ? light.surface : dark.surface,
      onInverseSurface: isDark ? light.ink : dark.ink,
      inversePrimary: isDark ? light.brand : dark.brand,
    );
  }

  @override
  CmmsColors copyWith({
    Color? bg,
    Color? surface,
    Color? surfaceAlt,
    Color? border,
    Color? ink,
    Color? inkMuted,
    Color? brand,
    Color? brandStrong,
    Color? accent,
    Color? info,
    Color? success,
    Color? warning,
    Color? danger,
    Color? onBrand,
  }) {
    return CmmsColors(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      border: border ?? this.border,
      ink: ink ?? this.ink,
      inkMuted: inkMuted ?? this.inkMuted,
      brand: brand ?? this.brand,
      brandStrong: brandStrong ?? this.brandStrong,
      accent: accent ?? this.accent,
      info: info ?? this.info,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      onBrand: onBrand ?? this.onBrand,
    );
  }

  @override
  CmmsColors lerp(ThemeExtension<CmmsColors>? other, double t) {
    if (other is! CmmsColors) return this;
    return CmmsColors(
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceAlt: Color.lerp(surfaceAlt, other.surfaceAlt, t)!,
      border: Color.lerp(border, other.border, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      brand: Color.lerp(brand, other.brand, t)!,
      brandStrong: Color.lerp(brandStrong, other.brandStrong, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      info: Color.lerp(info, other.info, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      onBrand: Color.lerp(onBrand, other.onBrand, t)!,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CmmsColors &&
        other.bg == bg &&
        other.surface == surface &&
        other.surfaceAlt == surfaceAlt &&
        other.border == border &&
        other.ink == ink &&
        other.inkMuted == inkMuted &&
        other.brand == brand &&
        other.brandStrong == brandStrong &&
        other.accent == accent &&
        other.info == info &&
        other.success == success &&
        other.warning == warning &&
        other.danger == danger &&
        other.onBrand == onBrand;
  }

  @override
  int get hashCode => Object.hash(
    bg,
    surface,
    surfaceAlt,
    border,
    ink,
    inkMuted,
    brand,
    brandStrong,
    accent,
    info,
    success,
    warning,
    danger,
    onBrand,
  );
}

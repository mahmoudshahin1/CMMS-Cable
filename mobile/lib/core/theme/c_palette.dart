import 'package:flutter/material.dart';

import '../design/tokens.dart';

/// Transitional alias bridging legacy Concept C tokens to `CmmsColors.light`.
/// Still referenced by ~39 files (mostly status colours); kept as a bridge and
/// listed as remaining debt in docs/mobile-ux/report.md. New code must use
/// `CmmsColors.of(context)` / `status_styles.dart` instead.
class CPalette {
  CPalette._();

  static const Color sky = Color(0xFF38BDF8);
  static const Color blue = Color(0xFF0C4595);
  static const Color navy = Color(0xFF082957);
  static const Color bg = Color(0xFFF4F6FA);
  static const Color surface = Color(0xFFEBF0F7);
  static const Color textPrimary = Color(0xFF0F172A);
  static const Color textMuted = Color(0xFF475569);

  // Status / priority colors aligned with CmmsColors.light.
  static const Color critical = Color(0xFFDC2626);
  static const Color high = Color(0xFFF04E37);
  static const Color assigned = Color(0xFFB45309);
  static const Color medium = Color(0xFF0369A1);
  static const Color done = Color(0xFF0E7A46);
  static const Color fixing = Color(0xFF6D28D9);

  /// Header gradient (navy → brand blue).
  static const LinearGradient headerGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [navy, blue],
  );

  /// Primary pill-button gradient.
  static const LinearGradient buttonGradient = LinearGradient(
    colors: [blue, navy],
  );

  /// Large rounded bottom corners for header blocks.
  static const BorderRadius headerRadius = BorderRadius.vertical(
    bottom: Radius.circular(AppRadius.xl),
  );

  /// White content cards.
  static const BorderRadius cardRadius = AppRadius.lgAll;
  static const List<BoxShadow> cardShadow = [
    BoxShadow(
      color: Color(0x10082957),
      blurRadius: 12,
      offset: Offset(0, 4),
    ),
  ];
}

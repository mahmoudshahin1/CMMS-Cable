import 'package:flutter/material.dart';

/// Concept C "Modern Sky" (سماوي عصري) design tokens.
/// Approved redesign direction: light background, sky→brand-blue gradient
/// headers with large rounded bottom corners, white cards with soft blue
/// shadows, and pill-shaped gradient primary buttons.
class CPalette {
  CPalette._();

  static const Color sky = Color(0xFF38BDF8);
  static const Color blue = Color(0xFF0C4595);
  static const Color navy = Color(0xFF082957);
  static const Color bg = Color(0xFFF2F5FA);
  static const Color surface = Color(0xFFE1E8F2);
  static const Color textPrimary = Color(0xFF212529);
  static const Color textMuted = Color(0xFF6C757D);

  // Status / priority colors (aligned with AppColors semantics).
  static const Color critical = Color(0xFFEF4444);
  static const Color high = Color(0xFFF97316);
  static const Color assigned = Color(0xFFF59E0B);
  static const Color medium = Color(0xFF3B82F6);
  static const Color done = Color(0xFF10B981);
  static const Color fixing = Color(0xFF8B5CF6);

  /// Header gradient (sky → brand blue).
  static const LinearGradient headerGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [sky, blue],
  );

  /// Primary pill-button gradient.
  static const LinearGradient buttonGradient = LinearGradient(
    colors: [sky, blue],
  );

  /// Large rounded bottom corners for header blocks.
  static const BorderRadius headerRadius = BorderRadius.vertical(
    bottom: Radius.circular(28),
  );

  /// White content cards.
  static const BorderRadius cardRadius = BorderRadius.all(Radius.circular(16));
  static const List<BoxShadow> cardShadow = [
    BoxShadow(
      color: Color(0x120C4595),
      blurRadius: 16,
      offset: Offset(0, 6),
    ),
  ];
}

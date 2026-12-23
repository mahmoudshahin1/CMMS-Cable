import 'package:flutter/material.dart';

import '../cmms_colors.dart';

/// What every card sits on: a plain sheet lifted a little off the page. In the
/// dark a shadow does not show, so a thin line takes its place.
///
/// With a [tint] the whole sheet takes a state's colour, light enough to read on.
BoxDecoration appSurface(BuildContext context, {double radius = 16, Color? color, Color? outline, Color? tint}) {
  final colors = CmmsColors.of(context);
  final dark = Theme.of(context).brightness == Brightness.dark;
  // A dark state colour turns grey when thinned: its bright cousin stays itself.
  final wash = tint == null ? null : HSLColor.fromColor(tint).withSaturation(0.75).withLightness(0.5).toColor();
  return BoxDecoration(
    color: wash != null ? Color.lerp(colors.surface, wash, dark ? 0.18 : 0.16) : color ?? colors.surface,
    borderRadius: BorderRadius.circular(radius),
    border: outline != null
        ? Border.all(color: outline, width: 1.4)
        : tint != null
        ? Border.all(color: tint.withValues(alpha: 0.35))
        : dark
            ? Border.all(color: colors.border)
            : null,
    boxShadow: dark
        ? null
        : const [
            BoxShadow(color: Color(0x0F0B2A5B), blurRadius: 2, offset: Offset(0, 1)),
            BoxShadow(color: Color(0x170B2A5B), blurRadius: 14, spreadRadius: -4, offset: Offset(0, 5)),
          ],
  );
}

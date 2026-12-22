import 'package:flutter/material.dart';

import '../cmms_colors.dart';

/// What every card sits on: a plain sheet lifted a little off the page. In the
/// dark a shadow does not show, so a thin line takes its place.
BoxDecoration appSurface(BuildContext context, {double radius = 16, Color? color, Color? outline}) {
  final colors = CmmsColors.of(context);
  final dark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    color: color ?? colors.surface,
    borderRadius: BorderRadius.circular(radius),
    border: outline != null
        ? Border.all(color: outline, width: 1.4)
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

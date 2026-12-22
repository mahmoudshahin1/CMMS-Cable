import 'package:flutter/material.dart';

import '../cmms_colors.dart';

/// A code the way it is riveted on the machine itself: a small dark plate.
class CodePlate extends StatelessWidget {
  final String code;
  final Color? color;
  const CodePlate(this.code, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = color ?? (dark ? CmmsColors.of(context).surfaceAlt : const Color(0xFF0B2A5B));
    const rivet = SizedBox.square(
      dimension: 2.5,
      child: DecoratedBox(decoration: BoxDecoration(color: Color(0x8CFFFFFF), shape: BoxShape.circle)),
    );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          rivet,
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              code,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11.5,
                height: 1.35,
                letterSpacing: 0.4,
                fontWeight: FontWeight.w800,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 4),
          rivet,
        ]),
      ),
    );
  }
}

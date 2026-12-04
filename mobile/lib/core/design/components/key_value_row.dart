import 'package:flutter/material.dart';

import '../../utils/bidi_text.dart';
import '../app_typography.dart';
import '../cmms_colors.dart';
import '../tokens.dart';

/// Structured label/value metadata row for detail screens and sheets.
///
/// Automatically switches from an inline row to a stacked layout whenever
/// [label] + [value] would squeeze the value below ~45% of the row width
/// (e.g., at 360 dp with textScale 1.3). Any [trailing] secondary widget
/// (such as a failure or part code) is placed beneath [value] so it never
/// squeezes the primary value text.
class KeyValueRow extends StatelessWidget {
  final String label;
  final String value;
  final IconData? icon;
  final Color? valueColor;
  final Widget? trailing;
  final bool showDivider;

  const KeyValueRow({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.valueColor,
    this.trailing,
    this.showDivider = false,
  });

  double _measureSingleLineWidth(
    BuildContext context,
    String text,
    TextStyle style,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: textDirectionFor(text),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    return painter.width;
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final labelStyle = AppText.label(context).copyWith(color: colors.inkMuted);
    final valueStyle = AppText.body(context).copyWith(
      color: valueColor ?? colors.ink,
      fontWeight: FontWeight.w600,
    );
    final valueDir = textDirectionFor(value);

    final maxWidth = (MediaQuery.sizeOf(context).width - AppSpace.md * 4)
        .clamp(160.0, double.infinity);
    final iconReserve = icon != null ? (AppIconSize.sm + AppSpace.sm) : 0.0;
    final availWidth = (maxWidth - iconReserve).clamp(80.0, double.infinity);

    final labelWidth = _measureSingleLineWidth(context, label, labelStyle);
    final valueWidth = _measureSingleLineWidth(context, value, valueStyle);

    // Switch to stacked layout when label + value cannot comfortably share
    // one line while keeping the value column >= 50% of the row.
    final useStacked =
        labelWidth > availWidth * 0.44 ||
        (labelWidth + AppSpace.sm + valueWidth) > availWidth;

    final Widget row;
    if (useStacked) {
      row = Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.xs + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: AppIconSize.sm, color: colors.inkMuted),
                  const SizedBox(width: AppSpace.sm),
                ],
                Expanded(
                  child: Text(label, style: labelStyle),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              value,
              textDirection: valueDir,
              style: valueStyle,
            ),
            if (trailing != null) ...[
              const SizedBox(height: 2),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: trailing!,
              ),
            ],
          ],
        ),
      );
    } else {
      row = Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.xs + 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (icon != null) ...[
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  icon,
                  size: AppIconSize.sm,
                  color: colors.inkMuted,
                ),
              ),
              const SizedBox(width: AppSpace.sm),
            ],
            Expanded(
              flex: 2,
              child: Text(label, style: labelStyle),
            ),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    value,
                    textAlign: TextAlign.end,
                    textDirection: valueDir,
                    style: valueStyle,
                  ),
                  if (trailing != null) ...[
                    const SizedBox(height: 2),
                    trailing!,
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Semantics(
      label: '$label: $value',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row,
          if (showDivider) Divider(height: 1, color: colors.border),
        ],
      ),
    );
  }
}

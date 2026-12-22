import 'package:flutter/material.dart';

import '../../../../core/design/app_typography.dart';
import '../../domain/models/machine_report.dart';

/// The three ways a machine spends its time. Checked for colour-blind readers
/// on the light and the dark surface; always shown with a legend or text.
class ReportColors {
  final Color running;
  final Color breakdown;
  final Color other;
  const ReportColors._(this.running, this.breakdown, this.other);

  static const _light = ReportColors._(Color(0xFF1D63C4), Color(0xFFF04E37), Color(0xFF64748B));
  static const _dark = ReportColors._(Color(0xFF3B82F6), Color(0xFFF36A55), Color(0xFF94A3B8));

  static ReportColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? _dark : _light;
}

/// One bar for one stretch of time: running, breakdown and other stops, with a
/// 2px gap between the parts. The tall form prints the share inside wide parts.
class HoursBar extends StatelessWidget {
  final HoursSplit split;
  final bool tall;
  const HoursBar({super.key, required this.split, this.tall = false});

  @override
  Widget build(BuildContext context) {
    final colors = ReportColors.of(context);
    final parts = [
      (hours: split.running, color: colors.running, ink: Colors.white),
      (hours: split.breakdown, color: colors.breakdown, ink: Colors.white),
      (hours: split.other, color: colors.other, ink: const Color(0xFF3B2300)),
    ].where((p) => p.hours >= 0.05).toList();
    if (parts.isEmpty) return const SizedBox.shrink();

    final row = SizedBox(
      height: tall ? 26 : 7,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < parts.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            Expanded(
              // A tiny part keeps a visible sliver.
              flex: (parts[i].hours / split.total * 1000).round().clamp(8, 1000),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: parts[i].color,
                  borderRadius: BorderRadius.circular(tall ? 4 : 3),
                ),
                child: tall && parts[i].hours / split.total >= 0.16
                    ? Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(start: 8),
                          child: Text(
                            // Running never reads 100% while anything was stopped, as in the headline.
                            '${i == 0 && split.running >= 0.05 ? split.runningPercent : (parts[i].hours / split.total * 100).round()}%',
                            maxLines: 1,
                            style: AppText.label(context, color: parts[i].ink),
                          ),
                        ),
                      )
                    : null,
              ),
            ),
          ],
        ],
      ),
    );
    if (MediaQuery.disableAnimationsOf(context)) return row;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 550),
      curve: Curves.easeOutCubic,
      child: row,
      builder: (_, t, child) => ClipRect(
        child: Align(alignment: AlignmentDirectional.centerStart, widthFactor: t, child: child),
      ),
    );
  }
}

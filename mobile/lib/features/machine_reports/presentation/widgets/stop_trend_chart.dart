import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/block_bar.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../domain/models/machine_report.dart';
import '../report_format.dart';
import 'hours_bar.dart';
import 'report_widgets.dart';

/// Stopped hours per day as solid stacked columns. Touching a day shows its
/// numbers in the line above the chart, where the legend is otherwise.
class StopTrendChart extends StatefulWidget {
  final List<StopDay> days;
  const StopTrendChart({super.key, required this.days});

  @override
  State<StopTrendChart> createState() => _StopTrendChartState();
}

class _StopTrendChartState extends State<StopTrendChart> {
  static const double _height = 120;
  int? _selected;

  @override
  void didUpdateWidget(StopTrendChart old) {
    super.didUpdateWidget(old);
    if (old.days != widget.days) _selected = null;
  }

  void _pick(double dx, double width) {
    final count = widget.days.length;
    var i = (dx / width * count).floor().clamp(0, count - 1);
    if (Directionality.of(context) == TextDirection.rtl) i = count - 1 - i;
    if (i != _selected) setState(() => _selected = i);
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final tones = ReportColors.of(context);
    final isAr = context.isArabic;
    final days = widget.days;
    final peak = days.fold<double>(0, (m, d) => math.max(m, d.total));
    // "262 hours in a day" says little; "11 machines stopped all day" says it at once.
    final machines = (peak / 24).round();
    final peakText = machines > 0
        ? (isAr ? 'أعلى يوم كأن $machines ماكينة واقفة 24 ساعة' : 'Peak: like $machines machines stopped all day')
        : (isAr ? 'أعلى يوم ${context.reportNumber(peak)} س' : 'Peak day ${context.reportNumber(peak)} h');
    final muted = AppText.caption(context, color: colors.inkMuted);
    final picked = _selected == null ? null : days[_selected!];
    final unit = isAr ? 'س' : 'h';

    Widget legend(Color c, String label, double? hours) => Row(mainAxisSize: MainAxisSize.min, children: [
          LegendDot(c),
          const SizedBox(width: 5),
          Text(hours == null ? label : '$label ${context.reportNumber(hours)} $unit', style: muted),
        ]);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: AppSpace.sm, runSpacing: 2, children: [
        if (picked != null) Text(context.dayName(picked.day), style: AppText.caption(context, color: colors.ink)),
        legend(tones.breakdown, isAr ? 'أعطال' : 'Breakdowns', picked?.breakdown),
        legend(tones.other, isAr ? 'توقف داخلي' : 'Internal stops', picked?.other),
      ]),
      const SizedBox(height: AppSpace.xs),
      LayoutBuilder(builder: (context, box) {
        final gap = days.length > 45 ? 1.0 : 2.0;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _pick(d.localPosition.dx, box.maxWidth),
          onHorizontalDragUpdate: (d) => _pick(d.localPosition.dx, box.maxWidth),
          child: Container(
            height: _height,
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: colors.border.withValues(alpha: 0.6)),
                bottom: BorderSide(color: colors.border),
              ),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 0; i < days.length; i++)
                Expanded(
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 22),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: gap / 2),
                        child: Opacity(
                          opacity: _selected == null || _selected == i ? 1 : 0.4,
                          child: _Column(day: days[i], peak: peak, height: _height - 10, tones: tones),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        );
      }),
      const SizedBox(height: AppSpace.xxs),
      Row(children: [
        Text(context.dayName(days.first.day), style: muted),
        Expanded(
          child: Text(
            peakText,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: muted,
          ),
        ),
        Text(context.dayName(days.last.day), style: muted),
      ]),
    ]);
  }
}

class _Column extends StatelessWidget {
  final StopDay day;
  final double peak;
  final double height;
  final ReportColors tones;
  const _Column({required this.day, required this.peak, required this.height, required this.tones});

  @override
  Widget build(BuildContext context) {
    if (peak <= 0 || day.total <= 0) return const SizedBox(width: double.infinity);
    double tall(double hours) => math.max(hours / peak * height, 1.5);
    final column = LayoutBuilder(builder: (context, box) {
      final depth = math.min(5.0, box.maxWidth * 0.35);
      return Padding(
        padding: EdgeInsets.only(right: depth),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (day.other > 0) BlockColumn(height: tall(day.other), depth: depth, color: tones.other),
          if (day.breakdown > 0)
            BlockColumn(height: tall(day.breakdown), depth: depth, color: tones.breakdown, lid: day.other <= 0),
        ]),
      );
    });
    if (MediaQuery.disableAnimationsOf(context)) return column;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeOutCubic,
      child: column,
      builder: (_, t, child) =>
          Transform.scale(scaleY: t, alignment: Alignment.bottomCenter, child: child),
    );
  }
}

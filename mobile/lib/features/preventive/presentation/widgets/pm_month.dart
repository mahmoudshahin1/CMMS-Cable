import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../domain/preventive_models.dart';
import 'pm_line_row.dart';

/// The month, with a coloured count on each day that has something. Pressing a
/// day lists its machines under the calendar.
class PmMonth extends StatefulWidget {
  final PmBoard board;
  final List<PmLine> lines;
  final ValueChanged<PmLine> onOpen;
  const PmMonth({super.key, required this.board, required this.lines, required this.onOpen});

  @override
  State<PmMonth> createState() => _PmMonthState();
}

class _PmMonthState extends State<PmMonth> {
  late DateTime _month = DateTime.utc(widget.board.today.year, widget.board.today.month);
  late DateTime _day = widget.board.today;

  void _go(int step) => setState(() {
        _month = DateTime.utc(_month.year, _month.month + step);
        final today = widget.board.today;
        _day = today.year == _month.year && today.month == _month.month ? today : _month;
      });

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final colors = CmmsColors.of(context);
    // Weeks start on Saturday.
    final first = _month.subtract(Duration(days: (_month.weekday + 1) % 7));
    final next = DateTime.utc(_month.year, _month.month + 1);
    final weeks = (next.difference(first).inDays / 7).ceil();
    final last = first.add(Duration(days: weeks * 7 - 1));
    final byDay = <DateTime, Map<PmMarkKind, List<PmLine>>>{};
    for (final l in widget.lines) {
      for (final m in pmMarks(l, widget.board.plans[l.planId], widget.board.today, first, last)) {
        ((byDay[m.day] ??= {})[m.kind] ??= []).add(l);
      }
    }
    final chosen = byDay[_day] ?? const <PmMarkKind, List<PmLine>>{};
    final locale = isAr ? 'ar' : 'en';

    Widget cell(DateTime day) {
      final marks = byDay[day] ?? const <PmMarkKind, List<PmLine>>{};
      final selected = day == _day;
      final inMonth = day.month == _month.month;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          label: DateFormat.MMMMd(locale).format(day),
          child: InkWell(
            key: Key('pm_day_${day.toIso8601String().substring(0, 10)}'),
            borderRadius: AppRadius.smAll,
            onTap: () => setState(() => _day = day),
            child: Container(
              height: 56,
              margin: const EdgeInsets.all(1),
              decoration: BoxDecoration(
                color: selected ? colors.brand.withValues(alpha: 0.12) : null,
                borderRadius: AppRadius.smAll,
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(
                  '${day.day}',
                  style: AppText.label(context, color: inMonth ? colors.ink : colors.inkMuted.withValues(alpha: 0.5)).copyWith(
                    fontWeight: day == widget.board.today ? FontWeight.w900 : FontWeight.w600,
                    decoration: day == widget.board.today ? TextDecoration.underline : null,
                  ),
                ),
                const SizedBox(height: 3),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  for (final kind in PmMarkKind.values.where(marks.containsKey).take(2))
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(color: pmColor(context, kind), borderRadius: BorderRadius.circular(5)),
                      child: Text(
                        '${marks[kind]!.length}',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          color: kind == PmMarkKind.expected ? colors.ink : Colors.white,
                        ),
                      ),
                    ),
                ]),
              ]),
            ),
          ),
        ),
      );
    }

    return ListView(padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.xs, AppSpace.sm, AppSpace.xl), children: [
      AppCard(
        padding: const EdgeInsets.all(AppSpace.xs),
        child: Column(children: [
          Row(children: [
            IconButton(tooltip: isAr ? 'الشهر اللي فات' : 'Previous month', onPressed: () => _go(-1), icon: const Icon(Icons.chevron_left_rounded)),
            Expanded(
              child: Text(DateFormat.yMMMM(locale).format(_month), textAlign: TextAlign.center, style: AppText.heading(context)),
            ),
            IconButton(tooltip: isAr ? 'الشهر الجاي' : 'Next month', onPressed: () => _go(1), icon: const Icon(Icons.chevron_right_rounded)),
          ]),
          Row(children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Text(
                  DateFormat.E(locale).format(first.add(Duration(days: i))),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: AppText.caption(context, color: colors.inkMuted),
                ),
              ),
          ]),
          for (var w = 0; w < weeks; w++) Row(children: [for (var d = 0; d < 7; d++) cell(first.add(Duration(days: w * 7 + d)))]),
          const SizedBox(height: AppSpace.xxs),
          const PmLegend(),
        ]),
      ),
      const SizedBox(height: AppSpace.sm),
      Text(DateFormat.MMMMEEEEd(locale).format(_day), style: AppText.heading(context)),
      const SizedBox(height: AppSpace.xs),
      if (chosen.isEmpty)
        Text(isAr ? 'مفيش صيانة في اليوم ده.' : 'Nothing on this day.', style: AppText.body(context, color: colors.inkMuted)),
      for (final kind in PmMarkKind.values)
        for (final l in chosen[kind] ?? const <PmLine>[])
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.xs),
            child: PmLineRow(board: widget.board, line: l, onTap: () => widget.onOpen(l)),
          ),
    ]);
  }
}

class PmLegend extends StatelessWidget {
  const PmLegend({super.key});

  @override
  Widget build(BuildContext context) => Wrap(spacing: AppSpace.sm, runSpacing: AppSpace.xxs, alignment: WrapAlignment.center, children: [
        for (final kind in PmMarkKind.values)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 14, height: 9, decoration: BoxDecoration(color: pmColor(context, kind), borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 4),
            Text(pmKindLabel(kind, context.isArabic), style: AppText.caption(context)),
          ]),
      ]);
}

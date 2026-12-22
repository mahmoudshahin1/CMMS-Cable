import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../domain/preventive_models.dart';
import 'pm_line_row.dart';
import 'pm_month.dart';

/// The Gantt chart: machines down the side, days across. A bar runs from the day
/// its order opens to the day it is due; a late one keeps growing until today.
class PmTimeline extends StatefulWidget {
  final PmBoard board;
  final List<PmLine> lines;
  final ValueChanged<PmLine> onOpen;
  const PmTimeline({super.key, required this.board, required this.lines, required this.onOpen});

  @override
  State<PmTimeline> createState() => _PmTimelineState();
}

class _PmTimelineState extends State<PmTimeline> {
  static const _past = 7, _days = 98, _px = 13.0, _side = 92.0, _lane = 24.0;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final colors = CmmsColors.of(context);
    final board = widget.board;
    final from = board.today.subtract(const Duration(days: _past));
    final to = from.add(const Duration(days: _days - 1));
    double at(DateTime day) => day.difference(from).inDays * _px;

    final machines = <String, List<PmLine>>{};
    for (final l in widget.lines) {
      if (board.plans[l.planId]?.hasDates ?? false) (machines[l.code] ??= []).add(l);
    }
    final codes = machines.keys.toList()..sort();
    if (codes.isEmpty) {
      return EmptyView(icon: Icons.event_rounded, title: isAr ? 'مفيش مواعيد هنا' : 'No dates here');
    }

    Widget bars(String code) {
      final lines = machines[code]!;
      return Stack(children: [
        for (var i = 0; i < lines.length; i++)
          for (final m in [
            ...pmMarks(lines[i], board.plans[lines[i].planId], board.today, from, to),
            if (lines[i].due.isBefore(from)) (day: lines[i].due, kind: PmMarkKind.late),
          ])
            () {
              final lead = board.plans[lines[i].planId]!.leadDays;
              final start = m.kind == PmMarkKind.done || m.kind == PmMarkKind.late ? m.day : m.day.subtract(Duration(days: lead));
              final end = m.kind == PmMarkKind.late ? board.today : m.day;
              final x = at(start).clamp(0.0, double.infinity);
              final width = (at(end) + _px - x).clamp(11.0, double.infinity);
              return PositionedDirectional(
                start: x,
                top: i * _lane + 4,
                width: width,
                height: _lane - 6,
                child: Tooltip(
                  message: '${board.plans[lines[i].planId]!.name(isAr)}\n${pmKindLabel(m.kind, isAr)}: ${DateFormat.MMMEd(isAr ? 'ar' : 'en').format(m.day)}',
                  child: GestureDetector(
                    onTap: () => widget.onOpen(lines[i]),
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: pmColor(context, m.kind), borderRadius: BorderRadius.circular(5)),
                    ),
                  ),
                ),
              );
            }(),
      ]);
    }

    final line = BorderSide(color: colors.border.withValues(alpha: 0.6));
    return ListView(padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.xs, AppSpace.sm, AppSpace.xl), children: [
      const PmLegend(),
      const SizedBox(height: AppSpace.xs),
      AppCard(
        padding: EdgeInsets.zero,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: _side,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const SizedBox(height: 40),
              for (final code in codes)
                Container(
                  height: machines[code]!.length * _lane + 4,
                  alignment: AlignmentDirectional.centerStart,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
                  decoration: BoxDecoration(border: Border(top: line)),
                  child: CodePlate(code),
                ),
            ]),
          ),
          Expanded(
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: _days * _px,
                child: Stack(children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SizedBox(
                      height: 40,
                      child: Stack(children: [
                        for (var d = 0; d < _days; d += 7)
                          PositionedDirectional(
                            start: d * _px,
                            top: 0,
                            bottom: 0,
                            width: 7 * _px,
                            child: Container(
                              padding: const EdgeInsetsDirectional.only(start: 5, top: 10),
                              decoration: BoxDecoration(border: BorderDirectional(start: line)),
                              child: Text(
                                DateFormat.MMMd(isAr ? 'ar' : 'en').format(from.add(Duration(days: d))),
                                maxLines: 1,
                                style: AppText.caption(context).copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                      ]),
                    ),
                    for (final code in codes)
                      Container(
                        height: machines[code]!.length * _lane + 4,
                        decoration: BoxDecoration(border: Border(top: line)),
                        child: bars(code),
                      ),
                  ]),
                  PositionedDirectional(
                    start: at(board.today) + _px / 2,
                    top: 28,
                    bottom: 0,
                    width: 2,
                    child: IgnorePointer(child: ColoredBox(color: colors.danger)),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    ]);
  }
}

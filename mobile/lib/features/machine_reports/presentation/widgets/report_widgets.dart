import 'package:flutter/material.dart';

import '../../../../core/departments/department_catalog.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../assets/presentation/screens/machine_detail_screen.dart';
import '../../domain/models/machine_report.dart';
import '../report_format.dart';
import 'hours_bar.dart';

/// The headline of both report pages: how much of the time the machines ran,
/// and what took the rest.
class RunSummaryCard extends StatelessWidget {
  final MachineReport report;
  final String title;

  /// Internal stops this person is not shown: a zero would be untrue.
  final bool hideInternal;
  const RunSummaryCard({super.key, required this.report, required this.title, this.hideInternal = false});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final tones = ReportColors.of(context);
    final isAr = context.isArabic;
    final split = report.split;
    final muted = AppText.caption(context, color: colors.inkMuted);
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(
            '${split.runningPercent}%',
            key: const Key('report_running_percent'),
            style: AppText.display(context).copyWith(fontSize: 38, height: 1.1, fontWeight: FontWeight.w800),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.label(context)),
              Text(
                isAr
                    ? 'من الوقت شغالة · ${report.rows.length} ماكينة'
                    : 'of the time running · ${report.rows.length} machines',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: muted,
              ),
            ]),
          ),
        ]),
        const SizedBox(height: AppSpace.sm),
        HoursBar(split: split, tall: true),
        const SizedBox(height: AppSpace.sm),
        Wrap(spacing: AppSpace.md, runSpacing: AppSpace.xxs, children: [
          _Legend(tones.running, isAr ? 'تشغيل' : 'Running', split.running),
          _Legend(tones.breakdown, isAr ? 'أعطال' : 'Breakdowns', split.breakdown),
          if (!hideInternal) _Legend(tones.other, isAr ? 'توقف داخلي' : 'Internal stops', split.other),
        ]),
      ]),
    );
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String label;
  final double hours;
  const _Legend(this.color, this.label, this.hours);

  @override
  Widget build(BuildContext context) {
    final muted = AppText.caption(context, color: CmmsColors.of(context).inkMuted);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      LegendDot(color),
      const SizedBox(width: 6),
      Text.rich(TextSpan(style: muted, children: [
        TextSpan(text: '$label '),
        TextSpan(text: context.reportNumber(hours), style: AppText.label(context)),
        TextSpan(text: context.isArabic ? ' س' : ' h'),
      ])),
    ]);
  }
}

class LegendDot extends StatelessWidget {
  final Color color;
  const LegendDot(this.color, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
      );
}

/// A titled card whose rows are separated by hairlines.
class ReportListCard extends StatelessWidget {
  final String title;
  final String? trailing;
  final List<Widget> children;
  final String emptyText;
  const ReportListCard({
    super.key,
    required this.title,
    this.trailing,
    required this.children,
    required this.emptyText,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.sm, AppSpace.sm, AppSpace.xs),
          child: Row(children: [
            Expanded(child: Text(title, style: AppText.heading(context).copyWith(fontSize: 15))),
            if (trailing != null) Text(trailing!, style: AppText.label(context, color: colors.inkMuted)),
          ]),
        ),
        if (children.isEmpty)
          Padding(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Text(
              emptyText,
              textAlign: TextAlign.center,
              style: AppText.body(context, color: colors.inkMuted),
            ),
          )
        else
          for (final child in children) ...[
            Divider(height: 1, thickness: 1, color: colors.border.withValues(alpha: 0.6)),
            child,
          ],
      ]),
    );
  }
}

/// One machine that lost time: who, how long, why, and the share left for running.
class StoppedMachineRow extends StatelessWidget {
  final MachineReportRow row;
  final bool showDepartment;
  final bool showStatus;
  const StoppedMachineRow({super.key, required this.row, this.showDepartment = false, this.showStatus = true});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final split = row.split;
    final muted = AppText.caption(context, color: colors.inkMuted);
    final details = [
      if (showDepartment) DepartmentCatalog.labelFor(row.department, isArabic: isAr),
      context.stopReasons(row),
    ].where((t) => t.isNotEmpty).join(' · ');
    return InkWell(
      key: Key('stop_row_${row.code}'),
      onTap: () => openMachine(context, row),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm, vertical: 9),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(
                row.name.isEmpty || row.name == row.code ? row.code : '${row.code} · ${row.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.label(context),
              ),
            ),
            const SizedBox(width: AppSpace.xs),
            Text(
              context.duration(split.stopped),
              style: AppText.label(context).copyWith(fontWeight: FontWeight.w800),
            ),
          ]),
          const SizedBox(height: 5),
          HoursBar(split: split),
          const SizedBox(height: AppSpace.xxs),
          Row(children: [
            Expanded(child: Text(details, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted)),
            const SizedBox(width: AppSpace.xs),
            if (showStatus && row.isStoppedNow)
              Text(isAr ? 'واقفة دلوقتي' : 'Stopped now', style: AppText.caption(context, color: colors.danger))
            else
              Text('${isAr ? 'شغالة' : 'Running'} ${split.runningPercent}%', style: muted),
          ]),
        ]),
      ),
    );
  }
}

/// A folded group of machine codes: tap the title to open it, a code to see the machine.
class MachineCodesFold extends StatelessWidget {
  final IconData icon;
  final Color tone;
  final String title;
  final String? note;
  final List<MachineReportRow> rows;
  const MachineCodesFold({
    super.key,
    required this.icon,
    required this.tone,
    required this.title,
    this.note,
    required this.rows,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return AppCard(
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          dense: true,
          tilePadding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
          childrenPadding: const EdgeInsets.fromLTRB(AppSpace.sm, 0, AppSpace.sm, AppSpace.sm),
          expandedAlignment: AlignmentDirectional.centerStart,
          leading: Icon(icon, color: tone, size: AppIconSize.md),
          title: Text('$title (${rows.length})', style: AppText.label(context)),
          subtitle: note == null ? null : Text(note!, style: AppText.caption(context, color: colors.inkMuted)),
          children: [
            Wrap(spacing: AppSpace.xs, children: [
              for (final r in rows)
                ActionChip(
                  label: Text(r.code, style: AppText.label(context)),
                  backgroundColor: colors.surfaceAlt,
                  side: BorderSide(color: colors.border),
                  onPressed: () => openMachine(context, r),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}

/// Where the hours come from, under both pages.
class ReportFootnote extends StatelessWidget {
  /// More to say after it; may be empty.
  final String more;
  const ReportFootnote({super.key, this.more = ''});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.xxs),
        child: Text(
          [
            context.isArabic
                ? 'الساعات محسوبة على مدار اليوم كله (24 ساعة)، من بلاغات الأعطال والتوقفات المتسجلة.'
                : 'Hours cover the full 24-hour day and come from recorded breakdowns and stops.',
            if (more.isNotEmpty) more,
          ].join(' '),
          style: AppText.caption(context, color: CmmsColors.of(context).inkMuted),
        ),
      );
}

void openMachine(BuildContext context, MachineReportRow row) => Navigator.of(context)
    .push(MaterialPageRoute(builder: (_) => MachineDetailScreen(machineCode: row.code)));

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/chronology/shift_clock.dart';
import '../../../../core/departments/department_catalog.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../assets/presentation/screens/machine_detail_screen.dart';
import '../../../work_orders/domain/enums/work_order_status.dart';
import '../../../work_orders/domain/models/work_order_model.dart';
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/cubit/work_order_state.dart';
import '../../../work_orders/presentation/screens/work_order_detail_screen.dart';
import '../../domain/duration_text.dart';
import '../../domain/models/stop_event.dart';
import '../../domain/models/stop_sections.dart';
import '../report_format.dart';

extension StopKindStyle on StopKind {
  IconData get icon => switch (this) {
        StopKind.mechanical => Icons.settings_rounded,
        StopKind.electrical => Icons.bolt_rounded,
        StopKind.both => Icons.miscellaneous_services_rounded,
        StopKind.internal => Icons.timer_outlined,
        StopKind.unspecified => Icons.help_outline_rounded,
      };

  /// Two words at most: up to five sit in a row.
  String shortLabel(bool isArabic) => switch (this) {
        StopKind.both => isArabic ? 'الاتنين' : 'Both',
        StopKind.internal => isArabic ? 'داخلية' : 'Internal',
        StopKind.unspecified => isArabic ? 'مش محدد' : 'Not set',
        _ => label(isArabic),
      };

  Color tone(BuildContext context) {
    final colors = CmmsColors.of(context);
    return switch (this) {
      StopKind.mechanical => colors.brand,
      StopKind.electrical => colors.warning,
      StopKind.both => colors.danger,
      StopKind.internal || StopKind.unspecified => colors.inkMuted,
    };
  }
}

String stopStatusLabel(StopEvent e, bool isArabic) {
  if (e.workOrderId == null) {
    return e.endedAt == null ? (isArabic ? 'لسه واقفة' : 'Still stopped') : (isArabic ? 'انتهى' : 'Ended');
  }
  for (final s in WorkOrderStatus.values) {
    if (s.name == e.status) return s.localizedName(isArabic);
  }
  return e.status;
}

/// One stop type with its count and hours. Tapping it shows only that type;
/// tapping again shows everything.
class StopKindTile extends StatelessWidget {
  final StopKind kind;
  final int count;
  final double hours;
  final bool selected;
  final VoidCallback onTap;
  const StopKindTile({
    super.key,
    required this.kind,
    required this.count,
    required this.hours,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final fg = selected ? colors.onBrand : colors.ink;
    final muted = selected ? colors.onBrand : colors.inkMuted;
    return Semantics(
      button: true,
      selected: selected,
      label: '${kind.label(isAr)}: $count',
      excludeSemantics: true,
      child: PressableScale(
        child: Material(
          color: selected ? colors.brand : colors.surface,
          borderRadius: AppRadius.mdAll,
          child: InkWell(
            onTap: onTap,
            borderRadius: AppRadius.mdAll,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: AppSpace.xs, horizontal: AppSpace.xxs),
              decoration: BoxDecoration(
                borderRadius: AppRadius.mdAll,
                border: Border.all(color: selected ? colors.brand : colors.border, width: 1.5),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(kind.icon, size: AppIconSize.sm, color: selected ? fg : kind.tone(context)),
                    const SizedBox(width: AppSpace.xxs),
                    Text('$count', style: AppText.heading(context, color: fg)),
                  ]),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(kind.shortLabel(isAr), style: AppText.label(context, color: fg)),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    count == 0 ? '—' : hoursText(hours, isAr),
                    style: AppText.caption(context, color: muted),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// One stop: machine, problem, when, how long. Opens the breakdown report, or
/// the machine when the stop never became one.
class StopEventRow extends StatelessWidget {
  final StopEvent event;
  final bool showDepartment;

  /// Off on the machine's own page, where there is nothing further to open.
  final bool opens;

  /// Who reported it and who was on it, in words; may be empty.
  final String people;

  /// Where the period begins: a machine that stood before it is here for its repair only.
  final DateTime? from;
  const StopEventRow({
    super.key,
    required this.event,
    this.showDepartment = false,
    this.opens = true,
    this.people = '',
    this.from,
  });

  void _open(BuildContext context) {
    final state = context.read<WorkOrderCubit>().state;
    WorkOrderModel? order;
    if (event.workOrderId != null && state is WorkOrderLoaded) {
      for (final w in state.allWorkOrders) {
        if (w.id == event.workOrderId) order = w;
      }
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => order == null
          ? MachineDetailScreen(machineCode: event.code)
          : WorkOrderDetailScreen(workOrder: order),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final tone = event.kind.tone(context);
    final when = switch (event.byShift) {
      (final shift, final day) => '${shift.plainName(isAr)} · ${context.dayName(day)}',
      null => '${context.dayName(event.startedAt)} ${TimeOfDay.fromDateTime(event.startedAt).format(context)}',
    };
    final begin = from;
    final below = [
      if (begin != null && (event.endedAt?.isBefore(begin) ?? false))
        isAr ? 'وقفت قبل الفترة، وإصلاحها خلص فيها' : 'Stood before the period, repaired in it',
      if (people.isNotEmpty) people,
    ].join(' · ');
    return RecordRow(
      key: Key('stop_event_${event.id}'),
      code: event.workOrderCode ?? event.code,
      icon: isoForIcon(event.kind.icon) ?? IsoIcons.alarm,
      title: event.title.trim().isNotEmpty ? event.title : event.kind.label(isAr),
      // With nothing further to open, the whole cause is read here.
      titleMaxLines: opens ? 1 : 30,
      subtitle: [
        when,
        if (showDepartment) DepartmentCatalog.labelFor(event.department, isArabic: isAr),
        stopStatusLabel(event, isAr),
      ].join(' · '),
      footer: below.isEmpty ? null : Text(below, style: AppText.caption(context, color: colors.inkMuted)),
      accentColor: tone,
      badges: [
        StatusChip(
          label: event.kind.label(isAr),
          fg: tone,
          bg: tone.withValues(alpha: 0.12),
          icon: event.kind.icon,
          compact: true,
        ),
      ],
      trailing: Text(
        hoursText(event.hours, isAr),
        style: AppText.label(context, color: colors.ink).copyWith(fontWeight: FontWeight.w800),
      ),
      onTap: opens ? () => _open(context) : null,
    );
  }
}

/// The head of one type's part of the report: how many, how long, and for internal
/// stops also what they were for and on which shift.
class StopSectionHead extends StatelessWidget {
  final StopSection section;
  final DateTime from;
  final DateTime to;

  /// What this person is not shown of it; may be empty.
  final String note;

  /// The period has more stops than the page got, so none here does not mean there were none.
  final bool limited;

  /// Something was picked, so none here means none that fits it.
  final bool narrowed;
  const StopSectionHead({
    super.key,
    required this.section,
    required this.from,
    required this.to,
    this.note = '',
    this.limited = false,
    this.narrowed = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final (:kind, :events, :hours) = section;
    final muted = AppText.caption(context, color: colors.inkMuted);
    final groups = kind != StopKind.internal || events.isEmpty
        ? const <(String, List<StopGroup>)>[]
        : [
            (isAr ? 'حسب السبب' : 'By cause', internalCauses(events, from, to, isArabic: isAr, most: 8)),
            (
              isAr ? 'حسب الوردية اللي بدأ فيها' : 'By the shift it began on',
              internalShifts(events, from, to, isArabic: isAr),
            ),
          ];
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.sm),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          header: true,
          child: Row(children: [
            Icon(kind.icon, size: AppIconSize.md, color: kind.tone(context)),
            const SizedBox(width: AppSpace.xs),
            Expanded(
              child: Text(kind.label(isAr), style: AppText.heading(context)),
            ),
            const SizedBox(width: AppSpace.xs),
            Flexible(
              child: Text(
                events.isNotEmpty
                    ? '${stopCount(events.length, isAr)} · ${hoursText(hours, isAr)}'
                    : limited
                        ? (isAr ? 'مفيش في الجزء المعروض' : 'None in the part shown')
                        : narrowed
                        ? (isAr ? 'مفيش بالاختيارات دي' : 'None with these choices')
                        : (isAr ? 'مفيش في الفترة دي' : 'None in this period'),
                textAlign: TextAlign.end,
                style: events.isEmpty ? muted : AppText.label(context),
              ),
            ),
          ]),
        ),
        if (note.isNotEmpty) Text(note, style: AppText.caption(context, color: colors.warning)),
        if (groups.isNotEmpty) ...[
          const SizedBox(height: AppSpace.xs),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (title, list) in groups) ...[
                if (title != groups.first.$1) const SizedBox(height: AppSpace.sm),
                Text(title, style: muted),
                for (final g in list)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpace.xxs),
                    child: Row(children: [
                      Expanded(
                        child: Text(g.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.label(context)),
                      ),
                      const SizedBox(width: AppSpace.xs),
                      Text('${stopCount(g.count, isAr)} · ${hoursText(g.hours, isAr)}', style: muted),
                    ]),
                  ),
              ],
            ]),
          ),
        ],
      ]),
    );
  }
}

/// A machine with the number and length of the stops shown on the page.
class MachineStopsRow extends StatelessWidget {
  final List<StopEvent> stops;
  final double hours;

  /// Instead of the machine's own page.
  final VoidCallback? onTap;
  const MachineStopsRow({super.key, required this.stops, required this.hours, this.onTap});

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final sample = stops.first;
    final counts = {for (final k in StopKind.values) k: stops.where((e) => e.kind == k).length};
    return RecordRow(
      key: Key('stop_row_${sample.code}'),
      code: sample.code,
      icon: isoForDepartment(sample.department),
      title: sample.name.isEmpty ? sample.code : sample.name,
      titleMaxLines: 1,
      subtitle: [
        DepartmentCatalog.labelFor(sample.department, isArabic: isAr),
        for (final MapEntry(key: kind, value: n) in counts.entries)
          if (n > 0) '${kind.shortLabel(isAr)} $n',
      ].join(' · '),
      trailing: Text(
        hoursText(hours, isAr),
        style: AppText.label(context).copyWith(fontWeight: FontWeight.w800),
      ),
      onTap: onTap ??
          () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => MachineDetailScreen(machineCode: sample.code))),
    );
  }
}

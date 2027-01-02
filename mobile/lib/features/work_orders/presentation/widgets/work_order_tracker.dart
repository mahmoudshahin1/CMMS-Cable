import 'package:flutter/material.dart';

import '../../../../core/auth/user_directory_helper.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/models/work_order_model.dart';


/// Where a report stands, like following a parcel: five plain steps, each with
/// its time once it is done, and one line saying whether maintenance has seen it.
class WorkOrderTracker extends StatelessWidget {
  final WorkOrderModel workOrder;
  const WorkOrderTracker({super.key, required this.workOrder});

  static const int stepCount = 5;

  /// How many steps are finished: reported, received, in work, repaired, closed.
  static int stepsDone(WorkOrderModel wo) => switch (wo.status) {
        WorkOrderStatus.open => wo.acknowledgedAt == null ? 1 : 2,
        WorkOrderStatus.assigned => 2,
        WorkOrderStatus.inProgress || WorkOrderStatus.pendingParts => 3,
        WorkOrderStatus.completed || WorkOrderStatus.verified => 4,
        WorkOrderStatus.verifiedClosed => 5,
      };

  DateTime? get _closedAt {
    for (final log in workOrder.activityLogs.reversed) {
      if (log.stepName == 'CLOSED') return log.recordedAt;
    }
    return null;
  }

  String _time(BuildContext context, DateTime t) {
    final local = t.toLocal();
    final now = DateTime.now();
    final today = local.year == now.year && local.month == now.month && local.day == now.day;
    return today ? TimeOfDay.fromDateTime(local).format(context) : '${local.day}/${local.month}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final wo = workOrder;
    final refused = wo.status == WorkOrderStatus.verifiedClosed &&
        wo.startedAt == null &&
        wo.activityLogs.any((log) => log.stepName == 'FLOW_REFUSED');
    final done = refused ? 2 : stepsDone(wo);
    // The admin's own names win over the built-in ones.
    String name(String status, String ar, String en) => AppConfig.instance.stepName(status, isAr) ?? (isAr ? ar : en);
    // Refused by its flow before the repair: the steps in between never happened.
    final steps = refused ? [
      (name('open', 'اتبلّغ', 'Reported'), wo.createdAt),
      (isAr ? 'اترفض' : 'Refused', wo.completedAt),
    ] : [
      (name('open', 'اتبلّغ', 'Reported'), wo.createdAt),
      (name('assigned', 'الصيانة شافته', 'Seen'), wo.acknowledgedAt),
      (name('inProgress', 'شغالين', 'In work'), wo.startedAt),
      (name('completed', 'اتصلح', 'Repaired'), wo.completedAt),
      (name('verifiedClosed', 'اتقفل', 'Closed'), _closedAt),
    ];
    return AppCard(
      padding: const EdgeInsets.fromLTRB(AppSpace.xs, AppSpace.sm, AppSpace.xs, AppSpace.sm),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < steps.length; i++)
            Expanded(
              child: _Step(
                key: Key('tracker_step_$i'),
                label: steps[i].$1,
                time: i < done && steps[i].$2 != null ? _time(context, steps[i].$2!) : '',
                done: i < done,
                next: i == done,
                first: i == 0,
                last: i == steps.length - 1,
                reached: i <= done,
              ),
            ),
        ]),
        if (_receipt(context, colors, isAr) case final Widget receipt) ...[
          const SizedBox(height: AppSpace.xs),
          receipt,
        ],
      ]),
    );
  }

  Widget? _receipt(BuildContext context, CmmsColors colors, bool isAr) {
    final wo = workOrder;
    final seenAt = wo.acknowledgedAt;
    if (seenAt == null) {
      if (wo.status != WorkOrderStatus.open) return null;
      return _line(
        context,
        key: const Key('wo_receipt_pending_banner'),
        icon: Icons.visibility_off_outlined,
        color: colors.warning,
        text: isAr ? 'لسه محدش من الصيانة فتح البلاغ' : 'Maintenance has not opened this report yet',
      );
    }
    final id = wo.acknowledgedById;
    final name = id == null ? '' : UserDirectoryHelper.resolveName(id) ?? '';
    final minutes = seenAt.difference(wo.createdAt).inMinutes;
    final after = minutes < 0 ? '' : _after(minutes, isAr);
    return _line(
      context,
      key: const Key('wo_receipt_acknowledged_banner'),
      icon: Icons.mark_chat_read_outlined,
      color: colors.success,
      text: [
        isAr ? 'الصيانة استلمت البلاغ' : 'Received by maintenance',
        if (name.isNotEmpty) name,
        if (after.isNotEmpty) after,
      ].join(' · '),
    );
  }

  String _after(int minutes, bool isAr) {
    if (minutes < 1) return isAr ? 'في أقل من دقيقة' : 'within a minute';
    if (minutes < 60) return isAr ? 'بعد $minutes دقيقة' : 'after $minutes min';
    final hours = minutes ~/ 60;
    if (hours < 48) return isAr ? 'بعد $hours ساعة' : 'after $hours h';
    return isAr ? 'بعد ${hours ~/ 24} يوم' : 'after ${hours ~/ 24} days';
  }

  Widget _line(BuildContext context, {required Key key, required IconData icon, required Color color, required String text}) =>
      Row(key: key, mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(icon, size: AppIconSize.sm, color: color),
        const SizedBox(width: AppSpace.xxs),
        Flexible(
          child: Text(text, textAlign: TextAlign.center, style: AppText.caption(context, color: color)),
        ),
      ]);
}

class _Step extends StatelessWidget {
  final String label;
  final String time;
  final bool done;
  final bool next;
  final bool first;
  final bool last;

  /// The line leading to this step is filled.
  final bool reached;
  const _Step({
    super.key,
    required this.label,
    required this.time,
    required this.done,
    required this.next,
    required this.first,
    required this.last,
    required this.reached,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    Widget line(bool filled, bool hidden) => Expanded(
          child: Container(
            height: 3,
            color: hidden ? Colors.transparent : (filled ? colors.success : colors.border),
          ),
        );
    return Semantics(
      label: '$label $time',
      checked: done,
      excludeSemantics: true,
      child: Column(children: [
        Row(children: [
          line(reached, first),
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done ? colors.success : colors.surface,
              border: Border.all(width: 2, color: done ? colors.success : (next ? colors.brand : colors.border)),
            ),
            child: done
                ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                : (next ? Icon(Icons.more_horiz_rounded, size: 16, color: colors.brand) : null),
          ),
          line(done, last),
        ]),
        const SizedBox(height: AppSpace.xxs),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: AppText.caption(context, color: done || next ? colors.ink : colors.inkMuted)
                  .copyWith(fontWeight: next ? FontWeight.w800 : FontWeight.w600),
            ),
          ),
        ),
        if (time.isNotEmpty)
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(time, maxLines: 1, style: AppText.caption(context, color: colors.inkMuted).copyWith(fontSize: 11)),
          ),
      ]),
    );
  }
}

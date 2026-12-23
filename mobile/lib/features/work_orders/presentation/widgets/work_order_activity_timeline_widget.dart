import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../domain/models/work_order_activity_log.dart';
import '../../domain/models/work_order_model.dart';
import 'timeline/timeline_people.dart';
import 'timeline/timeline_step.dart';

/// The story of an order from the report to the closing, day by day.
class WorkOrderActivityTimelineWidget extends StatefulWidget {
  final List<WorkOrderActivityLog> activityLogs;
  final WorkOrderModel? workOrder;

  const WorkOrderActivityTimelineWidget({super.key, required this.activityLogs, this.workOrder});

  @override
  State<WorkOrderActivityTimelineWidget> createState() => _WorkOrderActivityTimelineWidgetState();
}

class _WorkOrderActivityTimelineWidgetState extends State<WorkOrderActivityTimelineWidget> {
  TimelinePeople _people = const TimelinePeople();

  @override
  void initState() {
    super.initState();
    _loadPeople();
  }

  @override
  void didUpdateWidget(covariant WorkOrderActivityTimelineWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activityLogs.length != oldWidget.activityLogs.length) _loadPeople();
  }

  Future<void> _loadPeople() async {
    if (widget.activityLogs.isEmpty) return;
    final people = await TimelinePeople.load(widget.workOrder?.id, widget.activityLogs);
    if (mounted) setState(() => _people = people);
  }

  String _day(BuildContext context, DateTime day) {
    final isAr = context.isArabic;
    final now = DateTime.now();
    final ago = DateTime(now.year, now.month, now.day).difference(DateTime(day.year, day.month, day.day)).inDays;
    if (ago == 0) return isAr ? 'النهارده' : 'Today';
    if (ago == 1) return isAr ? 'إمبارح' : 'Yesterday';
    return DateFormat.MMMMEEEEd(isAr ? 'ar' : 'en').format(day);
  }

  @override
  Widget build(BuildContext context) {
    final logs = [...widget.activityLogs]..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    if (logs.isEmpty) {
      return AppCard(child: EmptyView(compact: true, icon: Icons.schedule_rounded, title: context.tr('no_events_yet')));
    }
    bool newDay(int i) => i == 0 || !DateUtils.isSameDay(logs[i].recordedAt.toLocal(), logs[i - 1].recordedAt.toLocal());
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < logs.length; i++) ...[
          if (newDay(i))
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : AppSpace.sm, bottom: AppSpace.sm),
              child: Text(
                _day(context, logs[i].recordedAt.toLocal()),
                style: AppText.label(context, color: CmmsColors.of(context).brand).copyWith(fontWeight: FontWeight.w800),
              ),
            ),
          TimelineStep(
            log: logs[i],
            people: _people,
            after: i == 0 ? null : logs[i].recordedAt.difference(logs[i - 1].recordedAt),
            isLast: i == logs.length - 1 || newDay(i + 1),
          ),
        ],
      ]),
    );
  }
}

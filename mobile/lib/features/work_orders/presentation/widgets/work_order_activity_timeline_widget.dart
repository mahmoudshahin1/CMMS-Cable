import 'package:flutter/material.dart';
import '../../../../core/design/cmms_colors.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../domain/models/work_order_activity_log.dart';
import '../../domain/models/work_order_model.dart';
import 'timeline/cross_shift_breakdown_banner.dart';
import 'timeline/timeline_header_bar.dart';
import 'timeline/timeline_log_content_box.dart';
import 'timeline/timeline_log_item_node.dart';
import 'timeline/timeline_people.dart';

/// Industrial certified, tamper-proof activity audit trail timeline widget.
class WorkOrderActivityTimelineWidget extends StatefulWidget {
  final List<WorkOrderActivityLog> activityLogs;
  final WorkOrderModel? workOrder;

  const WorkOrderActivityTimelineWidget({
    super.key,
    required this.activityLogs,
    this.workOrder,
  });

  @override
  State<WorkOrderActivityTimelineWidget> createState() =>
      _WorkOrderActivityTimelineWidgetState();
}

class _WorkOrderActivityTimelineWidgetState
    extends State<WorkOrderActivityTimelineWidget> {
  bool _ascending =
      false; // default newest first for fast operational field access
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

  @override
  Widget build(BuildContext context) {
    final isDark = (Theme.of(context).brightness == Brightness.dark);
    final logs = List<WorkOrderActivityLog>.from(widget.activityLogs);
    if (!_ascending) {
      logs.sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    } else {
      logs.sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: cCardColor(context),
        borderRadius: BorderRadius.circular(20),
        boxShadow: isDark ? null : const [BoxShadow(color: Color(0x10082957), blurRadius: 12, offset: Offset(0, 4))],
        border: isDark ? Border.all(color: CmmsColors.of(context).border) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header & Audit Seal with Sort Toggle
          TimelineHeaderBar(
            ascending: _ascending,
            onToggleSort: () => setState(() => _ascending = !_ascending),
          ),
          Divider(height: 1, color: CmmsColors.of(context).border),

          // Cross-Shift Warning & OEE Breakdown Banner
          CrossShiftBreakdownBanner(
            workOrder: widget.workOrder,
            activityLogs: widget.activityLogs,
          ),

          if (logs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 16),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      Icons.history_toggle_off_rounded,
                      size: 40,
                      color: CmmsColors.of(context).inkMuted.withValues(alpha: 0.6),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      context.tr('no_events_yet'),
                      style: TextStyle(
                        color: CmmsColors.of(context).inkMuted,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              itemCount: logs.length,
              separatorBuilder: (context, index) => Padding(
                padding: const EdgeInsets.only(right: 17),
                child: Container(
                  height: 16,
                  width: 2,
                  color: CmmsColors.of(context).border,
                ),
              ),
              itemBuilder: (context, index) {
                final log = logs[index];

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TimelineLogItemNode(stepName: log.stepName),
                    const SizedBox(width: 12),
                    Expanded(child: TimelineLogContentBox(log: log, people: _people)),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

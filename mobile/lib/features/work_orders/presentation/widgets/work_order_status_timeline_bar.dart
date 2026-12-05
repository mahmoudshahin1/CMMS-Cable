import 'package:flutter/material.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../domain/enums/work_order_status.dart';

/// Concept C stepper: round numbered circles joined by lines, green checks for
/// finished steps, sky highlight for the current step.
class WorkOrderStatusTimelineBar extends StatelessWidget {
  final WorkOrderStatus currentStatus;

  const WorkOrderStatusTimelineBar({super.key, required this.currentStatus});

  static const List<WorkOrderStatus> _steps = [
    WorkOrderStatus.open,
    WorkOrderStatus.assigned,
    WorkOrderStatus.inProgress,
    WorkOrderStatus.completed,
    WorkOrderStatus.verified,
    WorkOrderStatus.verifiedClosed,
  ];

  String _stepLabel(BuildContext context, WorkOrderStatus status) {
    switch (status) {
      case WorkOrderStatus.open:
        return context.tr('cwo_step_report');
      case WorkOrderStatus.assigned:
        return context.tr('cwo_step_triage');
      case WorkOrderStatus.inProgress:
        return context.tr('cwo_step_repair');
      case WorkOrderStatus.completed:
        return context.tr('cwo_step_fixed');
      case WorkOrderStatus.verified:
        return context.tr('cwo_step_test');
      case WorkOrderStatus.verifiedClosed:
        return context.tr('cwo_step_closed');
      case WorkOrderStatus.pendingParts:
        return context.tr('cwo_step_parts');
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = (Theme.of(context).brightness == Brightness.dark);
    // Parts-wait sits inside the repair step.
    final effective = currentStatus == WorkOrderStatus.pendingParts
        ? WorkOrderStatus.inProgress
        : currentStatus;
    final currentIdx = _steps.indexOf(effective);
    final allDone = effective == WorkOrderStatus.verifiedClosed;

    final inactiveFill = dark ? CmmsColors.of(context).border : const Color(0xFFE3EAF5);
    final inactiveText = dark ? CmmsColors.of(context).inkMuted : const Color(0xFF9AA7BD);

    Widget line(bool filled, {bool hidden = false}) => Expanded(
      child: Container(
        height: 3,
        decoration: BoxDecoration(
          color: hidden
              ? Colors.transparent
              : (filled ? CmmsColors.of(context).success : inactiveFill),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );

    return CCard(
      radius: 22,
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: List.generate(_steps.length, (i) {
          final done = i < currentIdx || allDone;
          final active = i == currentIdx && !allDone;
          final label = _stepLabel(context, _steps[i]);

          return Expanded(
            child: Column(
              children: [
                Row(
                  children: [
                    line(i <= currentIdx || allDone, hidden: i == 0),
                    Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: done
                            ? CmmsColors.of(context).success
                            : (active ? CmmsColors.of(context).brand : inactiveFill),
                        shape: BoxShape.circle,
                        boxShadow: active
                            ? [
                                BoxShadow(
                                  color: CmmsColors.of(context).brand.withValues(alpha: 0.45),
                                  blurRadius: 10,
                                ),
                              ]
                            : null,
                      ),
                      child: done
                          ? const Icon(
                              Icons.check_rounded,
                              size: 16,
                              color: Colors.white,
                            )
                          : Text(
                              '${i + 1}',
                              style: TextStyle(
                                color: active ? Colors.white : inactiveText,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                    ),
                    line(
                      i < currentIdx || allDone,
                      hidden: i == _steps.length - 1,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        color: active
                            ? cTitleColor(context)
                            : (done ? cMutedColor(context) : inactiveText),
                        fontSize: 10.5,
                        fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../domain/enums/work_order_status.dart';

/// Informational read-only notice card displayed when the current persona is waiting for another actor.
class ActionCardWaitingNoticeSection extends StatelessWidget {
  final WorkOrderStatus status;

  const ActionCardWaitingNoticeSection({super.key, required this.status});

  String _getWaitingNotice(BuildContext context, WorkOrderStatus status) {
    switch (status) {
      case WorkOrderStatus.open:
        return context.tr('cwo_wait_open');
      case WorkOrderStatus.assigned:
        return context.tr('cwo_wait_assigned');
      case WorkOrderStatus.inProgress:
        return context.tr('cwo_wait_inProgress');
      case WorkOrderStatus.pendingParts:
        return context.tr('cwo_wait_pendingParts');
      case WorkOrderStatus.completed:
        return context.tr('cwo_wait_completed');
      case WorkOrderStatus.verified:
        return context.tr('cwo_wait_verified');
      case WorkOrderStatus.verifiedClosed:
        return context.tr('cwo_wait_closed');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (status == WorkOrderStatus.verifiedClosed) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: CmmsColors.of(context).success.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(
              Icons.check_circle_rounded,
              color: CmmsColors.of(context).success,
              size: 22,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                context.tr('cwo_closed_complete'),
                style: TextStyle(
                  color: CmmsColors.of(context).success,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cFieldColor(context),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(Icons.lock_clock_rounded, color: CmmsColors.of(context).brand, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _getWaitingNotice(context, status),
              style: TextStyle(
                color: cTitleColor(context),
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

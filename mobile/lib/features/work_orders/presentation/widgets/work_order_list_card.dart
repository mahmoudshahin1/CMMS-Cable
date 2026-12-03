import 'package:flutter/material.dart';
import '../../../../core/auth/user_directory_helper.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../assets/domain/enums/department_type.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/logic/my_work_filter.dart';
import '../../domain/models/work_order_model.dart';
import '../screens/work_order_detail_screen.dart';
import 'live_downtime_counter_widget.dart';
import 'wo_visuals.dart';

/// Concept C card item for the work orders list screen: accent strip colored
/// by priority, WO number + status pill, title, machine / department and
/// priority / age.
class WorkOrderListCard extends StatelessWidget {
  final WorkOrderModel workOrder;
  final MachineModel? machine;
  final int photoCount;
  final int commentCount;

  const WorkOrderListCard({
    super.key,
    required this.workOrder,
    this.machine,
    this.photoCount = 0,
    this.commentCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final priorityColor = woPriorityColor(workOrder.priority);
    final statusColor = woStatusColor(workOrder.status);
    final isArabic = context.isArabic;

    final machineLabel = machine != null
        ? '${machine!.name} · ${machine!.code} · '
              '${machine!.department.localizedName(isArabic)}'
        : context.trArgs('cwo_machine_fallback', {'id': workOrder.machineId});

    final showLiveDowntime =
        workOrder.status.isActive &&
        workOrder.status != WorkOrderStatus.completed &&
        workOrder.status != WorkOrderStatus.verified &&
        workOrder.status != WorkOrderStatus.verifiedClosed;

    final isOverdue = isWorkOrderOverdue(workOrder, DateTime.now());
    final techId = workOrder.assignedToTechnicianId;
    final techName = techId == null
        ? null
        : (UserDirectoryHelper.resolveName(techId) ??
              (techId.length > 8 ? techId.substring(0, 8) : techId));

    return CAccentCard(
      accent: priorityColor,
      margin: const EdgeInsets.only(bottom: 12),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => WorkOrderDetailScreen(workOrder: workOrder),
          ),
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  woNumber(workOrder.id),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    color: cMutedColor(context),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              CStatusPill(
                label: woStatusLabel(context, workOrder.status),
                color: statusColor,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            workOrder.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: cTitleColor(context),
              fontSize: 16.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            machineLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: cMutedColor(context),
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: woPriorityLabel(context, workOrder.priority),
                  style: TextStyle(
                    color: priorityColor,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                TextSpan(text: ' · ${woAgeText(context, workOrder.createdAt)}'),
              ],
            ),
            maxLines: 1,
            style: TextStyle(
              color: cMutedColor(context),
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (showLiveDowntime ||
              isOverdue ||
              techName != null ||
              photoCount > 0 ||
              commentCount > 0) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (isOverdue)
                  WoSoftChip(
                    label: context.tr('my_work_overdue_badge'),
                    color: CPalette.critical,
                    icon: Icons.schedule_rounded,
                  ),
                if (showLiveDowntime)
                  LiveDowntimeCounterWidget.fromWorkOrder(workOrder),
                if (techName != null)
                  WoSoftChip(
                    label: techName,
                    color: CPalette.fixing,
                    icon: Icons.handyman_rounded,
                  ),
                if (photoCount > 0)
                  WoSoftChip(
                    label: '$photoCount',
                    color: CPalette.sky,
                    icon: Icons.photo_camera_outlined,
                  ),
                if (commentCount > 0)
                  WoSoftChip(
                    label: '$commentCount',
                    color: CPalette.blue,
                    icon: Icons.chat_bubble_outline_rounded,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../../core/auth/user_directory_helper.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/status_styles.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/utils/bidi_text.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/domain/enums/machine_status.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/field_facts.dart';
import '../../domain/enums/work_order_type.dart';
import '../../domain/logic/my_work_filter.dart';
import '../../domain/models/work_order_model.dart';
import '../screens/work_order_detail_screen.dart';
import 'live_downtime_counter_widget.dart';
import 'wo_visuals.dart';
import '../../domain/logic/work_order_code.dart';

/// Compact scannable work-order row (max 3 lines):
/// - Line 1: "WO-xxxx · DR01" + StatusChip
/// - Line 2: Title (single line, ellipsis)
/// - Line 3: Assignee initials, overdue chip, live downtime, photo/comment counts
/// Priority colour is shown on the logical-start accent edge.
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

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first.characters.take(2).toString();
    return '${parts.first.characters.first}${parts[1].characters.first}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final brightness = Theme.of(context).brightness;
    final prioStyle = PriorityStyle.of(
      workOrder.priority,
      brightness: brightness,
    );

    final codeLine = woNumber(workOrder, machine?.code);

    final showLiveDowntime =
        workOrder.type == WorkOrderType.breakdown &&
        workOrder.status.isActive &&
        workOrder.status != WorkOrderStatus.completed &&
        workOrder.status != WorkOrderStatus.verified &&
        workOrder.status != WorkOrderStatus.verifiedClosed;

    final isOverdue = isWorkOrderOverdue(workOrder, DateTime.now());
    final techId = workOrder.assignedToTechnicianId;
    final techName = techId == null
        ? null
        : UserDirectoryHelper.resolveName(techId);

    final hasFooter = isOverdue ||
        showLiveDowntime ||
        workOrder.acknowledgedAt != null ||
        techName != null ||
        photoCount > 0 ||
        commentCount > 0;

    final metaStyle = AppText.caption(
      context,
    ).copyWith(color: colors.inkMuted, fontWeight: FontWeight.w600);

    final isDone = const {WorkOrderStatus.completed, WorkOrderStatus.verified, WorkOrderStatus.verifiedClosed}.contains(workOrder.status);
    final partialTone = MachineStatusStyle.of(MachineStatus.partial, brightness: Theme.of(context).brightness).fg;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.xs),
      child: RecordRow(
        code: codeLine,
        icon: isoForWorkOrder(workOrder),
        title: workOrder.title,
        titleMaxLines: 1,
        accentColor: prioStyle.fg,
        badges: [
          StatusChip.workOrder(context, workOrder.status, compact: true),
          if (workOrder.status == WorkOrderStatus.pendingParts && workOrder.holdReason != null)
            StatusChip(label: holdLabel(workOrder.holdReason, isAr: context.isArabic) ?? '', bg: colors.warning.withValues(alpha: 0.14), fg: colors.warning, icon: Icons.hourglass_bottom_rounded, compact: true),
          if (workOrder.runningPercent != null && !isDone)
            StatusChip(label: partialLabel(workOrder.runningPercent!, isAr: context.isArabic), bg: partialTone.withValues(alpha: 0.14), fg: partialTone, icon: Icons.speed_rounded, compact: true),
        ],
        meta: woAgeText(context, workOrder.createdAt),
        // Wrap, not a horizontal scroller: an overdue row with a live
        // downtime chip used to push the assignee out of sight.
        footer: !hasFooter
            ? null
            : Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (isOverdue) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.xs + 2,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.danger.withValues(alpha: 0.12),
                        borderRadius: AppRadius.pillAll,
                        border: Border.all(
                          color: colors.danger.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.schedule_rounded,
                            size: 12,
                            color: colors.danger,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            context.tr('my_work_overdue_badge'),
                            style: AppText.caption(context).copyWith(
                              color: colors.danger,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (showLiveDowntime) ...[
                    LiveDowntimeCounterWidget.fromWorkOrder(workOrder),
                  ],
                  if (workOrder.acknowledgedAt != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.success.withValues(alpha: 0.12),
                        borderRadius: AppRadius.smAll,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.done_all_rounded,
                            size: 12,
                            color: colors.success,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${context.isArabic ? 'استُلم' : 'Seen'} '
                            '${workOrder.acknowledgedAt!.toLocal().hour.toString().padLeft(2, '0')}:'
                            '${workOrder.acknowledgedAt!.toLocal().minute.toString().padLeft(2, '0')}',
                            style: AppText.caption(context).copyWith(
                              color: colors.success,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (techName != null) ...[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 20,
                          height: 20,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: colors.brand.withValues(alpha: 0.14),
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            _initials(techName),
                            style: TextStyle(
                              color: colors.brand,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 110),
                          child: Text(
                            techName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection: textDirectionFor(techName),
                            style: metaStyle,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (photoCount > 0) ...[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.photo_camera_outlined,
                          size: 14,
                          color: colors.inkMuted,
                        ),
                        const SizedBox(width: 2),
                        Text('$photoCount', style: metaStyle),
                      ],
                    ),
                  ],
                  if (commentCount > 0)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.chat_bubble_outline_rounded,
                          size: 14,
                          color: colors.inkMuted,
                        ),
                        const SizedBox(width: 2),
                        Text('$commentCount', style: metaStyle),
                      ],
                    ),
                ],
              ),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => WorkOrderDetailScreen(workOrder: workOrder),
            ),
          );
        },
      ),
    );
  }
}

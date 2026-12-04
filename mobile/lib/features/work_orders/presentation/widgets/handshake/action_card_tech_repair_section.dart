import 'package:flutter/material.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../../auth/domain/models/user_model.dart';
import '../../../domain/enums/work_order_status.dart';
import '../../../domain/models/work_order_model.dart';

/// Action button section for Maintenance Technician to start or complete repair operations.
class ActionCardTechRepairSection extends StatelessWidget {
  final WorkOrderModel workOrder;
  final UserModel user;
  final bool isProcessing;
  final bool hideActionButtons;
  final VoidCallback onStartRepair;
  final VoidCallback onCompleteRepair;

  const ActionCardTechRepairSection({
    super.key,
    required this.workOrder,
    required this.user,
    required this.isProcessing,
    this.hideActionButtons = false,
    required this.onStartRepair,
    required this.onCompleteRepair,
  });

  @override
  Widget build(BuildContext context) {
    if (workOrder.status == WorkOrderStatus.assigned) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.tr('cwo_hs_start_prompt'),
            style: TextStyle(color: cMutedColor(context), fontSize: 12.5),
          ),
          if (!hideActionButtons) ...[
            const SizedBox(height: 12),
            CGradientButton(
              label: isProcessing
                  ? context.tr('cwo_hs_starting')
                  : context.tr('cwo_hs_start_btn'),
              icon: Icons.play_arrow_rounded,
              loading: isProcessing,
              onPressed: onStartRepair,
            ),
          ],
        ],
      );
    }

    final rejectionNotes = workOrder.latestRejectionNotes;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rejectionNotes != null && rejectionNotes.trim().isNotEmpty) ...[
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.downMaintenanceRed.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: AppColors.downMaintenanceRed,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('cwo_hs_rejected_title'),
                        style: const TextStyle(
                          color: AppColors.downMaintenanceRed,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        rejectionNotes,
                        style: TextStyle(
                          color: cTitleColor(context),
                          fontSize: 12,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        Text(
          context.tr('cwo_hs_complete_prompt'),
          style: TextStyle(color: cMutedColor(context), fontSize: 12.5),
        ),
        const SizedBox(height: 12),
        CGradientButton(
          label: isProcessing
              ? context.tr('cwo_hs_completing')
              : context.tr('cwo_hs_complete_btn'),
          icon: Icons.check_circle_outline_rounded,
          loading: isProcessing,
          solidColor: CPalette.done,
          onPressed: onCompleteRepair,
        ),
      ],
    );
  }
}

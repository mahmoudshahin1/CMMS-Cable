import 'package:flutter/material.dart';
import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../domain/models/work_order_model.dart';
import '../assign_technician_dialog.dart';

/// Action section for Maintenance Supervisor to dispatch a technician (Step 2).
class ActionCardSupervisorAssignSection extends StatelessWidget {
  final WorkOrderModel workOrder;
  final bool isProcessing;
  final bool hideActionButtons;

  const ActionCardSupervisorAssignSection({
    super.key,
    required this.workOrder,
    required this.isProcessing,
    this.hideActionButtons = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr('cwo_hs_assign_prompt'),
          style: AppText.caption(context).copyWith(color: colors.inkMuted),
        ),
        if (!hideActionButtons) ...[
          const SizedBox(height: AppSpace.sm + 4),
          AppButton.primary(
            label: context.tr('cwo_hs_assign_btn'),
            icon: Icons.person_add_alt_1_rounded,
            large: true,
            expanded: true,
            onPressed: isProcessing
                ? null
                : () => AssignTechnicianDialog.show(context, workOrder),
          ),
        ],
      ],
    );
  }
}

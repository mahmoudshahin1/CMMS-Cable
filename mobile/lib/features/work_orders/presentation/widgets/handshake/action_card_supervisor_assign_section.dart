import 'package:flutter/material.dart';
import '../../../../../core/config/app_config.dart';
import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../auth/domain/models/user_model.dart';
import '../../../domain/logic/repair_rights.dart';
import '../../../domain/models/work_order_model.dart';
import '../assign_technician_dialog.dart';

/// Action section for a maintenance lead on an open report (Step 2).
/// They start the repair straight away; giving it to a technician stays optional.
class ActionCardSupervisorAssignSection extends StatelessWidget {
  final WorkOrderModel workOrder;
  final UserModel? currentUser;
  final bool isProcessing;
  final bool hideActionButtons;
  final VoidCallback? onStartRepair;

  const ActionCardSupervisorAssignSection({
    super.key,
    required this.workOrder,
    this.currentUser,
    required this.isProcessing,
    this.hideActionButtons = false,
    this.onStartRepair,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final user = currentUser;
    final canStart = user != null && canExecuteRepairs(user) && !isOtherTrade(workOrder, user);
    final mayGiveOut = AppConfig.instance.technicianAssign;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mayGiveOut)
          Text(
            context.tr(canStart
                ? 'cwo_hs_start_or_assign_prompt'
                : 'cwo_hs_assign_prompt'),
            style: AppText.caption(context).copyWith(color: colors.inkMuted),
          ),
        if (!hideActionButtons) ...[
          const SizedBox(height: AppSpace.sm + 4),
          if (canStart) ...[
            AppButton.primary(
              label: context.isArabic ? 'ابدأ الإصلاح' : 'Start the repair',
              icon: Icons.play_arrow_rounded,
              large: true,
              expanded: true,
              onPressed: isProcessing ? null : onStartRepair,
            ),
            if (mayGiveOut) const SizedBox(height: AppSpace.sm),
            if (mayGiveOut)
            AppButton.outline(
              label: context.isArabic
                  ? 'وزّع على فني'
                  : 'Give to a technician',
              icon: Icons.person_add_alt_1_rounded,
              large: true,
              expanded: true,
              onPressed: isProcessing
                  ? null
                  : () => AssignTechnicianDialog.show(context, workOrder),
            ),
          ] else if (mayGiveOut)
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

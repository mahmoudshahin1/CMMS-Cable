import 'package:flutter/material.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../domain/models/work_order_model.dart';
import '../assign_technician_dialog.dart';

/// Action button section for Maintenance Supervisor to dispatch a technician (Step 2).
class ActionCardSupervisorAssignSection extends StatelessWidget {
  final WorkOrderModel workOrder;
  final bool isProcessing;

  const ActionCardSupervisorAssignSection({
    super.key,
    required this.workOrder,
    required this.isProcessing,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr('cwo_hs_assign_prompt'),
          style: TextStyle(color: cMutedColor(context), fontSize: 12.5),
        ),
        const SizedBox(height: 12),
        CGradientButton(
          label: context.tr('cwo_hs_assign_btn'),
          icon: Icons.person_add_alt_1_rounded,
          onPressed: isProcessing
              ? null
              : () => AssignTechnicianDialog.show(context, workOrder),
        ),
      ],
    );
  }
}

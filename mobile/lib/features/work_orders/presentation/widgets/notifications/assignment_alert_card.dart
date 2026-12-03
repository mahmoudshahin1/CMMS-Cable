import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../../assets/domain/enums/machine_status.dart';
import '../../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../../auth/domain/models/user_model.dart';
import '../../../domain/models/work_order_model.dart';
import '../../cubit/work_order_cubit.dart';
import '../../screens/work_order_detail_screen.dart';
import '../wo_visuals.dart';

/// Card for dispatched work orders awaiting field acceptance by the
/// technician: colored side strip by priority, accept-task gradient pill and
/// a soft details pill.
class AssignmentAlertCard extends StatelessWidget {
  final WorkOrderModel workOrder;
  final UserModel currentUser;

  const AssignmentAlertCard({
    super.key,
    required this.workOrder,
    required this.currentUser,
  });

  @override
  Widget build(BuildContext context) {
    final machine = woFindMachine(context, workOrder.machineId);
    final machineLabel = machine != null
        ? '${machine.name} ${machine.code}'
        : workOrder.machineId;
    final meta = [
      woNumber(workOrder.id),
      machineLabel,
      woPriorityLabel(context, workOrder.priority),
      woAgeText(context, workOrder.createdAt),
    ].join(' · ');

    return CAccentCard(
      accent: woPriorityColor(workOrder.priority),
      sideStrip: true,
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            workOrder.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: cTitleColor(context),
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            meta,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: cMutedColor(context),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: CGradientButton(
                  height: 44,
                  label: context.tr('cwo_accept_task'),
                  onPressed: () {
                    final navigator = Navigator.of(context);
                    final woCubit = context.read<WorkOrderCubit>();
                    final mCubit = context.read<MachineCubit>();

                    woCubit.startRepair(workOrder.id, caller: currentUser);
                    mCubit.updateMachineStatus(
                      workOrder.machineId,
                      MachineStatus.underRepair,
                    );
                    navigator.push(
                      MaterialPageRoute(
                        builder: (context) =>
                            WorkOrderDetailScreen(workOrder: workOrder),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: CSoftButton(
                  height: 44,
                  label: context.tr('details_btn'),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) =>
                            WorkOrderDetailScreen(workOrder: workOrder),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

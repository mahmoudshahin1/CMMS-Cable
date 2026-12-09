import 'package:flutter/material.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/localization/app_strings.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../assets/domain/enums/machine_status.dart';
import '../../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../../auth/domain/models/user_model.dart';
import '../../../domain/models/work_order_model.dart';
import '../../../domain/enums/work_order_type.dart';
import '../../../domain/enums/work_order_status.dart';
import '../../cubit/work_order_cubit.dart';
import '../../cubit/work_order_state.dart';

/// Handles async operations and user feedback for the 5-Step Handshake.
class HandshakeActionController {
  final BuildContext context;
  final WorkOrderModel workOrder;

  const HandshakeActionController({
    required this.context,
    required this.workOrder,
  });

  Future<void> startRepair(UserModel user, {VoidCallback? onStarted}) async {
    final messenger = ScaffoldMessenger.of(context);
    final workOrderCubit = context.read<WorkOrderCubit>();
    final machineCubit = context.read<MachineCubit>();
    final isDark = (Theme.of(context).brightness == Brightness.dark);

    await workOrderCubit.startRepair(workOrder.id, caller: user);
    await machineCubit.updateMachineStatus(
      workOrder.machineId,
      MachineStatus.underRepair,
    );
    onStarted?.call();

    messenger.showSnackBar(
      SnackBar(
        content: const Text(
          'Repair started! Machine set to UNDER REPAIR and MTTR timer activated.',
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? CmmsColors.of(context).surface
            : CmmsColors.of(context).brandStrong,
      ),
    );
  }

  Future<void> completeRepair(
    UserModel user, {
    VoidCallback? onCompleteRequested,
  }) async {
    if (onCompleteRequested != null) {
      onCompleteRequested();
      return;
    }

    final messenger = ScaffoldMessenger.of(context);
    final workOrderCubit = context.read<WorkOrderCubit>();
    final isDark = (Theme.of(context).brightness == Brightness.dark);

    await workOrderCubit.completeWorkOrder(
      workOrder.id,
      rootCause: 'Maintenance fix completed',
      actionsTaken: 'Field repair completed',
      caller: user,
    );

    messenger.showSnackBar(
      SnackBar(
        content: const Text(
          'Repair completed! Waiting for Operator field test run.',
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? CmmsColors.of(context).surface
            : CmmsColors.of(context).brandStrong,
      ),
    );
  }

  Future<void> confirmTestRun(
    UserModel user, {
    String outcome = 'fixed',
    String? comments,
    int? confirmedDowntimeMinutes,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final workOrderCubit = context.read<WorkOrderCubit>();
    final machineCubit = context.read<MachineCubit>();
    final isDark = (Theme.of(context).brightness == Brightness.dark);

    await workOrderCubit.confirmTestRun(
      workOrder.id,
      caller: user,
      outcome: outcome,
      comments: comments,
      confirmedDowntimeMinutes: confirmedDowntimeMinutes,
    );

    if (outcome == 'fixed') {
      final currentState = workOrderCubit.state;
      final allList = currentState is WorkOrderLoaded
          ? currentState.allWorkOrders
          : <WorkOrderModel>[];

      final hasOtherActiveBreakdown = allList.any(
        (w) =>
            w.machineId == workOrder.machineId &&
            w.id != workOrder.id &&
            w.type == WorkOrderType.breakdown &&
            w.status != WorkOrderStatus.verifiedClosed,
      );

      if (!hasOtherActiveBreakdown) {
        await machineCubit.updateMachineStatus(
          workOrder.machineId,
          MachineStatus.running,
        );
      }

      messenger.showSnackBar(
        SnackBar(
          content: Text(
            !hasOtherActiveBreakdown
                ? 'Test run confirmed! Machine is now RUNNING. Ticket forwarded for Supervisor sign-off.'
                : 'Test run confirmed! Machine remains under maintenance due to concurrent active ticket.',
          ),
          behavior: SnackBarBehavior.floating,
          backgroundColor: isDark
              ? CmmsColors.of(context).surface
              : CmmsColors.of(context).brandStrong,
        ),
      );
    } else {
      await machineCubit.updateMachineStatus(
        workOrder.machineId,
        MachineStatus.underRepair,
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            outcome == 'needs_followup'
                ? 'Ticket bounced back to technician for follow-up repairs.'
                : 'Test run failed. Ticket returned to technician as not fixed.',
          ),
          behavior: SnackBarBehavior.floating,
          backgroundColor: isDark
              ? CmmsColors.of(context).surface
              : CmmsColors.of(context).brandStrong,
        ),
      );
    }
  }

  Future<void> approveAndClose(UserModel user) async {
    final messenger = ScaffoldMessenger.of(context);
    final workOrderCubit = context.read<WorkOrderCubit>();
    final isDark = (Theme.of(context).brightness == Brightness.dark);

    await workOrderCubit.approveAndClose(workOrder.id, caller: user);

    messenger.showSnackBar(
      SnackBar(
        content: const Text(
          'Work order approved and closed successfully. Archive updated.',
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? CmmsColors.of(context).surface
            : CmmsColors.of(context).brandStrong,
      ),
    );
  }

  Future<void> rejectCompletion(UserModel user, String reason) async {
    final messenger = ScaffoldMessenger.of(context);
    final workOrderCubit = context.read<WorkOrderCubit>();
    final isDark = (Theme.of(context).brightness == Brightness.dark);

    await workOrderCubit.rejectCompletion(
      workOrder.id,
      reason: reason,
      caller: user,
    );

    messenger.showSnackBar(
      SnackBar(
        content: const Text(
          'Work order returned to technician for revision.',
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? CmmsColors.of(context).surface
            : CmmsColors.of(context).brandStrong,
      ),
    );
  }

  Future<void> reopenWorkOrder(UserModel user, String reason) async {
    final messenger = ScaffoldMessenger.of(context);
    final workOrderCubit = context.read<WorkOrderCubit>();
    final isDark = (Theme.of(context).brightness == Brightness.dark);

    await workOrderCubit.reopenWorkOrder(
      workOrder.id,
      reason: reason,
      caller: user,
    );

    messenger.showSnackBar(
      SnackBar(
        content: Text(
          context.isArabic
              ? 'تمت إعادة فتح البلاغ وإضافته للسجل.'
              : 'Work order reopened and appended to history.',
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? CmmsColors.of(context).surface
            : CmmsColors.of(context).brandStrong,
      ),
    );
  }
}

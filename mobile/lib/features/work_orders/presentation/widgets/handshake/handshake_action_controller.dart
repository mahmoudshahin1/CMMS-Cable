import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../assets/domain/enums/machine_status.dart';
import '../../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../../auth/domain/models/user_model.dart';
import '../../../domain/enums/work_order_status.dart';
import '../../../domain/enums/work_order_type.dart';
import '../../../domain/models/work_order_model.dart';
import '../../cubit/work_order_cubit.dart';
import '../../cubit/work_order_state.dart';

/// Moves an order to its next step and says so, only when it really went
/// through. A refusal is told by RefusalListener.
class HandshakeActionController {
  final BuildContext context;
  final WorkOrderModel workOrder;

  const HandshakeActionController({
    required this.context,
    required this.workOrder,
  });

  WorkOrderCubit get _orders => context.read<WorkOrderCubit>();

  Future<void> startRepair(UserModel user) async {
    final say = _speaker();
    final machines = context.read<MachineCubit>();
    if (!await _orders.startRepair(workOrder.id, caller: user)) return;
    await machines.updateMachineStatus(
      workOrder.machineId,
      MachineStatus.underRepair,
    );
    say('بدأت التصليح.', 'Repair started.');
  }

  Future<void> confirmTestRun(
    UserModel user, {
    String outcome = 'fixed',
    String? comments,
  }) async {
    final say = _speaker();
    if (!await _test(user, outcome, comments)) return;
    if (outcome == 'fixed') {
      say(
        'تمام، الماكينة شغالة. فاضل قفل البلاغ.',
        'The machine works. The report is waiting to be closed.',
      );
    } else {
      say('البلاغ رجع للفني.', 'The report went back to the technician.');
    }
  }

  /// "It works, close the report" in one go.
  Future<void> confirmAndClose(UserModel user) async {
    final say = _speaker();
    final orders = _orders;
    if (!await _test(user, 'fixed', null)) return;
    if (!await orders.approveAndClose(workOrder.id, caller: user)) return;
    say('الماكينة شغالة والبلاغ اتقفل.', 'The machine works and the report is closed.');
  }

  Future<void> approveAndClose(UserModel user) async {
    final say = _speaker();
    if (!await _orders.approveAndClose(workOrder.id, caller: user)) return;
    say('البلاغ اتقفل.', 'The report is closed.');
  }

  Future<void> rejectCompletion(UserModel user, String reason) async {
    final say = _speaker();
    final sent = await _orders.rejectCompletion(
      workOrder.id,
      reason: reason,
      caller: user,
    );
    if (sent) say('البلاغ رجع للفني.', 'The report went back to the technician.');
  }

  Future<void> reopenWorkOrder(UserModel user, String reason) async {
    final say = _speaker();
    final sent = await _orders.reopenWorkOrder(
      workOrder.id,
      reason: reason,
      caller: user,
    );
    if (sent) say('البلاغ اتفتح تاني.', 'The report is open again.');
  }

  Future<bool> _test(UserModel user, String outcome, String? comments) async {
    final orders = _orders;
    final machines = context.read<MachineCubit>();
    final sent = await orders.confirmTestRun(
      workOrder.id,
      caller: user,
      outcome: outcome,
      comments: comments,
    );
    if (!sent) return false;
    if (outcome != 'fixed') {
      await machines.updateMachineStatus(
        workOrder.machineId,
        MachineStatus.underRepair,
      );
    } else if (!_hasAnotherBreakdown(orders.state)) {
      await machines.updateMachineStatus(
        workOrder.machineId,
        MachineStatus.running,
      );
    }
    return true;
  }

  bool _hasAnotherBreakdown(WorkOrderState state) =>
      state is WorkOrderLoaded &&
      state.allWorkOrders.any(
        (w) =>
            w.machineId == workOrder.machineId &&
            w.id != workOrder.id &&
            w.type == WorkOrderType.breakdown &&
            w.status != WorkOrderStatus.verifiedClosed,
      );

  /// Taken before the first wait: the page may be gone when the answer comes.
  void Function(String ar, String en) _speaker() {
    final messenger = ScaffoldMessenger.of(context);
    final isAr = context.isArabic;
    final color = CmmsColors.of(context).success;
    return (ar, en) => messenger.showSnackBar(
          SnackBar(
            content: Text(isAr ? ar : en),
            behavior: SnackBarBehavior.floating,
            backgroundColor: color,
          ),
        );
  }
}

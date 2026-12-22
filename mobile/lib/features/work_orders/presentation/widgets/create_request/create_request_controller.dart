import 'package:flutter/material.dart';
import '../../../../../core/design/cmms_colors.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../../core/chronology/event_chronology.dart';
import '../../../../../core/di/service_locator.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/sync/outbox/outbox_local_data_source.dart';
import '../../../../../core/sync/outbox/outbox_sync_engine.dart';
import '../../../data/datasources/work_order_outbox_factory.dart';
import '../../../../assets/domain/enums/machine_status.dart';
import '../../../../assets/domain/models/machine_model.dart';
import '../../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../domain/enums/priority.dart';
import '../../../domain/enums/work_order_status.dart';
import '../../../domain/enums/work_order_type.dart';
import '../../../domain/models/work_order_model.dart';
import '../../../../auth/domain/enums/user_role.dart';
import '../../../../auth/presentation/cubit/auth_cubit.dart';
import '../../cubit/work_order_cubit.dart';
import '../../screens/work_order_detail_screen.dart';

/// Creates the report, sends its photos, then opens it so the sender can follow it.
class CreateRequestController {
  static Future<bool> submitRequest({
    required BuildContext context,
    required MachineModel machine,
    required String title,
    String description = '',
    required WorkOrderType selectedType,
    required Priority selectedPriority,
    List<String> selectedCategories = const [],
    String? voiceNoteLocalPath,
    List<String> photoLocalPaths = const [],
    String? workOrderId,
  }) async {
    final currentUser = context.read<AuthCubit>().currentUser;
    if (currentUser != null && currentUser.role.isProductionSide) {
      if (!currentUser.canActOnMachine(machine)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: CmmsColors.of(context).danger,
            duration: const Duration(seconds: 4),
            content: Row(
              children: [
                const Icon(Icons.shield_outlined, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.tr('operator_machine_permission_denied'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        );
        return false;
      }
    }

    final chrono = EventChronology.now();
    final effectiveId = workOrderId ?? const Uuid().v4();
    final newWorkOrder = WorkOrderModel(
      id: effectiveId,
      title: title.trim(),
      description: description.trim().isEmpty
          ? context.trArgs('wo_request_desc', {'code': machine.code})
          : description.trim(),
      machineId: machine.id,
      type: selectedType,
      status: WorkOrderStatus.open,
      priority: selectedPriority,
      failureCategories: selectedType == WorkOrderType.breakdown
          ? selectedCategories
          : const [],
      createdAt: chrono.recordedAtUtc,
      chronology: chrono,
      spareParts: const [],
      voiceNoteLocalPath: voiceNoteLocalPath,
    );

    final successColor = CmmsColors.of(context).success;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final workOrderCubit = context.read<WorkOrderCubit>();
    final machineCubit = context.read<MachineCubit>();
    final snackMsg = context.trArgs('wo_submitted_snack', {
      'code': machine.code,
    });

    final sent = await workOrderCubit.createWorkOrder(
      newWorkOrder,
      caller: currentUser,
    );
    // The refusal is already on screen; what was written stays in the form.
    if (!sent) return false;

    if (photoLocalPaths.isNotEmpty &&
        getIt.isRegistered<OutboxLocalDataSource>()) {
      final outbox = getIt<OutboxLocalDataSource>();
      for (final path in photoLocalPaths) {
        await outbox.enqueue(
          WorkOrderOutboxFactory.addAttachment(effectiveId, localPath: path),
        );
      }
      if (getIt.isRegistered<OutboxSyncEngine>()) {
        getIt<OutboxSyncEngine>().syncNow();
      }
    }

    if (selectedType == WorkOrderType.breakdown) {
      await machineCubit.updateMachineStatus(
        machine.id,
        MachineStatus.downtimeMaintenance,
      );
    }

    navigator.pushReplacement(
      MaterialPageRoute(
        builder: (_) => WorkOrderDetailScreen(workOrder: newWorkOrder),
      ),
    );

    messenger.showSnackBar(
      SnackBar(
        backgroundColor: successColor,
        duration: const Duration(seconds: 4),
        content: Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                snackMsg,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
    return true;
  }
}

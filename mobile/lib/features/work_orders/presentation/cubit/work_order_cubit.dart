import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'work_order_state.dart';
import '../../data/repositories/hive_work_order_repository.dart';
import '../../domain/repositories/work_order_repository.dart';
import 'package:uuid/uuid.dart';
import '../../domain/models/catalog_part.dart';
import '../../domain/models/work_order_model.dart';
import '../../domain/models/spare_part_model.dart';
import '../../domain/models/repair_step_model.dart';
import '../../domain/enums/work_order_status.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../../core/errors/security_exceptions.dart';
import '../../../../core/sync/models/sync_status.dart';
import '../../../../core/sync/realtime/supabase_realtime_sync_service.dart';
import '../../../../core/sync/delta/delta_sync_coordinator.dart';
import '../../../../core/sync/outbox/outbox_sync_engine.dart';

class WorkOrderCubit extends Cubit<WorkOrderState> {
  final WorkOrderRepository repository;
  final SupabaseRealtimeSyncService? realtimeSync;
  final DeltaSyncCoordinator? deltaSync;
  final OutboxSyncEngine? syncEngine;

  StreamSubscription<String>? _realtimeSub;
  StreamSubscription<SyncStatus>? _deltaSub;
  StreamSubscription<OutboxTerminalFailure>? _terminalFailureSub;

  WorkOrderCubit(
    this.repository, {
    this.realtimeSync,
    this.deltaSync,
    this.syncEngine,
  }) : super(WorkOrderInitial()) {
    _initSyncSubscriptions();
  }

  void _initSyncSubscriptions() {
    _realtimeSub = realtimeSync?.onRealtimeChange.listen((event) {
      if (event.startsWith('work_orders:')) {
        loadWorkOrders(silent: true);
      }
    });

    _deltaSub = deltaSync?.statusStream.listen((status) {
      if (status.state == SyncState.success) {
        loadWorkOrders(silent: true);
      }
    });

    _terminalFailureSub = syncEngine?.terminalFailureStream.listen((failure) {
      if (failure.command.commandType.endsWith('_work_order') ||
          failure.command.commandType.endsWith('_part') ||
          failure.command.commandType.contains('test_run')) {
        emit(
          WorkOrderError(
            failure.userMessage,
            previousWorkOrders: _currentOrders,
          ),
        );
        loadWorkOrders(silent: true);
      }
    });
  }

  Future<void> loadWorkOrders({bool silent = false}) async {
    final previousOrders = state is WorkOrderLoaded
        ? (state as WorkOrderLoaded).allWorkOrders
        : <WorkOrderModel>[];

    if (!silent) {
      emit(WorkOrderLoading());
    }
    try {
      final all = await repository.getAllWorkOrders();
      final active = all.where((w) => w.status.isActive).toList();
      emit(WorkOrderLoaded(allWorkOrders: all, activeWorkOrders: active));
    } catch (e) {
      emit(
        WorkOrderError(
          'Failed to load work orders: ${e.toString()}',
          previousWorkOrders: previousOrders,
        ),
      );
    }
  }

  List<WorkOrderModel> get _currentOrders {
    if (state is WorkOrderLoaded) {
      return (state as WorkOrderLoaded).allWorkOrders;
    } else if (state is WorkOrderError) {
      return (state as WorkOrderError).previousWorkOrders;
    }
    return const [];
  }

  Future<void> createWorkOrder(
    WorkOrderModel workOrder, {
    UserModel? caller,
  }) async {
    try {
      await repository.createWorkOrder(workOrder, caller: caller);
      await loadWorkOrders(silent: true);
    } on SecurityException catch (e) {
      emit(WorkOrderError(e.message, previousWorkOrders: _currentOrders));
    } catch (e) {
      emit(
        WorkOrderError(
          'Failed to create work order: ${e.toString()}',
          previousWorkOrders: _currentOrders,
        ),
      );
    }
  }

  Future<void> updateWorkOrderStatus(
    String workOrderId,
    WorkOrderStatus status, {
    UserModel? caller,
  }) async {
    try {
      await repository.updateWorkOrderStatus(
        workOrderId,
        status,
        caller: caller,
      );
      await loadWorkOrders(silent: true);
    } on SecurityException catch (e) {
      emit(WorkOrderError(e.message, previousWorkOrders: _currentOrders));
    } catch (e) {
      emit(
        WorkOrderError(
          'Failed to update status: ${e.toString()}',
          previousWorkOrders: _currentOrders,
        ),
      );
    }
  }

  Future<void> assignTechnician(
    String workOrderId,
    String technicianId,
    String supervisorId, {
    UserModel? caller,
    String? technicianName,
  }) async {
    try {
      await repository.assignTechnician(
        workOrderId,
        technicianId,
        supervisorId,
        caller: caller,
        technicianName: technicianName,
      );
      await loadWorkOrders(silent: true);
    } on SecurityException catch (e) {
      emit(WorkOrderError(e.message, previousWorkOrders: _currentOrders));
    } catch (e) {
      emit(
        WorkOrderError(
          'Failed to assign technician: ${e.toString()}',
          previousWorkOrders: _currentOrders,
        ),
      );
    }
  }

  Future<void> startRepair(
    String workOrderId, {
    required UserModel caller,
  }) async {
    try {
      await repository.startRepair(workOrderId, caller: caller);
      await loadWorkOrders(silent: true);
    } on SecurityException catch (e) {
      emit(WorkOrderError(e.message, previousWorkOrders: _currentOrders));
    } catch (e) {
      emit(
        WorkOrderError(
          'Failed to start repair: ${e.toString()}',
          previousWorkOrders: _currentOrders,
        ),
      );
    }
  }

  /// Self-assigns a maintenance lead and starts repair in one tap (two
  /// sequential outbox commands: assign_work_order then start_work_order).
  Future<void> selfAssignAndStart(
    String workOrderId, {
    required UserModel caller,
  }) async {
    try {
      await repository.assignTechnician(
        workOrderId,
        caller.id,
        caller.id,
        caller: caller,
        technicianName: caller.name,
      );
      await repository.startRepair(workOrderId, caller: caller);
      await loadWorkOrders(silent: true);
    } on SecurityException catch (e) {
      emit(WorkOrderError(e.message, previousWorkOrders: _currentOrders));
    } catch (e) {
      emit(
        WorkOrderError(
          'Failed to self-assign and start: ${e.toString()}',
          previousWorkOrders: _currentOrders,
        ),
      );
    }
  }

  Future<void> addSparePart(
    String workOrderId,
    SparePartModel sparePart, {
    UserModel? caller,
    String? sparePartId,
    double? exactQuantity,
  }) async {
    try {
      await repository.addSparePart(
        workOrderId,
        sparePart,
        caller: caller,
        sparePartId: sparePartId,
        exactQuantity: exactQuantity,
      );
      await loadWorkOrders(silent: true);
    } on SecurityException catch (e) {
      emit(WorkOrderError(e.message, previousWorkOrders: _currentOrders));
    } catch (e) {
      emit(
        WorkOrderError(
          'Failed to add spare part: ${e.toString()}',
          previousWorkOrders: _currentOrders,
        ),
      );
    }
  }

  Future<void> addSpareParts(
    String workOrderId,
    List<({CatalogPart part, double qty})> items, {
    UserModel? caller,
  }) async {
    if (items.isEmpty) return;
    try {
      const uuid = Uuid();
      for (final item in items) {
        final model = SparePartModel(
          id: uuid.v4(),
          partNumber: item.part.code,
          name: item.part.name,
          quantityUsed: item.qty.ceil(),
          unitCost: item.part.unitCost,
        );
        await repository.addSparePart(
          workOrderId,
          model,
          caller: caller,
          sparePartId: item.part.id,
          exactQuantity: item.qty,
        );
      }
      await loadWorkOrders(silent: true);
    } on SecurityException catch (e) {
      emit(WorkOrderError(e.message, previousWorkOrders: _currentOrders));
    } catch (e) {
      emit(
        WorkOrderError(
          'Failed to add spare parts: ${e.toString()}',
          previousWorkOrders: _currentOrders,
        ),
      );
    }
  }

  Future<void> completeWorkOrder(
    String workOrderId, {
    required String rootCause,
    required String actionsTaken,
    List<RepairStepModel>? repairSteps,
    String? repairVoiceUrl,
    String? failureCode,
    int? downtimeMinutes,
    UserModel? caller,
  }) async {
    try {
      await repository.completeWorkOrder(
        workOrderId,
        rootCause: rootCause,
        actionsTaken: actionsTaken,
        repairSteps: repairSteps,
        repairVoiceUrl: repairVoiceUrl,
        failureCode: failureCode,
        downtimeMinutes: downtimeMinutes,
        caller: caller,
      );
      await loadWorkOrders(silent: true);
    } on SecurityException catch (e) {
      emit(WorkOrderError(e.message, previousWorkOrders: _currentOrders));
    } catch (e) {
      emit(
        WorkOrderError(
          'Failed to complete work order: ${e.toString()}',
          previousWorkOrders: _currentOrders,
        ),
      );
    }
  }

  Future<void> setPendingParts(
    String workOrderId, {
    required String note,
    required UserModel caller,
  }) async {
    try {
      await repository.setPendingParts(workOrderId, note: note, caller: caller);
      await loadWorkOrders(silent: true);
    } on SecurityException catch (e) {
      emit(WorkOrderError(e.message, previousWorkOrders: _currentOrders));
    } catch (e) {
      emit(
        WorkOrderError(
          'Failed to set pending parts: ${e.toString()}',
          previousWorkOrders: _currentOrders,
        ),
      );
    }
  }

  Future<void> resumeWorkOrder(
    String workOrderId, {
    required UserModel caller,
  }) async {
    try {
      await repository.resumeWorkOrder(workOrderId, caller: caller);
      await loadWorkOrders(silent: true);
    } on SecurityException catch (e) {
      emit(WorkOrderError(e.message, previousWorkOrders: _currentOrders));
    } catch (e) {
      emit(
        WorkOrderError(
          'Failed to resume work order: ${e.toString()}',
          previousWorkOrders: _currentOrders,
        ),
      );
    }
  }

  Future<void> rejectCompletion(
    String workOrderId, {
    required String reason,
    required UserModel caller,
  }) async {
    try {
      await repository.rejectCompletion(
        workOrderId,
        reason: reason,
        caller: caller,
      );
      await loadWorkOrders(silent: true);
    } on SecurityException catch (e) {
      emit(WorkOrderError(e.message, previousWorkOrders: _currentOrders));
    } catch (e) {
      emit(
        WorkOrderError(
          'Failed to reject completion: ${e.toString()}',
          previousWorkOrders: _currentOrders,
        ),
      );
    }
  }

  Future<void> reopenWorkOrder(
    String workOrderId, {
    required String reason,
    required UserModel caller,
  }) async {
    try {
      await repository.reopenWorkOrder(
        workOrderId,
        reason: reason,
        caller: caller,
      );
      await loadWorkOrders(silent: true);
    } on SecurityException catch (e) {
      emit(WorkOrderError(e.message, previousWorkOrders: _currentOrders));
    } catch (e) {
      emit(
        WorkOrderError(
          'Failed to reopen work order: ${e.toString()}',
          previousWorkOrders: _currentOrders,
        ),
      );
    }
  }

  Future<void> confirmTestRun(
    String workOrderId, {
    required UserModel caller,
    String outcome = 'fixed',
    String? comments,
    int? confirmedDowntimeMinutes,
  }) async {
    try {
      await repository.confirmTestRun(
        workOrderId,
        caller: caller,
        outcome: outcome,
        comments: comments,
        confirmedDowntimeMinutes: confirmedDowntimeMinutes,
      );
      await loadWorkOrders(silent: true);
    } on SecurityException catch (e) {
      emit(WorkOrderError(e.message, previousWorkOrders: _currentOrders));
    } catch (e) {
      emit(
        WorkOrderError(
          'Failed to confirm test run: ${e.toString()}',
          previousWorkOrders: _currentOrders,
        ),
      );
    }
  }

  Future<void> approveAndClose(
    String workOrderId, {
    required UserModel caller,
  }) async {
    try {
      await repository.approveAndClose(workOrderId, caller: caller);
      await loadWorkOrders(silent: true);
    } on SecurityException catch (e) {
      emit(WorkOrderError(e.message, previousWorkOrders: _currentOrders));
    } catch (e) {
      emit(
        WorkOrderError(
          'Failed to approve and close: ${e.toString()}',
          previousWorkOrders: _currentOrders,
        ),
      );
    }
  }

  Future<void> acknowledgeWorkOrder(
    String workOrderId, {
    required UserModel caller,
  }) async {
    if (!caller.role.isMaintenanceLead) return;
    final repo = repository;
    if (repo is HiveWorkOrderRepository) {
      try {
        await repo.acknowledgeWorkOrder(workOrderId, caller: caller);
        await loadWorkOrders(silent: true);
      } catch (_) {
        // Non-blocking: receipt stamping must never interrupt viewing.
      }
    }
  }

  @override
  Future<void> close() {
    _realtimeSub?.cancel();
    _deltaSub?.cancel();
    _terminalFailureSub?.cancel();
    return super.close();
  }
}

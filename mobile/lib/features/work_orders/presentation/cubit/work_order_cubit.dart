import 'dart:async';
import 'package:flutter/foundation.dart';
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
import '../../../../core/errors/friendly_error.dart';
import '../../../../core/sync/models/sync_status.dart';
import '../../../../core/sync/realtime/supabase_realtime_sync_service.dart';
import '../../../../core/sync/delta/delta_sync_coordinator.dart';
import '../../../../core/sync/outbox/command_error_classifier.dart';
import '../../../../core/sync/outbox/outbox_command.dart';
import '../../../../core/sync/outbox/outbox_sync_engine.dart';

class WorkOrderCubit extends Cubit<WorkOrderState> {
  final WorkOrderRepository repository;
  final SupabaseRealtimeSyncService? realtimeSync;
  final DeltaSyncCoordinator? deltaSync;
  final OutboxSyncEngine? syncEngine;

  StreamSubscription<String>? _realtimeSub;
  StreamSubscription<SyncStatus>? _deltaSub;
  StreamSubscription<OutboxTerminalFailure>? _terminalFailureSub;
  StreamSubscription<int>? _pendingSub;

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
      emit(
        WorkOrderError(
          failure.message(false),
          messageAr: failure.message(true),
          unsent: failure.canRetry ? failure.command : null,
          previousWorkOrders: _currentOrders,
        ),
      );
      loadWorkOrders(silent: true);
    });

    // Something may have been queued or gone through: the order may look different now.
    _pendingSub = syncEngine?.pendingCountStream.listen(
      (_) => loadWorkOrders(silent: true),
    );
  }

  /// Sends a change again that never reached the server.
  Future<void> sendAgain(OutboxCommand command) async =>
      syncEngine?.retry(command);

  /// Reads one order from the server, for changes that did not go through the queue.
  Future<void> refreshOrder(String workOrderId) async {
    await repository.refreshWorkOrder(workOrderId);
    await loadWorkOrders(silent: true);
  }

  Future<void> loadWorkOrders({bool silent = false}) async {
    if (isClosed) return;
    final previousOrders = _currentOrders;
    if (!silent) emit(WorkOrderLoading());
    try {
      final all = await repository.getAllWorkOrders();
      if (isClosed) return;
      final active = all.where((w) => w.status.isActive).toList();
      emit(WorkOrderLoaded(allWorkOrders: all, activeWorkOrders: active));
    } catch (e) {
      debugPrint('⚠️ Failed to load work orders: $e');
      if (isClosed) return;
      emit(
        WorkOrderError(
          'The work orders could not be read. Try again.',
          messageAr: 'مقدرناش نفتح البلاغات. جرّب تاني.',
          previousWorkOrders: previousOrders,
        ),
      );
    }
  }

  List<WorkOrderModel> get _currentOrders => switch (state) {
        WorkOrderLoaded(:final allWorkOrders) => allWorkOrders,
        WorkOrderError(:final previousWorkOrders) => previousWorkOrders,
        _ => const [],
      };

  /// Does [action] and says whether it went through (sent, or waiting in the
  /// queue). A refusal is told in plain words and the orders stay on screen.
  Future<bool> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      debugPrint('⚠️ Work order action refused: $e');
      if (isClosed) return false;
      final known = CommandErrorClassifier.classify(e);
      String text(bool isArabic) =>
          known.isRetryable ? friendlyError(e, isArabic) : known.message(isArabic);
      emit(
        WorkOrderError(
          text(false),
          messageAr: text(true),
          previousWorkOrders: _currentOrders,
        ),
      );
      await loadWorkOrders(silent: true);
      return false;
    }
    await loadWorkOrders(silent: true);
    return true;
  }

  Future<bool> createWorkOrder(
    WorkOrderModel workOrder, {
    UserModel? caller,
  }) =>
      _run(
        () => repository.createWorkOrder(workOrder, caller: caller),
      );

  Future<bool> updateWorkOrderStatus(
    String workOrderId,
    WorkOrderStatus status, {
    UserModel? caller,
  }) =>
      _run(
        () => repository.updateWorkOrderStatus(
          workOrderId,
          status,
          caller: caller,
        ),
      );

  Future<bool> assignTechnician(
    String workOrderId,
    String technicianId,
    String supervisorId, {
    UserModel? caller,
    String? technicianName,
  }) =>
      _run(
        () => repository.assignTechnician(
          workOrderId,
          technicianId,
          supervisorId,
          caller: caller,
          technicianName: technicianName,
        ),
      );

  Future<bool> startRepair(
    String workOrderId, {
    required UserModel caller,
  }) =>
      _run(
        () => repository.startRepair(workOrderId, caller: caller),
      );

  /// Self-assigns a maintenance lead and starts repair in one tap (two
  /// sequential outbox commands: assign_work_order then start_work_order).
  Future<bool> selfAssignAndStart(
    String workOrderId, {
    required UserModel caller,
  }) =>
      _run(() async {
        await repository.assignTechnician(
          workOrderId,
          caller.id,
          caller.id,
          caller: caller,
          technicianName: caller.name,
        );
        await repository.startRepair(workOrderId, caller: caller);
      });

  Future<bool> addSparePart(
    String workOrderId,
    SparePartModel sparePart, {
    UserModel? caller,
    String? sparePartId,
  }) =>
      _run(
        () => repository.addSparePart(
          workOrderId,
          sparePart,
          caller: caller,
          sparePartId: sparePartId,
        ),
      );

  Future<bool> addSpareParts(
    String workOrderId,
    List<({CatalogPart part, double qty})> items, {
    UserModel? caller,
  }) =>
      _run(() async {
        const uuid = Uuid();
        for (final item in items) {
          await repository.addSparePart(
            workOrderId,
            SparePartModel(
              id: uuid.v4(),
              partNumber: item.part.code,
              name: item.part.name,
              quantityUsed: item.qty,
              unitCost: item.part.unitCost,
            ),
            caller: caller,
            sparePartId: item.part.id,
          );
        }
      });

  Future<bool> completeWorkOrder(
    String workOrderId, {
    required String rootCause,
    required String actionsTaken,
    List<RepairStepModel>? repairSteps,
    String? repairVoiceUrl,
    String? failureCode,
    List<String>? failureCategories,
    int? downtimeMinutes,
    UserModel? caller,
  }) =>
      _run(
        () => repository.completeWorkOrder(
          workOrderId,
          rootCause: rootCause,
          actionsTaken: actionsTaken,
          repairSteps: repairSteps,
          repairVoiceUrl: repairVoiceUrl,
          failureCode: failureCode,
          failureCategories: failureCategories,
          downtimeMinutes: downtimeMinutes,
          caller: caller,
        ),
      );

  Future<bool> setPendingParts(
    String workOrderId, {
    required String note,
    String reason = 'spare_part',
    required UserModel caller,
  }) =>
      _run(
        () => repository.setPendingParts(workOrderId, note: note, reason: reason, caller: caller),
      );

  Future<bool> resumeWorkOrder(
    String workOrderId, {
    required UserModel caller,
  }) =>
      _run(
        () => repository.resumeWorkOrder(workOrderId, caller: caller),
      );

  Future<bool> rejectCompletion(
    String workOrderId, {
    required String reason,
    required UserModel caller,
  }) =>
      _run(
        () => repository.rejectCompletion(
          workOrderId,
          reason: reason,
          caller: caller,
        ),
      );

  Future<bool> reopenWorkOrder(
    String workOrderId, {
    required String reason,
    required UserModel caller,
  }) =>
      _run(
        () => repository.reopenWorkOrder(
          workOrderId,
          reason: reason,
          caller: caller,
        ),
      );

  Future<bool> confirmTestRun(
    String workOrderId, {
    required UserModel caller,
    String outcome = 'fixed',
    String? comments,
    int? confirmedDowntimeMinutes,
  }) =>
      _run(
        () => repository.confirmTestRun(
          workOrderId,
          caller: caller,
          outcome: outcome,
          comments: comments,
          confirmedDowntimeMinutes: confirmedDowntimeMinutes,
        ),
      );

  Future<bool> approveAndClose(
    String workOrderId, {
    required UserModel caller,
  }) =>
      _run(
        () => repository.approveAndClose(workOrderId, caller: caller),
      );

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
    _pendingSub?.cancel();
    return super.close();
  }
}

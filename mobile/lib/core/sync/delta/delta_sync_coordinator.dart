import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../network/server_clock.dart';
import '../../database/hive_boxes.dart';
import '../../departments/department_catalog.dart';
import '../../factories/factory_catalog.dart';
import '../models/sync_status.dart';
import '../outbox/outbox_local_data_source.dart';
import '../../../features/work_orders/domain/models/work_order_model.dart';
import '../../../features/work_orders/data/datasources/work_order_remote_data_source.dart';
import '../../../features/downtime/domain/models/downtime_log_model.dart';
import '../../../features/downtime/data/datasources/downtime_remote_data_source.dart';
import '../../../features/assets/domain/models/machine_model.dart';
import '../../../features/assets/data/datasources/machine_remote_data_source.dart';

/// Coordinates incremental and full pull synchronization using server timestamps,
/// with defense-in-depth auth checking and optimistic local state protection.
class DeltaSyncCoordinator {
  /// In the server's time. The mark of older versions was in the phone's own, so it is not taken over.
  static const _cursorKey = 'last_pull_server_time';
  static const _overlap = Duration(minutes: 2);

  final WorkOrderRemoteDataSource _workOrderRemote;
  final DowntimeRemoteDataSource _downtimeRemote;
  final MachineRemoteDataSource _machineRemote;
  final OutboxLocalDataSource _outboxLocal;

  final _statusController = StreamController<SyncStatus>.broadcast();
  SyncStatus _currentStatus = const SyncStatus();

  DeltaSyncCoordinator({
    required WorkOrderRemoteDataSource workOrderRemote,
    required DowntimeRemoteDataSource downtimeRemote,
    required MachineRemoteDataSource machineRemote,
    required OutboxLocalDataSource outboxLocal,
  })  : _workOrderRemote = workOrderRemote,
        _downtimeRemote = downtimeRemote,
        _machineRemote = machineRemote,
        _outboxLocal = outboxLocal;

  Box get _settingsBox => Hive.box(HiveBoxes.settingsBox);

  Stream<SyncStatus> get statusStream => _statusController.stream;
  SyncStatus get currentStatus => _currentStatus;

  void _emitStatus(SyncStatus status) {
    _currentStatus = status;
    _statusController.add(status);
  }

  bool _hasActiveAuthSession() {
    try {
      return Supabase.instance.client.auth.currentSession != null;
    } catch (_) {
      return false;
    }
  }

  /// Initial or full synchronization. Fetches complete sets if cursor is empty
  /// or when [forceFull] is true.
  Future<void> initialSync({bool forceFull = false}) async {
    if (!_hasActiveAuthSession()) {
      debugPrint('🛡️ DeltaSyncCoordinator: skipping initialSync (no active auth session)');
      return;
    }

    final pendingCount = await _outboxLocal.getPendingCount();
    _emitStatus(_currentStatus.copyWith(
      state: SyncState.syncing,
      isInitialSync: true,
      pendingOutboxCount: pendingCount,
      message: 'جاري مزامنة بيانات المصنع...',
    ));

    final rawCursor = _settingsBox.get(_cursorKey) as String?;
    // Orders kept on the phone from before orders had codes are read again once.
    final missingCodes = Hive.box<WorkOrderModel>(HiveBoxes.workOrdersBox).values.any((wo) => wo.code == null);
    final isFirstRun = rawCursor == null || forceFull || missingCodes;
    // Taken before asking: what changes meanwhile is asked for next time.
    final nowUtc = ServerClock.now();

    try {
      if (isFirstRun) {
        debugPrint('📥 DeltaSyncCoordinator: running full initial sync from Supabase');
        await Future.wait([
          _syncFactories(),
          _fullSyncMachines(),
          _syncDepartments(),
          _syncMyMachineAssignments(),
          _fullSyncWorkOrders().then((_) => _dropOrdersNotOnServer(Hive.box<WorkOrderModel>(HiveBoxes.workOrdersBox))),
          _syncDowntimeDelta(DateTime.now().toUtc().subtract(const Duration(days: 60))),
        ]).timeout(const Duration(seconds: 8));
      } else {
        final cursor = DateTime.parse(rawCursor).subtract(_overlap);
        await Future.wait([
          _syncFactories(),
          _syncWorkOrdersDelta(cursor),
          _syncDowntimeDelta(cursor),
          _syncMachinesDelta(cursor),
          _syncDepartments(),
          _syncMyMachineAssignments(),
        ]).timeout(const Duration(seconds: 8));
      }

      await _settingsBox.put(_cursorKey, nowUtc.toIso8601String());

      _emitStatus(_currentStatus.copyWith(
        state: SyncState.success,
        lastSyncedAt: nowUtc,
        isInitialSync: false,
        message: 'تمت المزامنة بنجاح',
      ));
      debugPrint('✅ DeltaSyncCoordinator: initialSync completed successfully');
    } catch (e) {
      debugPrint('⚠️ DeltaSyncCoordinator error during initialSync: $e');
      _emitStatus(_currentStatus.copyWith(
        state: SyncState.error,
        isInitialSync: false,
        message: 'فشلت المزامنة: $e',
      ));
    }
  }

  /// Incremental pull sync using server timestamp cursor.
  Future<void> syncDeltas() async {
    if (!_hasActiveAuthSession()) {
      debugPrint('🛡️ DeltaSyncCoordinator: skipping syncDeltas (no active auth session)');
      return;
    }

    final nowUtc = ServerClock.now();
    final rawCursor = _settingsBox.get(_cursorKey) as String?;

    if (rawCursor == null) {
      return initialSync(forceFull: true);
    }

    final cursor = DateTime.parse(rawCursor).subtract(_overlap);
    final pendingCount = await _outboxLocal.getPendingCount();

    _emitStatus(_currentStatus.copyWith(
      state: SyncState.syncing,
      pendingOutboxCount: pendingCount,
      message: 'جاري تحديث البيانات...',
    ));

    debugPrint('📥 DeltaSyncCoordinator: pulling deltas modified after ${cursor.toIso8601String()}');

    try {
      await Future.wait([
        _syncFactories(),
        _syncWorkOrdersDelta(cursor),
        _syncDowntimeDelta(cursor),
        _syncMachinesDelta(cursor),
        _syncDepartments(),
        _syncMyMachineAssignments(),
      ]).timeout(const Duration(seconds: 8));

      await _settingsBox.put(_cursorKey, nowUtc.toIso8601String());

      _emitStatus(_currentStatus.copyWith(
        state: SyncState.success,
        lastSyncedAt: nowUtc,
        message: 'تم التحديث بنجاح',
      ));
      debugPrint('✅ DeltaSyncCoordinator: deltas reconciled successfully');
    } catch (e) {
      debugPrint('⚠️ DeltaSyncCoordinator error during pull sync: $e');
      _emitStatus(_currentStatus.copyWith(
        state: SyncState.error,
        message: 'خطأ أثناء المزامنة: $e',
      ));
    }
  }

  Future<void> _fullSyncMachines() async {
    final remoteMachines = await _machineRemote.fetchMachines();

    final box = Hive.box<MachineModel>(HiveBoxes.machinesBox);
    final remoteIds = <String>{};
    for (final remoteMachine in remoteMachines) {
      remoteIds.add(remoteMachine.id);
      final hasDirtyLocal =
          await _outboxLocal.hasPendingForAggregate(remoteMachine.id);
      if (hasDirtyLocal) {
        debugPrint('🛡️ Preserving optimistic local state for Machine ${remoteMachine.id}');
        continue;
      }
      await box.put(remoteMachine.id, remoteMachine);
    }

    // Reconcile: remove any cached machine whose id is no longer on the server.
    final staleIds = box.keys
        .where((k) => k is String && !remoteIds.contains(k))
        .cast<String>()
        .toList();
    for (final id in staleIds) {
      final hasDirtyLocal = await _outboxLocal.hasPendingForAggregate(id);
      if (hasDirtyLocal) continue;
      await box.delete(id);
      debugPrint('🗑️ Reconciled deleted Machine $id from Hive cache');
    }
  }

  Future<void> _syncDepartments() async {
    final rows = await _machineRemote.fetchDepartments();
    if (rows.isEmpty) return;
    await DepartmentCatalog.replaceAll(rows);
  }

  Future<void> _syncFactories() async {
    final rows = await _machineRemote.fetchFactories();
    if (rows.isEmpty) return;
    await FactoryCatalog.replaceAll(rows);
  }

  Future<void> _syncMyMachineAssignments() async {
    try {
      final uid = Supabase.instance.client.auth.currentUser?.id;
      if (uid == null || uid.isEmpty) return;
      final machineIds = await _machineRemote.fetchMyMachineAssignments(uid);
      if (Hive.isBoxOpen(HiveBoxes.userMachineAssignmentsBox)) {
        await Hive.box(HiveBoxes.userMachineAssignmentsBox).put(uid, machineIds);
      }
    } catch (_) {}
  }

  Future<void> _fullSyncWorkOrders() async {
    final remoteOrders = await _workOrderRemote.fetchWorkOrders();
    final box = Hive.box<WorkOrderModel>(HiveBoxes.workOrdersBox);
    for (final remoteWo in remoteOrders) {
      final hasDirtyLocal =
          await _outboxLocal.hasPendingForAggregate(remoteWo.id);
      if (hasDirtyLocal) {
        debugPrint('🛡️ Preserving optimistic local state for WorkOrder ${remoteWo.id}');
        continue;
      }
      await box.put(remoteWo.id, remoteWo);
    }
  }

  Future<void> _syncWorkOrdersDelta(DateTime cursor) async {
    final deltas = await _workOrderRemote.fetchModifiedAfter(cursor);
    final box = Hive.box<WorkOrderModel>(HiveBoxes.workOrdersBox);
    for (final remoteWo in deltas) {
      final hasDirtyLocal =
          await _outboxLocal.hasPendingForAggregate(remoteWo.id);
      if (hasDirtyLocal) {
        debugPrint('🛡️ Preserving optimistic local state for WorkOrder ${remoteWo.id}');
        continue;
      }
      await box.put(remoteWo.id, remoteWo);
    }
    if (await _dropOrdersNotOnServer(box)) await _fullSyncWorkOrders();
  }

  /// Orders deleted on the server, or given to someone else, leave the phone.
  /// Returns true when the server has orders this phone has never received.
  Future<bool> _dropOrdersNotOnServer(Box<WorkOrderModel> box) async {
    final source = _workOrderRemote;
    if (source is! WorkOrderIdSource) return false;
    final visible = await (source as WorkOrderIdSource).fetchVisibleIds();
    // A report sent a moment ago may be newer than the list just read.
    final settled = DateTime.now().subtract(const Duration(minutes: 5));
    for (final wo in box.values.toList()) {
      if (visible.contains(wo.id) || wo.createdAt.isAfter(settled)) continue;
      if (await _outboxLocal.hasPendingForAggregate(wo.id)) continue;
      await box.delete(wo.id);
    }
    return visible.any((id) => !box.containsKey(id));
  }

  Future<void> _syncDowntimeDelta(DateTime cursor) async {
    final deltas = await _downtimeRemote.fetchModifiedAfter(cursor);
    if (deltas.isEmpty) return;

    final box = Hive.box<DowntimeLogModel>(HiveBoxes.downtimeLogsBox);
    for (final remoteLog in deltas) {
      final hasDirtyLocal =
          await _outboxLocal.hasPendingForAggregate(remoteLog.id);
      if (hasDirtyLocal) {
        debugPrint('🛡️ Preserving optimistic local state for Downtime ${remoteLog.id}');
        continue;
      }
      await box.put(remoteLog.id, remoteLog);
    }
  }

  Future<void> _syncMachinesDelta(DateTime cursor) async {
    final deltas = await _machineRemote.fetchModifiedAfter(cursor);
    if (deltas.isEmpty) return;

    final box = Hive.box<MachineModel>(HiveBoxes.machinesBox);
    for (final remoteMachine in deltas) {
      final hasDirtyLocal =
          await _outboxLocal.hasPendingForAggregate(remoteMachine.id);
      if (hasDirtyLocal) {
        debugPrint('🛡️ Preserving optimistic local state for Machine ${remoteMachine.id}');
        continue;
      }
      await box.put(remoteMachine.id, remoteMachine);
    }
  }

  void dispose() {
    _statusController.close();
  }
}

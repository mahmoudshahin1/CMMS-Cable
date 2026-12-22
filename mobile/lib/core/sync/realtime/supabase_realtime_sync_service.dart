import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../auth/idle_timeout_service.dart';
import '../../config/app_config.dart';
import '../../database/hive_boxes.dart';
import '../../departments/department_catalog.dart';
import '../../factories/factory_catalog.dart';
import '../outbox/outbox_local_data_source.dart';
import '../../../features/work_orders/domain/models/work_order_model.dart';
import '../../../features/work_orders/data/datasources/work_order_remote_mapper.dart';
import '../../../features/assets/domain/models/machine_model.dart';
import '../../../features/assets/data/datasources/machine_remote_mapper.dart';
import '../../../features/downtime/domain/models/downtime_log_model.dart';
import '../../../features/downtime/data/datasources/downtime_remote_mapper.dart';

import '../network/network_connectivity_checker.dart';
import '../delta/delta_sync_coordinator.dart';

/// Manages Supabase Realtime subscriptions and reconciles live events into Hive
/// with JWT refresh handling, conflict guards, and clean lifecycle management.
class SupabaseRealtimeSyncService {
  final SupabaseClient _client;
  final OutboxLocalDataSource _outboxLocal;
  final NetworkConnectivityChecker? _networkChecker;
  final DeltaSyncCoordinator? _deltaSyncCoordinator;

  RealtimeChannel? _channel;
  final _changeEventController = StreamController<String>.broadcast();
  StreamSubscription<bool>? _netSub;
  StreamSubscription<AuthState>? _authSub;

  SupabaseRealtimeSyncService({
    SupabaseClient? client,
    required OutboxLocalDataSource outboxLocal,
    NetworkConnectivityChecker? networkChecker,
    DeltaSyncCoordinator? deltaSyncCoordinator,
  })  : _client = client ?? Supabase.instance.client,
        _outboxLocal = outboxLocal,
        _networkChecker = networkChecker,
        _deltaSyncCoordinator = deltaSyncCoordinator {
    _initConnectivityCatchUp();
    _initAuthListener();
  }

  void _initConnectivityCatchUp() {
    _netSub = _networkChecker?.onConnectivityChanged.listen((isOnline) {
      if (isOnline) {
        debugPrint('🌐 Network restored: re-subscribing realtime and triggering delta catch-up');
        reconnectWithAuth();
        _deltaSyncCoordinator?.syncDeltas();
        unawaited(IdleTimeoutService.instance.refreshFromServer());
      }
    });
  }

  void _initAuthListener() {
    try {
      _authSub = _client.auth.onAuthStateChange.listen((data) {
        if (data.event == AuthChangeEvent.tokenRefreshed && data.session != null) {
          debugPrint('🔄 SupabaseRealtime: token refreshed, updating realtime auth');
          _client.realtime.setAuth(data.session!.accessToken);
        }
      });
    } catch (_) {
      // In mock/test environments Supabase auth might be offline
    }
  }

  Stream<String> get onRealtimeChange => _changeEventController.stream;

  void reconnectWithAuth() {
    unsubscribeAll();
    subscribe();
  }

  void subscribe() {
    if (_channel != null) return;

    final session = _client.auth.currentSession;
    if (session == null) {
      debugPrint('🛡️ SupabaseRealtimeSyncService: postpone subscribe (no active session)');
      return;
    }

    _channel = _client.channel('cmms-factory-realtime');

    // 1. Listen to work_orders
    _channel!.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'work_orders',
      callback: (payload) => _handleWorkOrderChange(payload),
    );

    // 2. Listen to machines
    _channel!.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'machines',
      callback: (payload) => _handleMachineChange(payload),
    );

    // 3. Listen to downtime_logs
    _channel!.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'downtime_logs',
      callback: (payload) => _handleDowntimeChange(payload),
    );

    // 4. Listen to factory_departments
    _channel!.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'factory_departments',
      callback: (payload) => _handleDepartmentChange(payload),
    );

    // 5. Listen to app_settings (everything the admin sets)
    _channel!.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'app_settings',
      callback: (payload) => _handleAppSettingsChange(payload),
    );

    // 6. Listen to factories
    _channel!.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'factories',
      callback: (payload) => _handleFactoryChange(payload),
    );

    // 7. Listen to user_machine_assignments for current user
    _channel!.onPostgresChanges(
      event: PostgresChangeEvent.all,
      schema: 'public',
      table: 'user_machine_assignments',
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'user_id',
        value: session.user.id,
      ),
      callback: (payload) => _handleMachineAssignmentChange(payload, session.user.id),
    );

    _channel!.subscribe((status, [error]) {
      debugPrint('📡 SupabaseRealtime subscription status: $status (error: $error)');
    });
  }

  Future<void> _handleWorkOrderChange(PostgresChangePayload payload) async {
    final record = payload.newRecord;
    if (record.isEmpty) return;

    final id = record['id'] as String?;
    if (id == null) return;

    final isDirtyLocal = await _outboxLocal.hasPendingForAggregate(id);
    if (isDirtyLocal) {
      debugPrint('🛡️ Realtime: ignoring server update for locally dirty WorkOrder $id');
      return;
    }

    try {
      final box = Hive.box<WorkOrderModel>(HiveBoxes.workOrdersBox);
      final existing = box.get(id);

      // The live row has no parts and no history; the phone keeps its own.
      final updated = WorkOrderRemoteMapper.fromSupabaseRow(record).copyWith(
        spareParts: existing?.spareParts,
        activityLogs: existing?.activityLogs,
        voiceNoteLocalPath: existing?.voiceNoteLocalPath,
      );

      await box.put(id, updated);
      _changeEventController.add('work_orders:$id');
    } catch (e) {
      debugPrint('⚠️ Error parsing realtime work order: $e');
    }
  }

  Future<void> _handleMachineChange(PostgresChangePayload payload) async {
    if (payload.eventType == PostgresChangeEvent.delete) {
      final oldRec = payload.oldRecord;
      final id = (oldRec['id'] as String?) ?? (oldRec['code'] as String?);
      if (id == null || id.isEmpty) return;

      final isDirtyLocal = await _outboxLocal.hasPendingForAggregate(id);
      if (isDirtyLocal) {
        debugPrint('🛡️ Realtime: ignoring server delete for locally dirty Machine $id');
        return;
      }

      try {
        final box = Hive.box<MachineModel>(HiveBoxes.machinesBox);
        await box.delete(id);
        _changeEventController.add('machines:$id');
      } catch (e) {
        debugPrint('⚠️ Error deleting realtime machine $id: $e');
      }
      return;
    }

    final record = payload.newRecord;
    if (record.isEmpty) return;

    final id = record['id'] as String?;
    if (id == null) return;

    final isDirtyLocal = await _outboxLocal.hasPendingForAggregate(id);
    if (isDirtyLocal) {
      debugPrint('🛡️ Realtime: ignoring server update for locally dirty Machine $id');
      return;
    }

    try {
      final model = MachineRemoteMapper.fromSupabaseRow(record);
      final box = Hive.box<MachineModel>(HiveBoxes.machinesBox);
      await box.put(model.id, model);
      _changeEventController.add('machines:${model.id}');
    } catch (e) {
      debugPrint('⚠️ Error parsing realtime machine: $e');
    }
  }

  Future<void> _handleDepartmentChange(PostgresChangePayload payload) async {
    if (payload.eventType == PostgresChangeEvent.delete) {
      final code = payload.oldRecord['code'] as String?;
      if (code == null || code.trim().isEmpty) return;
      try {
        await DepartmentCatalog.deleteByCode(code);
        _changeEventController.add('departments:$code');
      } catch (e) {
        debugPrint('⚠️ Error deleting realtime department $code: $e');
      }
      return;
    }

    final record = payload.newRecord;
    if (record.isEmpty) return;
    final code = record['code'] as String?;
    if (code == null || code.trim().isEmpty) return;
    try {
      await DepartmentCatalog.upsertRow(record);
      _changeEventController.add('departments:$code');
    } catch (e) {
      debugPrint('⚠️ Error upserting realtime department $code: $e');
    }
  }

  void _handleAppSettingsChange(PostgresChangePayload payload) {
    final record = payload.newRecord;
    if (record.isEmpty) return;
    final key = record['key']?.toString();
    if (key == IdleTimeoutService.settingKey) {
      IdleTimeoutService.instance.applyRawValue(record['value']?.toString());
    } else {
      AppConfig.instance.refreshSoon();
    }
    _changeEventController.add('app_settings:$key');
  }

  Future<void> _handleFactoryChange(PostgresChangePayload payload) async {
    if (payload.eventType == PostgresChangeEvent.delete) {
      final code = payload.oldRecord['code']?.toString();
      if (code == null || code.trim().isEmpty) return;
      await FactoryCatalog.deleteByCode(code);
      _changeEventController.add('factories:$code');
      return;
    }
    final record = payload.newRecord;
    if (record.isEmpty) return;
    final code = record['code']?.toString();
    if (code == null || code.trim().isEmpty) return;
    await FactoryCatalog.upsertRow(record);
    _changeEventController.add('factories:$code');
  }

  Future<void> _handleMachineAssignmentChange(
    PostgresChangePayload payload,
    String uid,
  ) async {
    try {
      if (!Hive.isBoxOpen(HiveBoxes.userMachineAssignmentsBox)) return;
      final box = Hive.box(HiveBoxes.userMachineAssignmentsBox);
      final current = ((box.get(uid) as List?) ?? const [])
          .map((e) => e.toString())
          .toSet();
      if (payload.eventType == PostgresChangeEvent.delete) {
        final mId = payload.oldRecord['machine_id']?.toString();
        if (mId != null) current.remove(mId);
      } else {
        final mId = payload.newRecord['machine_id']?.toString();
        if (mId != null && mId.isNotEmpty) current.add(mId);
      }
      await box.put(uid, current.toList());
      _changeEventController.add('assignments:$uid');
    } catch (_) {}
  }

  Future<void> _handleDowntimeChange(PostgresChangePayload payload) async {
    final record = payload.newRecord;
    if (record.isEmpty) return;

    final id = record['id'] as String?;
    if (id == null) return;

    final isDirtyLocal = await _outboxLocal.hasPendingForAggregate(id);
    if (isDirtyLocal) {
      debugPrint('🛡️ Realtime: ignoring server update for locally dirty Downtime $id');
      return;
    }

    try {
      final model = DowntimeRemoteMapper.fromSupabaseRow(record);
      final box = Hive.box<DowntimeLogModel>(HiveBoxes.downtimeLogsBox);
      await box.put(model.id, model);
      _changeEventController.add('downtime_logs:$id');
    } catch (e) {
      debugPrint('⚠️ Error parsing realtime downtime log: $e');
    }
  }

  void unsubscribeAll() {
    if (_channel != null) {
      try {
        _channel?.unsubscribe();
        _client.removeChannel(_channel!);
      } catch (e) {
        debugPrint('⚠️ Error removing realtime channel: $e');
      }
      _channel = null;
    }
  }

  void dispose() {
    _authSub?.cancel();
    _netSub?.cancel();
    unsubscribeAll();
    _changeEventController.close();
  }
}

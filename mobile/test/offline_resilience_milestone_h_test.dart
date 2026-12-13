import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_command.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_sync_engine.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/work_order_remote_data_source.dart';
import 'package:orning_and_evening_remembrances/features/downtime/domain/models/downtime_log_model.dart';
import 'package:orning_and_evening_remembrances/features/downtime/data/datasources/downtime_remote_data_source.dart';
import 'helpers/fake_outbox_local_data_source.dart';

class _IdempotentRemote implements WorkOrderRemoteDataSource {
  final Set<String> seenCommandIds = {};
  final List<String> appliedIds = [];
  Exception? errorToThrow;
  String? failCommandId;

  @override
  Future<Map<String, dynamic>> executeCommand(dynamic command) async {
    final cmd = command as OutboxCommand;
    if (errorToThrow != null &&
        (failCommandId == null || failCommandId == cmd.commandId)) {
      throw errorToThrow!;
    }
    if (!seenCommandIds.contains(cmd.commandId)) {
      seenCommandIds.add(cmd.commandId);
      appliedIds.add(cmd.commandId);
    }
    return {'status': 'success', 'id': cmd.aggregateId};
  }

  @override
  Future<List<WorkOrderModel>> fetchWorkOrders() async => [];

  @override
  Future<WorkOrderModel?> fetchWorkOrderById(String id) async => null;

  @override
  Future<List<WorkOrderModel>> fetchModifiedAfter(DateTime cursor) async => [];

  @override
  Future<void> syncWorkOrder(WorkOrderModel workOrder) async {}

  @override
  Future<void> deleteRemoteWorkOrder(String id) async {}
}

class _NoopDowntimeRemote implements DowntimeRemoteDataSource {
  @override
  Future<Map<String, dynamic>> executeCommand(dynamic command) async => {};

  @override
  Future<List<DowntimeLogModel>> fetchDowntimeLogs() async => [];

  @override
  Future<List<DowntimeLogModel>> fetchActiveDowntimeLogs() async => [];

  @override
  Future<List<DowntimeLogModel>> fetchModifiedAfter(DateTime cursor) async =>
      [];

  @override
  Future<void> syncDowntimeLog(DowntimeLogModel log) async {}
}

void main() {
  late FakeOutboxLocalDataSource outbox;
  late _IdempotentRemote remote;
  late _NoopDowntimeRemote downtimeRemote;

  setUp(() {
    outbox = FakeOutboxLocalDataSource();
    remote = _IdempotentRemote();
    downtimeRemote = _NoopDowntimeRemote();
  });

  test('disconnect mid-operation retains pending ops and syncs on reconnect', () async {
    final engine = OutboxSyncEngine(
      outboxLocal: outbox,
      workOrderRemote: remote,
      downtimeRemote: downtimeRemote,
    );
    final t0 = DateTime.now().subtract(const Duration(minutes: 5));
    await outbox.enqueue(
      OutboxCommand(
        commandId: 'h-cmd-1',
        commandType: 'create_work_order',
        aggregateId: 'wo-h-1',
        payload: {'title': 'Fault 1'},
        occurredAt: t0,
      ),
    );
    await outbox.enqueue(
      OutboxCommand(
        commandId: 'h-cmd-2',
        commandType: 'assign_work_order',
        aggregateId: 'wo-h-1',
        payload: {'technician_id': 'tech-1'},
        occurredAt: t0.add(const Duration(minutes: 1)),
      ),
    );

    // First command succeeds, second fails with SocketException (disconnect mid-operation)
    remote.errorToThrow = const SocketException('Network unreachable');
    remote.failCommandId = 'h-cmd-2';
    await engine.syncNow();

    expect(remote.appliedIds, ['h-cmd-1']);
    expect(outbox.getCommand('h-cmd-1')!.status, OutboxCommandStatus.completed);
    final pendingCmd2 = outbox.getCommand('h-cmd-2')!;
    expect(pendingCmd2.status, OutboxCommandStatus.pending);
    expect(pendingCmd2.attempts, 1);
    expect(pendingCmd2.nextRetryAt, isNotNull);

    // Reconnect after backoff window: clear error and advance retry window
    await outbox.enqueue(
      pendingCmd2.copyWith(
        nextRetryAt: DateTime.now().subtract(const Duration(seconds: 1)),
      ),
    );
    remote.errorToThrow = null;
    remote.failCommandId = null;
    await engine.syncNow();

    expect(remote.appliedIds, ['h-cmd-1', 'h-cmd-2']);
    expect(outbox.getCommand('h-cmd-2')!.status, OutboxCommandStatus.completed);
    expect(await outbox.getPendingCommands(), isEmpty);
    engine.dispose();
  });

  test('restart with multiple pending ops flushes FIFO on new engine instance', () async {
    final t0 = DateTime.now().subtract(const Duration(minutes: 10));
    await outbox.enqueue(
      OutboxCommand(
        commandId: 'h-restart-1',
        commandType: 'create_work_order',
        aggregateId: 'wo-h-2',
        payload: {'title': 'Restart Fault'},
        occurredAt: t0,
      ),
    );
    await outbox.enqueue(
      OutboxCommand(
        commandId: 'h-restart-2',
        commandType: 'start_work_order',
        aggregateId: 'wo-h-2',
        payload: {},
        occurredAt: t0.add(const Duration(seconds: 30)),
      ),
    );

    // Simulate app restart with a brand new OutboxSyncEngine reading same local box
    final engine2 = OutboxSyncEngine(
      outboxLocal: outbox,
      workOrderRemote: remote,
      downtimeRemote: downtimeRemote,
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await engine2.syncNow();
    await engine2.syncNow(); // repeated sync is safe

    expect(remote.appliedIds, ['h-restart-1', 'h-restart-2']);
    expect(outbox.getCommand('h-restart-1')!.status, OutboxCommandStatus.completed);
    expect(outbox.getCommand('h-restart-2')!.status, OutboxCommandStatus.completed);
    expect(await outbox.getPendingCommands(), isEmpty);
    engine2.dispose();
  });

  test('version mismatch (40001) triggers conflict handling without silent drop', () async {
    final engine = OutboxSyncEngine(
      outboxLocal: outbox,
      workOrderRemote: remote,
      downtimeRemote: downtimeRemote,
    );
    await outbox.enqueue(
      OutboxCommand(
        commandId: 'h-conflict-1',
        commandType: 'close_work_order',
        aggregateId: 'wo-h-3',
        payload: {'expected_version': 1},
        occurredAt: DateTime.now(),
      ),
    );
    remote.errorToThrow = const PostgrestException(
      message: 'CONFLICT: Version mismatch',
      code: '40001',
    );

    await engine.syncNow();

    expect(remote.appliedIds, isEmpty);
    final cmd = outbox.getCommand('h-conflict-1')!;
    expect(cmd.status, OutboxCommandStatus.failedConflict);
    engine.dispose();
  });
}

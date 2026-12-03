import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/command_error_classifier.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_command.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_sync_engine.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_terminal_failure.dart';
import 'helpers/fake_outbox_local_data_source.dart';
import 'outbox_sync_engine_test.dart'
    show RecordingWorkOrderRemoteDataSource, FakeDowntimeRemoteDataSource;

/// Review Focus #1: a phone that queued `complete_work_order` with the OLD
/// app build (no failure code / downtime) must not get stuck after the server
/// starts rejecting it with `failure_code_required`. The op becomes terminal
/// with the server message, and later ops still sync.
void main() {
  late FakeOutboxLocalDataSource outbox;
  late RecordingWorkOrderRemoteDataSource remote;
  late OutboxSyncEngine engine;

  setUp(() {
    outbox = FakeOutboxLocalDataSource();
    remote = RecordingWorkOrderRemoteDataSource();
    engine = OutboxSyncEngine(
      outboxLocal: outbox,
      workOrderRemote: remote,
      downtimeRemote: FakeDowntimeRemoteDataSource(),
    );
  });

  tearDown(() => engine.dispose());

  test('legacy complete rejected with failure_code_required is terminal and does not block the queue', () async {
    final now = DateTime.now();
    await outbox.enqueue(OutboxCommand(
      commandId: 'cmd-legacy-complete',
      commandType: 'complete_work_order',
      aggregateId: 'WO-LEGACY',
      payload: {'p_root_cause': 'x', 'p_actions_taken': 'y'},
      occurredAt: now.subtract(const Duration(minutes: 10)),
    ));
    await outbox.enqueue(OutboxCommand(
      commandId: 'cmd-next-start',
      commandType: 'start_work_order',
      aggregateId: 'WO-OTHER',
      payload: {},
      occurredAt: now.subtract(const Duration(minutes: 5)),
    ));

    remote.failCommandId = 'cmd-legacy-complete';
    remote.throwOnCommand = const PostgrestException(
      message: 'INVALID_ARGUMENT: failure_code_required',
      code: 'P0001',
    );

    final failures = <OutboxTerminalFailure>[];
    final sub = engine.terminalFailureStream.listen(failures.add);

    await engine.syncNow();
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();

    final legacy = outbox.getCommand('cmd-legacy-complete')!;
    expect(legacy.status, OutboxCommandStatus.failedRejected,
        reason: 'a validation rejection must never be retried forever');
    expect(legacy.lastError, contains('failure_code_required'));

    expect(outbox.getCommand('cmd-next-start')!.status,
        OutboxCommandStatus.completed);

    final f = failures.singleWhere(
        (f) => f.command.commandId == 'cmd-legacy-complete');
    expect(f.classification.type, CommandFailureType.terminalMissingData);
    expect(f.classification.userMessageAr, contains('كود العطل'));
  });
}

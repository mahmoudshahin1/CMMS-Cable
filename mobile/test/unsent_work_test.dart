import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/errors/login_error_text.dart';
import 'package:orning_and_evening_remembrances/core/sync/network/server_clock.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_command.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_sync_engine.dart';
import 'package:orning_and_evening_remembrances/core/sync/presentation/unsent_strip.dart';
import 'package:orning_and_evening_remembrances/features/downtime/data/datasources/downtime_remote_data_source.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/work_order_remote_data_source.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/repair/repair_action_bar.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException, StorageException;

import 'helpers/fake_outbox_local_data_source.dart';

class _Server implements WorkOrderRemoteDataSource {
  Future<Map<String, dynamic>> Function(OutboxCommand) answer = (_) async => {};
  final sent = <String>[];

  @override
  Future<Map<String, dynamic>> executeCommand(dynamic command) async {
    final result = await answer(command as OutboxCommand);
    sent.add(command.commandId);
    return result;
  }

  @override
  Future<WorkOrderModel?> fetchWorkOrderById(String id) async => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Downtime implements DowntimeRemoteDataSource {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

OutboxCommand _command(String id, {String? owner, DateTime? at}) => OutboxCommand(
      commandId: id,
      commandType: 'create_work_order',
      aggregateId: 'wo-$id',
      payload: const {},
      occurredAt: at ?? DateTime.now(),
      ownerId: owner,
    );

void main() {
  late FakeOutboxLocalDataSource outbox;
  late _Server server;
  var me = 'a';
  OutboxSyncEngine make({Duration limit = const Duration(minutes: 2)}) {
    final engine = OutboxSyncEngine(
      outboxLocal: outbox,
      workOrderRemote: server,
      downtimeRemote: _Downtime(),
      autoStartSync: false,
      periodicInterval: Duration.zero,
      signedInUserId: () => me,
      sendLimit: limit,
    );
    addTearDown(engine.dispose);
    return engine;
  }

  setUp(() {
    outbox = FakeOutboxLocalDataSource();
    server = _Server();
    me = 'a';
  });

  Future<void> tries(OutboxSyncEngine engine, int times) async {
    for (var i = 0; i < times; i++) {
      await engine.syncNow();
    }
  }

  test('a server that is away is waited for, however long it takes', () async {
    final engine = make();
    await outbox.enqueue(_command('1'));
    for (final away in <Object>[
      const SocketException('Connection refused'),
      const PostgrestException(message: 'Bad Gateway', code: '502'),
      const PostgrestException(message: 'no database', code: 'PGRST002'),
      const StorageException('Service Unavailable', statusCode: '503'),
    ]) {
      server.answer = (_) async => throw away;
      await tries(engine, 15);
      expect(outbox.getCommand('1')!.status, OutboxCommandStatus.pending, reason: '$away');
    }
    server.answer = (_) async => {};
    await engine.syncNow();
    expect(server.sent, ['1']);
  });

  test('what a working server cannot take is given up on, and can be sent again by its own person', () async {
    final engine = make();
    await outbox.enqueue(_command('1', owner: 'a'));
    server.answer = (_) async => throw const PostgrestException(message: 'Internal Server Error', code: '500');
    await tries(engine, 12);
    expect(outbox.getCommand('1')!.status, OutboxCommandStatus.deadLetter);

    server.answer = (_) async => {};
    me = 'b';
    await engine.requeueGivenUp();
    expect(await engine.givenUp(), isEmpty);
    expect((await engine.unsentCount(), await engine.unsentCount(everybody: true)), (0, 1));
    me = 'a';
    expect(await engine.unsentCount(), 1);
    await engine.requeueGivenUp();
    await engine.syncNow();
    expect(server.sent, ['1']);
  });

  test('by itself only what is from the last days is tried again', () async {
    final engine = make();
    final now = DateTime.now();
    await outbox.enqueue(_command('new').copyWith(status: OutboxCommandStatus.deadLetter));
    await outbox.enqueue(_command('old', at: now.subtract(const Duration(days: 9))).copyWith(status: OutboxCommandStatus.deadLetter));
    await engine.requeueGivenUp(since: now.subtract(const Duration(days: 3)));
    await engine.syncNow();
    expect(server.sent, ['new']);
    expect((await engine.givenUp()).single.commandId, 'old');
  });

  test('a call that never ends does not hold up the work behind it', () async {
    final engine = make(limit: const Duration(milliseconds: 50));
    final never = Completer<Map<String, dynamic>>();
    server.answer = (c) => c.commandId == '1' ? never.future : Future.value({});
    await outbox.enqueue(_command('1'));
    await outbox.enqueue(_command('2'));
    await engine.syncNow();
    expect(server.sent, ['2']);
    expect(outbox.getCommand('1')!.status, OutboxCommandStatus.pending);
  });

  test('changes are asked for in the time of the server', () {
    final phone = DateTime.now();
    ServerClock.heard(phone.subtract(const Duration(hours: 3)), now: phone);
    addTearDown(() => ServerClock.heard(DateTime.now()));
    expect(ServerClock.now().difference(phone.toUtc()).inMinutes, closeTo(-180, 1));
  });

  test('a stopped account is told so in plain words', () {
    expect(loginErrorText('User is banned', true), contains('موقوف'));
    expect(loginErrorText('User is banned', false), 'This account is stopped. Contact the admin');
  });

  testWidgets('the strip shows what was given up on and sends it again', (tester) async {
    final engine = make();
    await outbox.enqueue(_command('1').copyWith(status: OutboxCommandStatus.deadLetter));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: UnsentStrip(engine: engine))));
    await tester.pump();
    expect(find.byKey(const Key('unsent_strip')), findsOneWidget);
    await tester.tap(find.byKey(const Key('unsent_again')));
    await tester.pumpAndSettle();
    expect(server.sent, ['1']);
    expect(find.byKey(const Key('unsent_strip')), findsNothing);
  });

  testWidgets('a repair is not finished while its voice note is being recorded', (tester) async {
    var finished = 0;
    Future<void> show(bool recording) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            bottomNavigationBar: RepairActionBar(readyToComplete: true, recording: recording, onCompletePressed: () => finished++),
          ),
        ));
    await show(true);
    expect(find.text('Stop the recording first'), findsOneWidget);
    await tester.tap(find.byKey(const Key('cwo_hs_complete_btn')), warnIfMissed: false);
    expect(finished, 0);
    await show(false);
    await tester.tap(find.byKey(const Key('cwo_hs_complete_btn')));
    expect(finished, 1);
  });
}

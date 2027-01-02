import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:orning_and_evening_remembrances/core/errors/login_error_text.dart';
import 'package:orning_and_evening_remembrances/core/sync/network/server_clock.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_command.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_sync_engine.dart';
import 'package:orning_and_evening_remembrances/core/sync/presentation/unsent_strip.dart';
import 'package:orning_and_evening_remembrances/features/downtime/data/datasources/downtime_remote_data_source.dart';
import 'package:orning_and_evening_remembrances/features/downtime/data/datasources/supabase_downtime_remote_data_source.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/supabase_work_order_remote_data_source.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/work_order_outbox_factory.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/work_order_remote_data_source.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/repair/repair_action_bar.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthClientOptions, PostgrestException, StorageException, SupabaseClient;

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

/// The real client against answers of a made-up server.
SupabaseClient _client(http.Response Function(http.Request) answer) {
  final client = SupabaseClient('http://server.test', 'key',
      httpClient: MockClient((r) async => answer(r)),
      authOptions: const AuthClientOptions(autoRefreshToken: false));
  addTearDown(client.dispose);
  return client;
}

http.Response _json(int status, Object body, http.Request request) =>
    http.Response(jsonEncode(body), status, request: request, headers: {'content-type': 'application/json'});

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

    await outbox.enqueue(_command('left', owner: 'x', at: now.subtract(const Duration(days: 60))));
    expect(await engine.unsentCount(everybody: true), 1);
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

  test('work waits while its person still has to choose a new password', () async {
    final engine = make();
    await outbox.enqueue(_command('1'));
    for (final refusal in [
      'PASSWORD_CHANGE_REQUIRED',
      'new row violates row-level security policy "block_until_password_changed" for table "work_order_comments"',
    ]) {
      server.answer = (_) async => throw PostgrestException(message: refusal, code: '42501');
      await tries(engine, 12);
    }
    expect(outbox.getCommand('1')!.status, OutboxCommandStatus.pending);
    server.answer = (_) async => throw const PostgrestException(message: 'FORBIDDEN', code: '42501');
    await engine.syncNow();
    expect(outbox.getCommand('1')!.status, OutboxCommandStatus.failedRejected);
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

  test('a comment sent twice is written once, and nobody is told it failed', () async {
    final ids = <String>[];
    final remote = SupabaseWorkOrderRemoteDataSource(client: _client((r) {
      final id = '${(jsonDecode(r.body) as Map)['id']}';
      if (ids.contains(id)) return _json(409, {'code': '23505', 'message': 'duplicate key'}, r);
      ids.add(id);
      return _json(201, {'id': id}, r);
    }));
    final comment = WorkOrderOutboxFactory.addComment('wo-1', body: 'done');
    await remote.executeCommand(comment);
    await remote.executeCommand(comment);
    expect(ids, [comment.commandId]);
  });

  test('a stop closed the time before is closed, one that is not there is not', () async {
    Object row = [
      {'ended_at': '2027-01-02T10:00:00Z'}
    ];
    final remote = SupabaseDowntimeRemoteDataSource(client: _client((r) => r.method == 'GET'
        ? _json(200, row, r)
        : _json(404, {'code': 'P0002', 'message': 'NOT_FOUND'}, r)));
    final close = OutboxCommand(
      commandId: 'c',
      commandType: 'close_downtime_log',
      aggregateId: 'd-1',
      payload: const {},
      occurredAt: DateTime.now(),
    );
    expect(await remote.executeCommand(close), {'id': 'd-1'});
    row = <Object>[];
    await expectLater(remote.executeCommand(close), throwsA(isA<PostgrestException>()));
  });

  test('an acknowledgement waits for a server that is away', () async {
    final remote = SupabaseWorkOrderRemoteDataSource(
        client: _client((r) => _json(503, {'code': 'PGRST002', 'message': 'no schema'}, r)));
    final seen = OutboxCommand(
      commandId: 'c',
      commandType: 'acknowledge_work_order',
      aggregateId: 'wo-1',
      payload: const {},
      occurredAt: DateTime.now(),
      attempts: 7,
    );
    await expectLater(remote.executeCommand(seen), throwsA(isA<PostgrestException>()));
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

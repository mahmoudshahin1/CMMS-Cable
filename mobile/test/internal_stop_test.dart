import 'dart:async';
import 'dart:io';

import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/chronology/plant_shift.dart';
import 'package:orning_and_evening_remembrances/core/chronology/shift_clock.dart';
import 'package:orning_and_evening_remembrances/core/errors/friendly_error.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_command.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_sync_engine.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/screens/machine_detail_screen.dart';
import 'package:orning_and_evening_remembrances/features/auth/data/mock_users.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/data/stop_report_file.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/machine_report.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/report_period.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/stop_choices.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/stop_event.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/presentation/screens/internal_stop_screen.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/screens/create_repair_request_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'helpers/fake_outbox_local_data_source.dart';
import 'helpers/golden_fonts.dart';
import 'helpers/stop_harness.dart';
import 'outbox_sync_engine_test.dart' show RecordingWorkOrderRemoteDataSource, FakeDowntimeRemoteDataSource;

const _operator = MockUsers.drawingLead;
const _technician = MockUsers.mechanicalTech;
const _engineer =
    UserModel(id: 'eng-1', name: 'Engineer', email: 'eng@test.local', role: UserRole.maintenanceEngineer);

/// Saturday 2 January 2027, ten in the morning.
DateTime _ten() => DateTime(2027, 1, 2, 10);

Finder _key(String key) => find.byKey(Key(key));

Future<void> _tap(WidgetTester t, Finder what) async {
  await t.ensureVisible(what);
  await t.pumpAndSettle();
  await t.tap(what);
  await t.pumpAndSettle();
}

Future<void> _cause(WidgetTester t, String cause) async {
  await _tap(t, _key('internal_stop_reason'));
  await t.tap(find.text(cause).last);
  await t.pumpAndSettle();
}

void main() {
  setUpAll(loadGoldenFonts);

  group('the shifts', () {
    test('which one is running, and the day it began', () {
      expect(shiftAt(_ten()), PlantShift.shift1_Morning);
      expect(shiftAt(DateTime(2027, 1, 2, 15, 30)), PlantShift.shift2_Evening);
      expect(shiftAt(DateTime(2027, 1, 2, 22, 59)), PlantShift.shift2_Evening);
      expect(shiftAt(DateTime(2027, 1, 2, 23)), PlantShift.shift3_Night);
      final night = DateTime(2027, 1, 2, 3);
      expect(shiftAt(night), PlantShift.shift3_Night);
      expect(PlantShift.shift3_Night.lastDay(night), DateTime(2027));
      expect(PlantShift.shift3_Night.lastDay(_ten()), DateTime(2027));
      expect(PlantShift.shift1_Morning.lastDay(_ten()), DateTime(2027, 1, 2));
    });

    test('clock times count only inside the shift and in order', () {
      final day = DateTime(2027, 1, 2);
      expect(PlantShift.shift3_Night.timesInside(day, 23 * 60, 30),
          (DateTime(2027, 1, 2, 23), DateTime(2027, 1, 3, 0, 30)));
      expect(PlantShift.shift3_Night.timesInside(day, 60, 120), (DateTime(2027, 1, 3, 1), DateTime(2027, 1, 3, 2)));
      expect(PlantShift.shift1_Morning.timesInside(day, 15 * 60, 16 * 60), isNull);
      expect(PlantShift.shift1_Morning.timesInside(day, 9 * 60, 9 * 60), isNull);
      expect(PlantShift.shift1_Morning.timesInside(day, 10 * 60, 9 * 60), isNull);
    });

    test('a full shift says how much is left', () {
      expect(friendlyError(const PostgrestException(message: 'VALIDATION: shift_full 90', code: '22023'), true),
          contains('1 س 30 د'));
      expect(friendlyError(const PostgrestException(message: 'VALIDATION: shift_full 0', code: '22023'), false),
          'No time is left in this shift. If the stop was in the shift before, choose that one');
    });
  });

  testWidgets('a machine asks first: a fault or an internal stop', (t) async {
    useConfig(['order_create', 'stop_log']);
    await pumpFor(t, _operator, const CreateRepairRequestScreen(initialMachine: dr01));
    expect(_key('report_kind_fault'), findsOneWidget);
    expect(_key('report_mechanical'), findsNothing);

    await _tap(t, _key('report_kind_fault'));
    expect(_key('report_mechanical'), findsOneWidget);
    expect(_key('report_electrical'), findsOneWidget);

    await _tap(t, _key('report_kind_stop'));
    expect(t.widget<InternalStopScreen>(find.byType(InternalStopScreen)).initialMachine?.id, dr01.id);
  });

  testWidgets('whoever may not log stops, or when they are off, goes straight to the fault', (t) async {
    useConfig(['order_create']);
    await pumpFor(t, _operator, const CreateRepairRequestScreen(initialMachine: dr01));
    expect(_key('report_kind_stop'), findsNothing);
    expect(_key('report_mechanical'), findsOneWidget);
  });
  testWidgets('switched off by the admin', (t) async {
    useConfig(['order_create', 'stop_log'], internalStops: 'off');
    await pumpFor(t, _operator, const CreateRepairRequestScreen(initialMachine: dr01));
    expect(_key('report_kind_stop'), findsNothing);
    expect(_key('report_mechanical'), findsOneWidget);
  });

  testWidgets('with the machine still to choose, the choice comes after it', (t) async {
    useConfig(['order_create', 'stop_log']);
    await pumpFor(t, _operator, const CreateRepairRequestScreen());
    // The only machine is chosen by itself.
    expect(_key('report_kind_stop'), findsOneWidget);
    expect(_key('create_request_submit_btn'), findsNothing);
    await _tap(t, _key('report_kind_fault'));
    expect(_key('simple_type_mechanical'), findsOneWidget);
    expect(_key('create_request_submit_btn'), findsOneWidget);
  });

  group('the stop page', () {
    Future<FakeStops> open(WidgetTester t, {Object? error}) async {
      useConfig(['stop_log']);
      final stops = FakeStops(error: error);
      await pumpFor(t, _operator, const Scaffold());
      Navigator.of(t.element(find.byType(Scaffold))).push(MaterialPageRoute<bool>(
        builder: (_) => InternalStopScreen(initialMachine: dr01, repository: stops, clock: _ten),
      ));
      await t.pumpAndSettle();
      return stops;
    }

    Map<String, dynamic> params(OutboxCommand c) => Map<String, dynamic>.from(c.payload['params'] as Map);

    testWidgets('sends the cause, the shift and the length, with no clock time', (t) async {
      final stops = await open(t);
      await _cause(t, 'راحة');
      await _tap(t, _key('internal_stop_shift'));
      await _tap(t, _key('internal_shift3'));
      await _tap(t, _key('internal_quick_120'));
      await _tap(t, _key('internal_stop_save'));
      expect(find.byType(InternalStopScreen), findsNothing);
      final sent = stops.sent.single;
      expect(sent.payload['rpc'], 'rpc_log_shift_stop');
      expect(params(sent), {
        'p_command_id': sent.commandId, 'p_machine_id': dr01.id, 'p_day': '2027-01-01', 'p_shift': 'shift3',
        'p_minutes': 120, 'p_reason': 'راحة',
      });
    });

    testWidgets('fills in the shift of the hour, which they can change', (t) async {
      useConfig(['stop_log']);
      final stops = FakeStops(error: const SocketException('no route'));
      await pumpFor(t, _operator, const Scaffold());
      Navigator.of(t.element(find.byType(Scaffold))).push(MaterialPageRoute<bool>(
        builder: (_) => InternalStopScreen(initialMachine: dr01, repository: stops, clock: () => DateTime(2027, 1, 3, 2)),
      ));
      await t.pumpAndSettle();
      // Two in the morning still belongs to the night that began the day before.
      expect(find.text('وردية الليل · 2 يناير'), findsOneWidget);
      expect(_key('internal_stop_not_running'), findsNothing);
      expect(_key('internal_shift1'), findsNothing);
      await _tap(t, _key('internal_stop_shift'));
      await _tap(t, _key('internal_shift1'));
      expect(_key('internal_stop_not_running'), findsOneWidget);
      await _tap(t, _key('internal_shift3'));
      await _cause(t, 'راحة');
      await _tap(t, _key('internal_quick_30'));
      await _tap(t, _key('internal_stop_save'));
      // The same with no connection: what waits on the phone has its shift and day.
      expect(params(stops.waiting.single), allOf(containsPair('p_shift', 'shift3'), containsPair('p_day', '2027-01-02')));
    });

    testWidgets('takes a cause and a length people write', (t) async {
      final stops = await open(t);
      await _cause(t, 'سبب تاني (اكتبه)');
      await t.enterText(_key('internal_stop_reason_text'), ' قطع سلك ');
      await t.enterText(_key('internal_stop_hours'), '1');
      await t.enterText(_key('internal_stop_minutes'), '٢٠');
      await _tap(t, _key('internal_stop_save'));
      expect(params(stops.sent.single), containsPair('p_reason', 'قطع سلك'));
      expect(params(stops.sent.single), containsPair('p_minutes', 80));
      expect(params(stops.sent.single), containsPair('p_shift', 'shift1'));
    });

    testWidgets('asks for what is missing and sends nothing', (t) async {
      final stops = await open(t);
      await _tap(t, _key('internal_stop_save'));
      expect(find.text('اختار السبب أو اكتبه'), findsOneWidget);
      await _cause(t, 'راحة');
      await _tap(t, _key('internal_stop_save'));
      expect(find.text('اكتب المدة'), findsOneWidget);
      expect(stops.sent, isEmpty);
    });

    testWidgets('a refusal stays on the page, and the same stop keeps its name', (t) async {
      final stops = await open(t, error: const PostgrestException(message: 'VALIDATION: shift_full 30', code: '22023'));
      await _cause(t, 'راحة');
      await _tap(t, _key('internal_quick_60'));
      await _tap(t, _key('internal_stop_save'));
      expect(find.textContaining('فاضل فيها 30 د'), findsOneWidget);
      await _tap(t, _key('internal_stop_save'));
      await _tap(t, _key('internal_quick_30'));
      await _tap(t, _key('internal_stop_save'));
      final names = [for (final c in stops.sent) c.commandId];
      expect(names[0], names[1]);
      expect(names[2], isNot(names[0]));
      expect(stops.waiting, isEmpty);
    });

    testWidgets('with no connection it waits on the phone under the same name', (t) async {
      final stops = await open(t, error: const SocketException('no route'));
      await _cause(t, 'تنظيف');
      await _tap(t, _key('internal_quick_15'));
      await _tap(t, _key('internal_stop_save'));
      expect(stops.waiting.single.commandId, stops.sent.single.commandId);
      expect(OutboxCommand.fromJson(stops.waiting.single.toJson()).payload, stops.waiting.single.payload);
    });
  });

  testWidgets('a refusal is said even to whoever went back without waiting', (t) async {
    useConfig(['stop_log']);
    final answer = Completer<void>();
    final stops = FakeStops(answer: answer.future);
    await pumpFor(t, _operator, const Scaffold());
    Navigator.of(t.element(find.byType(Scaffold))).push(MaterialPageRoute<bool>(
      builder: (_) => InternalStopScreen(initialMachine: dr01, repository: stops, clock: _ten),
    ));
    await t.pumpAndSettle();
    await _cause(t, 'راحة');
    await _tap(t, _key('internal_quick_30'));
    await t.tap(_key('internal_stop_save'));
    await t.pump();
    Navigator.of(t.element(find.byType(InternalStopScreen))).pop();
    await t.pumpAndSettle();
    answer.completeError(const PostgrestException(message: 'VALIDATION: shift_full 0', code: '22023'));
    await t.pumpAndSettle();
    expect(find.textContaining('DR01 (راحة، 30 د) متسجلش'), findsOneWidget);
  });

  testWidgets('the stop page fits a narrow phone, and the error stays in sight', (t) async {
    useConfig(['stop_log']);
    await pumpFor(t, _operator, InternalStopScreen(initialMachine: dr01, repository: FakeStops(), clock: _ten),
        size: const Size(320, 568));
    await _tap(t, _key('internal_stop_shift'));
    expect(_key('internal_stop_change_day'), findsOneWidget);
    await t.tap(_key('internal_stop_save'));
    await t.pumpAndSettle();
    expect(_key('internal_stop_error').hitTestable(), findsOneWidget);
  });

  testWidgets('the two choices fit a narrow phone', (t) async {
    useConfig(['order_create', 'stop_log']);
    await pumpFor(t, _operator, const CreateRepairRequestScreen(initialMachine: dr01), size: const Size(320, 568));
    expect(_key('report_kind_fault').hitTestable(), findsOneWidget);
    expect(_key('report_kind_stop').hitTestable(), findsOneWidget);
  });

  testWidgets('production of another department is not offered it', (t) async {
    useConfig(['order_create', 'stop_log']);
    const other = UserModel(id: 'op-2', name: 'No department', email: 'x@test.local', role: UserRole.productionSupervisor);
    await pumpFor(t, other, const CreateRepairRequestScreen(initialMachine: dr01));
    expect(_key('report_kind_stop'), findsNothing);
  });

  group('a stop that waited', () {
    test('goes through the queue, and a refusal says which stop and why', () async {
      final outbox = FakeOutboxLocalDataSource();
      Object? answer;
      final engine = OutboxSyncEngine(
        outboxLocal: outbox,
        workOrderRemote: RecordingWorkOrderRemoteDataSource(),
        downtimeRemote: FakeDowntimeRemoteDataSource(),
        sendStop: (_) async => answer == null ? null : throw answer,
        periodicInterval: Duration.zero,
        autoStartSync: false,
      );
      addTearDown(engine.dispose);
      OutboxCommand command(String id) => OutboxCommand(
            commandId: id, commandType: 'log_internal_stop', aggregateId: id, occurredAt: DateTime(2027),
            payload: const {'machine': 'DR01', 'minutes': 60, 'rpc': 'rpc_log_shift_stop', 'params': {'p_reason': 'راحة'}},
          );

      await outbox.enqueue(command('a'));
      await engine.syncNow();
      expect(outbox.getCommand('a')!.status, OutboxCommandStatus.completed);

      answer = const PostgrestException(message: 'VALIDATION: shift_full 30', code: '22023');
      final told = engine.terminalFailureStream.first;
      await outbox.enqueue(command('b'));
      await engine.syncNow();
      final failure = await told;
      expect(failure.canRetry, isFalse);
      expect(failure.message(true), allOf(contains('DR01'), contains('راحة'), contains('30 د')));
    });
  });

  group('on the machine', () {
    final events = [
      stopEvent('s1', 'تغيير مقاس', 1.5, DateTime(2027, 1, 2, 12), shift: PlantShift.shift1_Morning),
      stopEvent('s2', 'راحة', 0.5, DateTime(2027, 1, 1, 18)),
      stopEvent('f1', 'عطل', 3, DateTime(2027, 1, 1, 9), kind: StopKind.mechanical),
    ];

    testWidgets('the engineer pulls up its internal stops, by shift where only that is known', (t) async {
      useConfig([]);
      final stops = FakeStops(events: events);
      await pumpFor(t, _engineer, MachineDetailScreen(machineCode: 'DR01', reports: stops), size: const Size(320, 1100));
      await _tap(t, _key('machine_detail_stops_tab'));
      expect(stops.asked, [dr01.id]);
      expect(_key('stop_event_s1'), findsOneWidget);
      expect(find.textContaining('وردية الصبح · 2 يناير'), findsOneWidget);
      expect(_key('stop_event_s2'), findsOneWidget);
      expect(_key('stop_event_f1'), findsNothing);
    });

    testWidgets('a technician, who is not shown them, has no such tab', (t) async {
      useConfig([]);
      await pumpFor(t, _technician, MachineDetailScreen(machineCode: 'DR01', reports: FakeStops()));
      expect(_key('machine_detail_stops_tab'), findsNothing);
      expect(_key('machine_detail_report_btn'), findsNothing);
    });

    testWidgets('whoever may log stops only goes straight to that page', (t) async {
      useConfig(['stop_log']);
      await pumpFor(t, _operator, MachineDetailScreen(machineCode: 'DR01', reports: FakeStops()));
      await _tap(t, _key('machine_detail_report_btn'));
      expect(find.byType(InternalStopScreen), findsOneWidget);
    });

    test('the Excel file shows the shift in place of a clock time', () {
      final bytes = buildStopReportFile(StopReportData(
        events: events, machines: const MachineReport([]), period: ReportPeriod.days(DateTime(2027), DateTime(2027, 1, 2)),
        scope: '', context: ChoiceContext(isArabic: true, departmentName: (c) => c), statusName: (_) => '',
      ));
      final rows = xl.Excel.decodeBytes(bytes).tables['توقفات داخلية']!.rows;
      String cell(int row, int column) => '${rows[row][column]?.value ?? ''}';
      expect([for (var c = 3; c < 8; c++) cell(5, c)], ['تغيير مقاس', 'وردية الصبح', '2027-01-02', '', '']);
      expect([for (var c = 3; c < 7; c++) cell(6, c)], ['راحة', 'وردية بعد الضهر', '2027-01-01', '2027-01-01 18:00']);
    });

    test('reads the shift the server sends', () {
      final e = StopEvent.fromJson(const {
        'event_id': 'x', 'kind': 'internal', 'started_at': '2027-01-02T08:00:00Z', 'ended_at': '2027-01-02T09:00:00Z',
        'hours': 1, 'shift': 'shift2', 'shift_day': '2027-01-02',
      });
      expect(e.byShift, (PlantShift.shift2_Evening, DateTime(2027, 1, 2)));
    });
  });
}

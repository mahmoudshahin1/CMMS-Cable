import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/chronology/plant_shift.dart';
import 'package:orning_and_evening_remembrances/core/localization/locale_cubit.dart';
import 'package:orning_and_evening_remembrances/features/analytics/presentation/screens/plant_analytics_screen.dart';
import 'package:orning_and_evening_remembrances/features/auth/data/mock_users.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/machine_report.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/data/machine_report_repository.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/data/stop_report_file.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/report_period.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/stop_choices.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/stop_event.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/stop_sections.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/presentation/screens/stop_report_screen.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/presentation/widgets/stop_event_widgets.dart';

import 'helpers/fake_auth_repository.dart';
import 'helpers/fake_machine_report_repository.dart';
import 'helpers/golden_fonts.dart';

/// Answers as the server does: the newest first, a thousand at most, those that began by [before] when it is given.
class _ManyStops extends MachineReportRepository {
  final int count;
  const _ManyStops(this.count);

  @override
  Future<List<StopEvent>> stopEvents(DateTime from, DateTime to,
      {String? machineId, DateTime? before, bool repairs = false}) async {
    final rows = <StopEvent>[];
    for (var i = 0; i < count && rows.length < MachineReportRepository.eventLimit; i++) {
      // Three begin at every moment, so an answer can end in the middle of them.
      final at = DateTime(2026, 5, 20).subtract(Duration(minutes: i ~/ 3));
      if (!at.isBefore(to) || (before != null && at.isAfter(before))) continue;
      final end = at.add(const Duration(minutes: 90));
      rows.add(StopEvent(
        id: '$i', machineId: 'A', code: 'A', department: 'd', kind: StopKind.mechanical, startedAt: at, endedAt: end,
        hours: (end.isBefore(to) ? end : to).difference(at).inMinutes / 60,
      ));
    }
    return rows;
  }
}

/// Twelve mechanical faults at the same hour and nothing else.
class _LongReport extends FakeMachineReportRepository {
  const _LongReport();

  @override
  Future<MachineReport> report(DateTime from, DateTime to) async => MachineReport([FakeMachineReportRepository.rows.first]);

  @override
  Future<List<StopEvent>> stopEvents(DateTime from, DateTime to,
      {String? machineId, DateTime? before, bool repairs = false}) async => [
        for (var i = 0; i < 12; i++)
          StopEvent(
            id: 'm$i', workOrderId: 'w$i', machineId: 'BN02', code: 'BN02', department: 'stranding',
            kind: StopKind.mechanical, title: 'fault $i', status: 'verifiedClosed', startedAt: from,
            endedAt: from.add(const Duration(hours: 1)), hours: 1,
          ),
      ];
}

/// A hundred and fifty stops of every type.
class _EveryType extends FakeMachineReportRepository {
  const _EveryType();

  @override
  Future<List<StopEvent>> stopEvents(DateTime from, DateTime to,
      {String? machineId, DateTime? before, bool repairs = false}) async => [
        for (final kind in StopKind.values)
          for (var i = 0; i < 150; i++)
            StopEvent(
              id: '${kind.name}$i', machineId: 'BN02', code: 'BN02', department: 'stranding', kind: kind, title: 'x',
              startedAt: from, endedAt: from.add(const Duration(hours: 1)), hours: 1,
            ),
      ];
}

Future<void> _pump(WidgetTester t, Widget screen, {Size size = const Size(390, 844)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final auth = AuthCubit(FakeAuthRepository())..switchUser(MockUsers.maintenanceSupervisor);
  await t.pumpWidget(MultiBlocProvider(
    providers: [
      BlocProvider.value(value: auth),
      BlocProvider(create: (_) => LocaleCubit()..emit(const Locale('ar'))),
    ],
    child: MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(fontFamily: 'Cairo'),
      home: screen,
    ),
  ));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(loadGoldenFonts);
  const report = MachineReport(FakeMachineReportRepository.rows);
  final inArabic = ChoiceContext(isArabic: true, departmentName: (c) => c);

  test('an hour lost to two overlapping stops is counted once', () {
    // 20 h breakdown and an internal stop overlapping it by 5 h: 25 h were lost.
    const row = MachineReportRow(
        machineId: 'A', code: 'A', department: 'd', calendarHours: 100, runningHours: 75, downtimeHours: 20);
    expect(row.split, const HoursSplit(running: 75, breakdown: 20, other: 5));
    expect(row.split.runningPercent, 75);
  });

  test('never rounds up to 100% while time was lost', () {
    expect(const HoursSplit(running: 9999, breakdown: 2, other: 0).runningPercent, 99);
    expect(const HoursSplit(running: 9999, breakdown: 0, other: 0).runningPercent, 100);
  });

  test('totals, ranking and unreported stops', () {
    expect(report.breakdowns, 2);
    expect(report.unspecified, 1);
    expect(report.stoppedNow, 2);
    expect(report.repairHours, 6);
    expect(report.stopped.map((r) => r.code), ['BN02', 'DR01']);
    expect(report.unexplained.map((r) => r.code), ['DR02']);
    expect(report.departments, ['stranding', 'drawing']);
    expect(const MachineReport([]).repairHours, isNull);
    expect(const MachineReport([]).hoursBetween, isNull);
  });

  test('days without stops are filled with zero', () {
    final days = StopDay.fill([
      StopDay(day: DateTime(2026, 12, 31), department: 'a', breakdown: 3, other: 1),
      StopDay(day: DateTime(2026, 12, 31), department: 'b', breakdown: 2),
    ], DateTime(2026, 12, 30, 9), DateTime(2027, 1, 1, 15));
    expect(days.map((d) => (d.breakdown, d.other)), [(0, 0), (5, 1), (0, 0)]);
  });

  test('hours of two overlapping stops of one machine count once', () {
    StopEvent stop(String machine, int from, int to) => StopEvent(
        id: '$machine$from', machineId: machine, code: machine, department: 'd', kind: StopKind.mechanical,
        startedAt: DateTime(2026, 5, 1, from), endedAt: DateTime(2026, 5, 1, to), hours: 0);
    double hours(List<StopEvent> e) =>
        mergedStopHours(e, DateTime(2026, 5, 1, 2), DateTime(2026, 5, 2), now: DateTime(2026, 6));
    expect(hours([stop('A', 4, 8), stop('A', 6, 10)]), 6);
    expect(hours([stop('A', 4, 8), stop('B', 6, 10)]), 8);
    expect(hours([stop('A', 0, 3)]), 1); // Only the part inside the period.
  });

  test('periods: the week starts on Saturday and last month ends where this one begins', () {
    final now = DateTime(2026, 3, 3, 15); // A Tuesday.
    expect(ReportPeriod.of(PeriodKind.week, now).from, DateTime(2026, 2, 28));
    expect(ReportPeriod.of(PeriodKind.week, DateTime(2026, 2, 28)).from, DateTime(2026, 2, 28));
    expect(ReportPeriod.of(PeriodKind.lastMonth, now).from, DateTime(2026, 2));
    expect(ReportPeriod.of(PeriodKind.lastMonth, now).lastDay, DateTime(2026, 2, 28));
    expect(ReportPeriod.days(now, now).to, DateTime(2026, 3, 4));
  });

  test('the Excel file has a summary, a sheet for each type and one line per machine', () async {
    final period = ReportPeriod.of(PeriodKind.lastMonth);
    final events = await const FakeMachineReportRepository().stopEvents(period.from, period.to);
    final bytes = buildStopReportFile(StopReportData(
      events: events, machines: report, period: period, scope: 'كل الأقسام', context: inArabic, statusName: (_) => 'اتقفل',
    ));
    final book = xl.Excel.decodeBytes(bytes);
    String cell(String sheet, int row, int column) => '${book.tables[sheet]!.rows[row][column]?.value ?? ''}';
    expect(book.tables.keys,
        ['الملخص', 'ميكانيكا', 'كهرباء', 'توقفات داخلية', 'حسب الماكينة', 'حسب الوردية', 'حسب المشغّل', 'حسب شخص الصيانة']);
    for (final type in ['ميكانيكا', 'كهرباء', 'توقفات داخلية']) {
      // Its name, count and hours, an empty line, the headings and its one stop.
      expect(book.tables[type]!.maxRows, 6, reason: type);
      expect(cell(type, 1, 1), '1', reason: type);
      expect(book.tables[type]!.isRTL, isTrue);
    }
    expect(cell('ميكانيكا', 4, 0), 'كود الأمر');
    expect(cell('ميكانيكا', 5, 6), 'fault m1');
    expect(cell('توقفات داخلية', 5, 3), 'fault i1');
    expect(book.tables['حسب الماكينة']!.maxRows, 3);
    expect([for (var c = 4; c < 10; c++) cell('حسب الماكينة', 1, c)], ['1', '0.5', '1', '0.25', '0', '0']);
  });

  test('the Excel file leaves internal stops that are not shown empty, and says so', () async {
    final period = ReportPeriod.of(PeriodKind.lastMonth);
    final events = await const FakeMachineReportRepository().stopEvents(period.from, period.to);
    final book = xl.Excel.decodeBytes(buildStopReportFile(StopReportData(
      events: events, machines: report, period: period, scope: '', statusName: (_) => '',
      context: ChoiceContext(isArabic: false, departmentName: (c) => c), internal: InternalView.some, note: 'only some', limit: 'too many',
      seesInternal: (d) => d == 'drawing',
    )));
    String text(String sheet) => [
          for (final row in book.tables[sheet]!.rows) row.map((c) => '${c?.value ?? ''}').join('|'),
        ].join('\n');
    final machine = text('By machine').split('\n').firstWhere((l) => l.startsWith('BN02'));
    expect(machine, contains('|1|0.5|1|0.25|||'));
    for (final sheet in ['Summary', 'Internal stops', 'By machine']) {
      expect(text(sheet), contains('only some'), reason: sheet);
    }
    for (final sheet in book.tables.keys) {
      expect(text(sheet), contains('too many'), reason: sheet);
    }
    expect(text('Mechanical'), isNot(contains('only some')));
  });

  group('the parts of the report', () {
    final from = DateTime(2026, 5), to = DateTime(2026, 6);
    StopEvent stop(String id, StopKind kind, DateTime at, {String title = '', PlantShift? shift, String machine = 'A'}) =>
        StopEvent(
          id: id, machineId: machine, code: machine, department: 'd', kind: kind, title: title, startedAt: at,
          endedAt: at.add(const Duration(hours: 1)), hours: 1, shift: shift,
          shiftDay: shift == null ? null : DateTime(at.year, at.month, at.day),
        );

    test('no stop is lost, and only a true zero is written', () {
      List<StopKind> kinds(List<StopEvent> events, InternalView view) =>
          [for (final s in stopSections(events, from, to, view)) s.kind];
      expect(kinds([], InternalView.all), [StopKind.mechanical, StopKind.electrical, StopKind.internal]);
      expect(kinds([], InternalView.none), [StopKind.mechanical, StopKind.electrical]);
      expect(
        kinds([for (final k in StopKind.values) stop(k.name, k, DateTime(2026, 5, 2))], InternalView.none),
        StopKind.values,
      );
    });

    test('whoever sees some departments only is told so', () {
      bool own(String d) => d == 'a';
      expect(InternalView.of(['a'], own), InternalView.all);
      expect(InternalView.of(['a', 'b'], own), InternalView.some);
      expect(InternalView.of(['b'], own), InternalView.none);
      expect(InternalView.all.note(present: true, isArabic: true), isEmpty);
    });

    test('internal stops are added up by cause and by shift', () {
      final events = [
        stop('1', StopKind.internal, DateTime(2026, 5, 2, 9), title: 'راحة'),
        stop('2', StopKind.internal, DateTime(2026, 5, 2, 9), title: ' تغيير مقاس ', machine: 'B'),
        stop('3', StopKind.internal, DateTime(2026, 5, 3, 2), title: 'تغيير مقاس'),
        stop('4', StopKind.internal, DateTime(2026, 5, 4, 9), shift: PlantShift.shift3_Night),
      ];
      final causes = internalCauses(events, from, to, isArabic: true);
      expect((causes.first.label, causes.first.count, causes.first.hours), ('تغيير مقاس', 2, 2.0));
      expect(causes.map((c) => c.label), contains('من غير سبب'));
      expect(internalCauses(events, from, to, isArabic: true, most: 1).last.count, 2);
      // Two in the morning belongs to the night that began the day before.
      expect(shiftOf(events[2]), (PlantShift.shift3_Night, DateTime(2026, 5, 2)));
      expect(internalShifts(events, from, to, isArabic: true).map((g) => g.count), [2, 2]);
    });
  });

  test('a period with more stops than the server sends at once comes whole', () async {
    final from = DateTime(2026, 5), to = DateTime(2026, 6);
    Future<({List<StopEvent> events, bool more})> read(int n) => _ManyStops(n).reportStops(from, to);
    final some = await read(2300);
    expect(some.events.map((e) => e.id).toSet().length, 2300);
    expect(some.events.map((e) => e.hours).toSet(), {1.5});
    expect(some.more, isFalse);
    expect((await read(5000)).more, isFalse);
    final cut = await read(9000);
    expect((cut.events.length, cut.more), (5000, true));
  });

  testWidgets('report: type, department, by machine, and what gets sent', (t) async {
    StopReportData? sent;
    ReportFormatKind? format;
    await _pump(t, StopReportScreen(
      repository: const FakeMachineReportRepository(),
      share: (data, as) async => (sent = data, format = as),
      initialPeriod: ReportPeriod.of(PeriodKind.lastMonth),
    ), size: const Size(390, 1600));
    expect(find.byKey(const Key('stop_event_m1')), findsOneWidget);
    expect(find.byKey(const Key('stop_event_i1')), findsOneWidget);

    await t.tap(find.byKey(const Key('kind_electrical')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('stop_event_e1')), findsOneWidget);
    expect(find.byKey(const Key('stop_event_m1')), findsNothing);

    await t.tap(find.byKey(const Key('report_share_btn')));
    await t.pumpAndSettle();
    expect(pickStops(sent!.events, sent!.choices, sent!.context).map((e) => e.id), ['e1']);
    expect(format, ReportFormatKind.excel);
    // The running share stays that of every machine on the page.
    expect(sent!.machines.rows.length, 4);
    expect(sent!.choices[ChoiceKey.kind], {'electrical'});
    await t.tap(find.byKey(const Key('report_pdf_btn')));
    await t.pumpAndSettle();
    expect(format, ReportFormatKind.pdf);

    await t.tap(find.byKey(const Key('kind_electrical')));
    await t.tap(find.byKey(const Key('report_view_machine')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('stop_row_BN02')), findsOneWidget);
    await t.tap(find.byType(ChoiceChip).last); // drawing
    await t.pumpAndSettle();
    expect(find.byKey(const Key('stop_row_BN02')), findsNothing);
    expect(find.byKey(const Key('stop_row_DR01')), findsOneWidget);
  });

  testWidgets('each type has its part, ten of a long one until it is opened', (t) async {
    await _pump(t, StopReportScreen(
      repository: const _LongReport(),
      initialPeriod: ReportPeriod.of(PeriodKind.lastMonth),
    ), size: const Size(390, 3200));
    expect(find.byKey(const Key('section_mechanical')), findsOneWidget);
    expect(find.byKey(const Key('section_electrical')), findsOneWidget);
    expect(find.text('مفيش في الفترة دي'), findsOneWidget);
    expect(find.text('12 توقف · 1 ساعة'), findsOneWidget);
    // A maintenance supervisor is not shown internal stops: no part, no tile and no zero.
    expect(find.byKey(const Key('section_internal')), findsNothing);
    expect(find.byKey(const Key('kind_internal')), findsNothing);
    expect(find.textContaining('مش ظاهرة لحسابك'), findsOneWidget);
    expect(find.byType(StopEventRow), findsNWidgets(10));
    await t.tap(find.byKey(const Key('section_all_mechanical')));
    await t.pumpAndSettle();
    expect(find.byType(StopEventRow), findsNWidgets(12));
    expect(find.byKey(const Key('section_electrical')), findsNothing);
  });

  testWidgets('a long type opens at the top of its own list', (t) async {
    await _pump(t, StopReportScreen(repository: const _LongReport(), initialPeriod: ReportPeriod.of(PeriodKind.lastMonth)));
    final all = find.byKey(const Key('section_all_mechanical'));
    await t.scrollUntilVisible(all, 300,
        scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first);
    await t.ensureVisible(all);
    await t.pumpAndSettle();
    await t.tap(all);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('report_search')).hitTestable(), findsOneWidget);
  });

  testWidgets('all five types with big counts fit a narrow phone', (t) async {
    await _pump(t, StopReportScreen(
      repository: const _EveryType(),
      initialPeriod: ReportPeriod.of(PeriodKind.lastMonth),
    ), size: const Size(320, 900));
    for (final kind in StopKind.values) {
      expect(find.byKey(Key('kind_${kind.name}')), findsOneWidget);
    }
    expect(find.text('150'), findsNWidgets(5));
  });

  testWidgets('internal stops say what they were for', (t) async {
    await _pump(t, StopReportScreen(
      repository: const FakeMachineReportRepository(),
      initialPeriod: ReportPeriod.of(PeriodKind.lastMonth),
      initialKind: StopKind.internal,
    ), size: const Size(320, 1600));
    expect(find.byKey(const Key('section_internal')), findsOneWidget);
    expect(find.text('حسب السبب'), findsOneWidget);
    expect(find.text('حسب الوردية اللي بدأ فيها'), findsOneWidget);
    expect(find.byKey(const Key('section_mechanical')), findsNothing);
  });

  testWidgets('report fits a narrow phone', (t) async {
    await _pump(t, const StopReportScreen(repository: FakeMachineReportRepository()), size: const Size(320, 640));
    expect(find.byKey(const Key('kind_mechanical')), findsOneWidget);
  });

  testWidgets('both pages offer a retry when there is no connection', (t) async {
    const offline = FakeMachineReportRepository(fails: true);
    await _pump(t, const StopReportScreen(repository: offline));
    expect(find.text('مفيش اتصال. حاول تاني.'), findsOneWidget);
    await _pump(t, const PlantAnalyticsScreen(repository: offline));
    expect(find.text('مفيش اتصال. حاول تاني.'), findsOneWidget);
  });

  testWidgets('analytics on a narrow phone', (t) async {
    await _pump(t, const PlantAnalyticsScreen(repository: FakeMachineReportRepository()), size: const Size(320, 640));
    expect(find.byKey(const Key('report_running_percent')), findsOneWidget);
    await t.drag(find.byType(SingleChildScrollView).last, const Offset(0, -900));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('stop_row_BN02')), findsOneWidget);
  });
}

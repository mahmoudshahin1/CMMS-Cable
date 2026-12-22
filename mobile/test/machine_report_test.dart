import 'package:excel/excel.dart' as xl;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/localization/locale_cubit.dart';
import 'package:orning_and_evening_remembrances/features/analytics/presentation/screens/plant_analytics_screen.dart';
import 'package:orning_and_evening_remembrances/features/auth/data/mock_users.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/machine_report.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/data/stop_report_file.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/report_period.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/stop_event.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/presentation/screens/stop_report_screen.dart';

import 'helpers/fake_auth_repository.dart';
import 'helpers/fake_machine_report_repository.dart';
import 'helpers/golden_fonts.dart';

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

  test('the Excel file has a summary, every stop and one line per machine', () async {
    final period = ReportPeriod.of(PeriodKind.lastMonth);
    final events = await const FakeMachineReportRepository().stopEvents(period.from, period.to);
    final bytes = buildStopReportFile(StopReportData(
      events: events, machines: report, period: period, scope: 'كل الأقسام', isArabic: true,
      departmentName: (c) => c, statusName: (_) => 'اتقفل',
    ));
    final book = xl.Excel.decodeBytes(bytes);
    expect(book.tables.keys, containsAll(['الملخص', 'التفاصيل', 'حسب الماكينة']));
    expect(book.tables.length, 3);
    expect(book.tables['التفاصيل']!.maxRows, 4);
    expect(book.tables['حسب الماكينة']!.maxRows, 3);
    expect(book.tables['التفاصيل']!.rows[1][6]!.value.toString(), 'ميكانيكا');
    expect(book.tables['التفاصيل']!.isRTL, isTrue);
  });

  testWidgets('report: type, department, by machine, and what gets sent', (t) async {
    StopReportData? sent;
    await _pump(t, StopReportScreen(
      repository: const FakeMachineReportRepository(),
      share: (data) async => sent = data,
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
    expect(sent!.events.map((e) => e.id), ['e1']);
    expect(sent!.machines.rows.map((r) => r.code), ['BN02']);
    expect(sent!.scope, contains('كهرباء'));

    await t.tap(find.byKey(const Key('kind_electrical')));
    await t.tap(find.byKey(const Key('report_view_machines')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('stop_row_BN02')), findsOneWidget);
    await t.tap(find.byType(ChoiceChip).last); // drawing
    await t.pumpAndSettle();
    expect(find.byKey(const Key('stop_row_BN02')), findsNothing);
    expect(find.byKey(const Key('stop_row_DR01')), findsOneWidget);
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

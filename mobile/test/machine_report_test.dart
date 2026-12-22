import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/localization/locale_cubit.dart';
import 'package:orning_and_evening_remembrances/features/analytics/presentation/screens/plant_analytics_screen.dart';
import 'package:orning_and_evening_remembrances/features/auth/data/mock_users.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/machine_report.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/presentation/screens/machine_month_report_screen.dart';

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

  testWidgets('month report: summary, stopped machines and department filter', (t) async {
    await _pump(t, const MachineMonthReportScreen(repository: FakeMachineReportRepository()));
    expect(find.text('88%'), findsWidgets);
    expect(find.byKey(const Key('stop_row_BN02')), findsOneWidget);
    expect(find.byKey(const Key('stop_row_DR01')), findsOneWidget);
    expect(find.text('واقفة دلوقتي من غير بلاغ (1)'), findsOneWidget);
    expect(find.text('شغالة من غير توقف (1)'), findsOneWidget);

    await t.tap(find.byType(ChoiceChip).last); // drawing
    await t.pumpAndSettle();
    expect(find.byKey(const Key('stop_row_BN02')), findsNothing);
    expect(find.byKey(const Key('stop_row_DR01')), findsOneWidget);
  });

  testWidgets('month report: cannot step into the future', (t) async {
    await _pump(t, const MachineMonthReportScreen(repository: FakeMachineReportRepository()));
    IconButton next() => t.widget<IconButton>(find.byKey(const Key('month_next')));
    expect(next().onPressed, isNull);
    await t.tap(find.byKey(const Key('month_previous')));
    await t.pumpAndSettle();
    expect(next().onPressed, isNotNull);
    // Today's status says nothing about an earlier month.
    expect(find.textContaining('من غير بلاغ'), findsNothing);
  });

  testWidgets('both pages offer a retry when there is no connection', (t) async {
    const offline = FakeMachineReportRepository(fails: true);
    await _pump(t, const MachineMonthReportScreen(repository: offline));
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

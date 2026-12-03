import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/localization/locale_cubit.dart';
import 'package:orning_and_evening_remembrances/features/analytics/presentation/cubit/analytics_cubit.dart';
import 'package:orning_and_evening_remembrances/features/analytics/presentation/screens/plant_analytics_screen.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/department_type.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/machine_status.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/models/machine_model.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/models/process_log_model.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/repositories/machine_repository.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/cubit/machine_cubit.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/screens/machine_detail_screen.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/screens/plant_overview_screen.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/screens/qr_machine_scanner_screen.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/widgets/downtime_report_sheet.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/widgets/production_update_sheet.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/widgets/scanned_machine_sheet.dart';
import 'package:orning_and_evening_remembrances/features/auth/data/mock_users.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/downtime/domain/repositories/downtime_repository.dart';
import 'package:orning_and_evening_remembrances/features/downtime/presentation/cubit/downtime_cubit.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/repositories/work_order_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_cubit.dart';

import 'helpers/fake_auth_repository.dart';

class _FakeMachineRepo implements MachineRepository {
  final List<MachineModel> machines;
  final List<ProcessLogModel> logs = [];
  _FakeMachineRepo(this.machines);

  @override
  Future<List<MachineModel>> getAllMachines() async => machines;
  @override
  Future<List<MachineModel>> refreshFromRemote() async => machines;
  @override
  Future<void> saveProcessLog(ProcessLogModel log) async => logs.add(log);
  @override
  Future<List<ProcessLogModel>> getProcessLogsForMachine(String id) async =>
      logs.where((l) => l.machineId == id).toList();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDowntimeRepo implements DowntimeRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWorkOrderRepo implements WorkOrderRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _machines = [
  MachineModel(
    id: 'm1',
    code: 'CCV-1',
    name: 'مكبس البثق 1',
    department: DepartmentType.ccv,
    status: MachineStatus.downtimeMaintenance,
    subCategory: 'Extruder',
  ),
  MachineModel(
    id: 'm2',
    code: 'DRW-2',
    name: 'Drawing line 2',
    department: DepartmentType.drawing,
    status: MachineStatus.running,
    subCategory: 'Drawing',
    currentSpeedMpm: 142,
  ),
  MachineModel(
    id: 'm3',
    code: 'RWD-1',
    name: 'Rewinding line with a very long machine name here',
    department: DepartmentType.rewinding,
    status: MachineStatus.idle,
    subCategory: 'Rewinder',
  ),
  MachineModel(
    id: 'm4',
    code: 'CCV-2',
    name: 'مكبس البثق 2',
    department: DepartmentType.ccv,
    status: MachineStatus.underRepair,
    subCategory: 'Extruder',
  ),
];

_FakeMachineRepo? _lastRepo;

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  required String lang,
  required Brightness brightness,
  Size size = const Size(390, 844),
}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.windows;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  final repo = _FakeMachineRepo(List.of(_machines));
  _lastRepo = repo;
  final machineCubit = MachineCubit(repo);
  await machineCubit.loadMachines();
  final auth = AuthCubit(FakeAuthRepository())
    ..switchUser(MockUsers.maintenanceSupervisor);
  final locale = LocaleCubit()..emit(Locale(lang));
  final downtime = DowntimeCubit(
    downtimeRepository: _FakeDowntimeRepo(),
    machineRepository: repo,
  );
  final workOrders = WorkOrderCubit(_FakeWorkOrderRepo());
  final analytics = AnalyticsCubit(
    machineCubit: machineCubit,
    downtimeCubit: downtime,
    workOrderCubit: workOrders,
  );

  await tester.pumpWidget(
    MultiBlocProvider(
      providers: [
        BlocProvider.value(value: auth),
        BlocProvider.value(value: locale),
        BlocProvider.value(value: machineCubit),
        BlocProvider.value(value: downtime),
        BlocProvider.value(value: workOrders),
        BlocProvider.value(value: analytics),
      ],
      child: MaterialApp(
        locale: Locale(lang),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: ThemeData(
          fontFamily: 'Roboto',
          brightness: brightness,
          scaffoldBackgroundColor: brightness == Brightness.dark
              ? const Color(0xFF0F172A)
              : const Color(0xFFF2F5FA),
        ),
        home: child,
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
}

Widget _sheetHost(void Function(BuildContext) open) {
  return Builder(
    builder: (context) => Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () => open(context),
          child: const Text('open'),
        ),
      ),
    ),
  );
}

Future<void> _loadRoboto() async {
  // Default test font (Ahem) makes every glyph a full-width square, which
  // fakes overflows; use the SDK's Roboto when available for real metrics.
  final dir = Directory('C:/src/flutter/bin/cache/artifacts/material_fonts');
  final regular = File('${dir.path}/roboto-regular.ttf');
  final bold = File('${dir.path}/roboto-bold.ttf');
  if (!regular.existsSync() || !bold.existsSync()) return;
  final loader = FontLoader('Roboto')
    ..addFont(Future.value(ByteData.view(regular.readAsBytesSync().buffer)))
    ..addFont(Future.value(ByteData.view(bold.readAsBytesSync().buffer)));
  await loader.load();
}

void main() {
  setUpAll(_loadRoboto);

  for (final lang in ['ar', 'en']) {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      final tag = '$lang/${brightness.name}';

      testWidgets('plant floor renders without overflow [$tag]', (t) async {
        await _pump(t, const PlantOverviewScreen(),
            lang: lang, brightness: brightness);
        expect(find.text(lang == 'ar' ? 'أرضية المصنع' : 'Plant Floor'),
            findsOneWidget);
      });

      testWidgets('analytics renders without overflow [$tag]', (t) async {
        await _pump(t, const PlantAnalyticsScreen(),
            lang: lang, brightness: brightness);
        expect(find.byType(PlantAnalyticsScreen), findsOneWidget);
        await t.drag(find.byType(SingleChildScrollView).first,
            const Offset(0, -900));
        await t.pump();
      });

      testWidgets('scanner renders without overflow [$tag]', (t) async {
        await _pump(t, const QrMachineScannerScreen(),
            lang: lang, brightness: brightness);
        expect(find.byType(QrMachineScannerScreen), findsOneWidget);
        await t.enterText(find.byType(TextField), 'ccv-1');
        await t.testTextInput.receiveAction(TextInputAction.search);
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
        expect(find.byType(MachineDetailScreen), findsOneWidget);
      });

      testWidgets('downtime sheet renders [$tag]', (t) async {
        await _pump(
          t,
          _sheetHost((c) => DowntimeReportSheet.show(c, _machines.first)),
          lang: lang,
          brightness: brightness,
        );
        await t.tap(find.text('open'));
        await t.pump(const Duration(milliseconds: 500));
        expect(find.byType(DowntimeReportSheet), findsOneWidget);
      });

      testWidgets('production sheet renders [$tag]', (t) async {
        await _pump(
          t,
          _sheetHost((c) => ProductionUpdateSheet.show(c, _machines[1])),
          lang: lang,
          brightness: brightness,
        );
        await t.tap(find.text('open'));
        await t.pump(const Duration(milliseconds: 500));
        expect(find.byType(ProductionUpdateSheet), findsOneWidget);
      });
    }
  }

  for (final lang in ['ar', 'en']) {
    testWidgets('narrow 320px screens render without overflow [$lang]',
        (t) async {
      const narrow = Size(320, 640);
      await _pump(t, const PlantOverviewScreen(),
          lang: lang, brightness: Brightness.light, size: narrow);
      await _pump(t, const PlantAnalyticsScreen(),
          lang: lang, brightness: Brightness.light, size: narrow);
      await _pump(t, const QrMachineScannerScreen(),
          lang: lang, brightness: Brightness.light, size: narrow);
      await t.enterText(find.byType(TextField), 'ccv-1');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(MachineDetailScreen), findsOneWidget);
    });
  }

  testWidgets('production sheet persists a process log', (t) async {
    await _pump(
      t,
      _sheetHost((c) => ProductionUpdateSheet.show(c, _machines[1])),
      lang: 'en',
      brightness: Brightness.light,
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();

    // Invalid input is rejected and nothing is stored.
    await t.enterText(find.byType(TextField).at(0), 'abc');
    await t.tap(find.text('Save reading'));
    await t.pump();
    expect(_lastRepo!.logs, isEmpty);

    await t.enterText(find.byType(TextField).at(0), '150');
    await t.enterText(find.byType(TextField).at(1), '500');
    await t.tap(find.text('Save reading'));
    await t.pumpAndSettle();

    expect(_lastRepo!.logs, hasLength(1));
    final log = _lastRepo!.logs.single;
    expect(log.machineId, 'm2');
    expect(log.speedMpm, 150);
    expect(log.meterCount, 500);
    expect(find.byType(ProductionUpdateSheet), findsNothing);
  });
}

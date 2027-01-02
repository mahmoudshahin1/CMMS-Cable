import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/chronology/plant_shift.dart';
import 'package:orning_and_evening_remembrances/core/config/app_config.dart';
import 'package:orning_and_evening_remembrances/core/localization/locale_cubit.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_command.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/department_type.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/machine_status.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/models/machine_model.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/repositories/machine_repository.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/cubit/machine_cubit.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/cubit/machine_state.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/downtime/domain/models/downtime_log_model.dart';
import 'package:orning_and_evening_remembrances/features/downtime/domain/repositories/downtime_repository.dart';
import 'package:orning_and_evening_remembrances/features/downtime/presentation/cubit/downtime_cubit.dart';
import 'package:orning_and_evening_remembrances/features/downtime/presentation/cubit/downtime_state.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/data/machine_report_repository.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/stop_event.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/repositories/work_order_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_cubit.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_state.dart';

import 'fake_auth_repository.dart';

const dr01 = MachineModel(
  id: 'm-dr01', code: 'DR01', name: 'Copper Drawing Line 01', department: DepartmentType.drawing,
  status: MachineStatus.running, subCategory: 'drawing',
);

class _Machines implements MachineRepository {
  @override
  Future<List<MachineModel>> getAllMachines() async => const [dr01];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Orders implements WorkOrderRepository {
  @override
  Future<List<WorkOrderModel>> getAllWorkOrders() async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Logs implements DowntimeRepository {
  @override
  Future<List<DowntimeLogModel>> getAllDowntimeLogs() async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Answers in place of the server: remembers every stop sent, and can refuse or be out of reach.
class FakeStops extends MachineReportRepository {
  final List<OutboxCommand> sent = [];
  final List<OutboxCommand> waiting = [];
  final List<StopEvent> events;
  final List<String?> asked = [];
  Object? error;

  /// The server takes its time: this is its answer.
  final Future<void>? answer;
  FakeStops({this.events = const [], this.error, this.answer});

  @override
  Future<void> sendStop(OutboxCommand command) async {
    sent.add(command);
    await answer;
    final e = error;
    if (e != null) throw e;
  }

  @override
  Future<void> keepForLater(OutboxCommand command) async => waiting.add(command);

  @override
  Future<List<StopEvent>> stopEvents(DateTime from, DateTime to,
      {String? machineId, DateTime? before, bool repairs = false}) async {
    asked.add(machineId);
    return events;
  }
}

StopEvent stopEvent(String id, String cause, double hours, DateTime at,
        {PlantShift? shift, StopKind kind = StopKind.internal}) =>
    StopEvent(
      id: id, machineId: dr01.id, code: dr01.code, name: dr01.name, department: 'drawing', kind: kind,
      title: cause, status: 'closed', startedAt: at, endedAt: at.add(Duration(minutes: (hours * 60).round())),
      hours: hours, shift: shift, shiftDay: shift == null ? null : DateTime(at.year, at.month, at.day),
    );

/// The admin's settings, with [permissions] for the signed-in person.
void useConfig(List<String> permissions, {String internalStops = 'on'}) {
  AppConfig.instance.setForTest({
    'permissions': permissions,
    'settings': {
      'features': '{"internal_stops":"$internalStops"}',
      'internal_stop_reasons': '["تغيير مقاس","راحة","تنظيف"]',
      'shifts': '{"shift1":"07:30","shift2":"15:30","shift3":"23:00"}',
    },
  });
  addTearDown(() => AppConfig.instance.setForTest(null));
}

Future<void> pumpFor(WidgetTester t, UserModel user, Widget screen, {String language = 'ar', Size size = const Size(390, 844)}) async {
  t.view.physicalSize = size * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final locale = Locale(language);
  await t.pumpWidget(MultiBlocProvider(
    providers: [
      BlocProvider(create: (_) => AuthCubit(FakeAuthRepository())..switchUser(user)),
      BlocProvider(create: (_) => LocaleCubit()..emit(locale)),
      BlocProvider(
        create: (_) => MachineCubit(_Machines())
          ..emit(const MachineLoaded(allMachines: [dr01], filteredMachines: [dr01])),
      ),
      BlocProvider(
        create: (_) => WorkOrderCubit(_Orders())
          ..emit(const WorkOrderLoaded(allWorkOrders: [], activeWorkOrders: [])),
      ),
      BlocProvider(
        create: (_) => DowntimeCubit(downtimeRepository: _Logs(), machineRepository: _Machines())
          ..emit(const DowntimeLoaded(allLogs: [], activeLogs: [])),
      ),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: locale,
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: AppTheme.build(Brightness.light, locale),
      home: screen,
    ),
  ));
  await t.pumpAndSettle();
}

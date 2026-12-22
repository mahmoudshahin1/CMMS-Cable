import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:orning_and_evening_remembrances/features/assets/domain/enums/department_type.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/machine_status.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/models/machine_model.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/repositories/machine_repository.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/cubit/machine_cubit.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/cubit/machine_state.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/repositories/auth_repository.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_state.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/logic/my_work_filter.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/repositories/work_order_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_cubit.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_state.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/screens/work_orders_list_screen.dart';

class _FakeAuthRepo implements AuthRepository {
  final UserModel user;
  _FakeAuthRepo(this.user);
  @override
  UserModel? get cachedUser => user;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMachineRepo implements MachineRepository {
  final List<MachineModel> machines;
  _FakeMachineRepo(this.machines);
  @override
  Future<List<MachineModel>> getAllMachines() async => machines;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWorkOrderRepo implements WorkOrderRepository {
  final List<WorkOrderModel> orders;
  _FakeWorkOrderRepo(this.orders);
  @override
  Future<List<WorkOrderModel>> getAllWorkOrders() async => orders;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StubAuthCubit extends AuthCubit {
  _StubAuthCubit(UserModel user) : super(_FakeAuthRepo(user)) {
    emit(Authenticated(user));
  }
}

class _StubMachineCubit extends MachineCubit {
  _StubMachineCubit(List<MachineModel> machines)
    : super(_FakeMachineRepo(machines)) {
    emit(MachineLoaded(allMachines: machines, filteredMachines: machines));
  }
}

class _StubWorkOrderCubit extends WorkOrderCubit {
  final List<WorkOrderModel> _orders;
  _StubWorkOrderCubit(this._orders) : super(_FakeWorkOrderRepo(_orders)) {
    emit(WorkOrderLoaded(allWorkOrders: _orders, activeWorkOrders: _orders));
  }

  @override
  Future<void> loadWorkOrders({bool silent = false}) async {
    emit(WorkOrderLoaded(allWorkOrders: _orders, activeWorkOrders: _orders));
  }
}

WorkOrderModel _wo({
  required String id,
  String title = 'Motor fault',
  String machineId = 'm-1',
  WorkOrderStatus status = WorkOrderStatus.assigned,
  Priority priority = Priority.medium,
  String? assignee = 'tech-1',
  DateTime? createdAt,
  DateTime? dueAt,
  String? code,
}) {
  return WorkOrderModel(
    id: id,
    code: code,
    title: title,
    description: 'desc',
    machineId: machineId,
    type: WorkOrderType.breakdown,
    status: status,
    priority: priority,
    assignedToTechnicianId: assignee,
    createdAt: createdAt ?? DateTime.utc(2026, 12, 4, 8, 0),
    dueAt: dueAt,
  );
}

void main() {
  final now = DateTime.utc(2026, 12, 4, 12, 0, 0);

  test('filterMyWork filters per tab for technician and supervisor', () {
    final openUnassigned = _wo(
      id: 'wo-open',
      status: WorkOrderStatus.open,
      assignee: null,
      dueAt: now.add(const Duration(hours: 2)),
    );
    final assignedTech = _wo(
      id: 'wo-assigned',
      status: WorkOrderStatus.assigned,
      assignee: 'tech-1',
      dueAt: now.add(const Duration(hours: 2)),
    );
    final inProgress = _wo(
      id: 'wo-active',
      status: WorkOrderStatus.inProgress,
      dueAt: now.subtract(const Duration(minutes: 10)),
    );
    final pendingParts = _wo(
      id: 'wo-parts',
      status: WorkOrderStatus.pendingParts,
      dueAt: now.add(const Duration(hours: 5)),
    );
    final completedPastDue = _wo(
      id: 'wo-done',
      status: WorkOrderStatus.completed,
      dueAt: now.subtract(const Duration(hours: 3)),
    );

    final all = [
      openUnassigned,
      assignedTech,
      inProgress,
      pendingParts,
      completedPastDue,
    ];

    expect(
      filterMyWork(all, tab: MyWorkTab.all, query: '', now: now).length,
      5,
    );
    // Technician requests = assigned (not started)
    expect(
      filterMyWork(
        all,
        tab: MyWorkTab.requests,
        query: '',
        now: now,
        isSupervisor: false,
      ).map((w) => w.id),
      ['wo-assigned'],
    );
    // Supervisor requests = open + unassigned
    expect(
      filterMyWork(
        all,
        tab: MyWorkTab.requests,
        query: '',
        now: now,
        isSupervisor: true,
      ).map((w) => w.id),
      ['wo-open'],
    );
    // For a supervisor every report sits in exactly one stage.
    List<String> stage(MyWorkTab tab) =>
        filterMyWork(all, tab: tab, query: '', now: now, isSupervisor: true).map((w) => w.id).toList();
    expect(stage(MyWorkTab.active), ['wo-assigned', 'wo-active', 'wo-parts']);
    expect(stage(MyWorkTab.review), ['wo-done']);
    // Active = inProgress + pendingParts
    expect(
      filterMyWork(
        all,
        tab: MyWorkTab.active,
        query: '',
        now: now,
      ).map((w) => w.id),
      ['wo-active', 'wo-parts'],
    );
    // Overdue = past due AND open/assigned/inProgress/pendingParts (not completed)
    expect(
      filterMyWork(
        all,
        tab: MyWorkTab.overdue,
        query: '',
        now: now,
      ).map((w) => w.id),
      ['wo-active'],
    );
  });

  test('overdue boundary: dueAt == now is NOT overdue, 1s earlier IS overdue', () {
    final exactNow = _wo(
      id: 'wo-exact',
      status: WorkOrderStatus.assigned,
      dueAt: now,
    );
    final oneSecPast = _wo(
      id: 'wo-past',
      status: WorkOrderStatus.assigned,
      dueAt: now.subtract(const Duration(seconds: 1)),
    );
    expect(isWorkOrderOverdue(exactNow, now), isFalse);
    expect(isWorkOrderOverdue(oneSecPast, now), isTrue);
  });

  test('filterMyWork searches by machine code, title, and WO number', () {
    final list = [
      _wo(id: 'abcdef12-0000', title: 'Wire break', machineId: 'm-dr01', code: 'DR01-007'),
      _wo(id: '99999999-0000', title: 'Belt slip', machineId: 'm-ex02'),
    ];
    final machines = {
      'm-dr01': (code: 'DR01', name: 'Copper Drawing 01'),
      'm-ex02': (code: 'EX02', name: 'Extruder Line 02'),
    };

    expect(
      filterMyWork(
        list,
        tab: MyWorkTab.all,
        query: 'dr01',
        now: now,
        machinesById: machines,
      ).map((w) => w.id),
      ['abcdef12-0000'],
    );
    expect(
      filterMyWork(
        list,
        tab: MyWorkTab.all,
        query: 'dr01-007',
        now: now,
        machinesById: machines,
      ).map((w) => w.id),
      ['abcdef12-0000'],
    );
    expect(
      filterMyWork(
        list,
        tab: MyWorkTab.all,
        query: 'belt',
        now: now,
        machinesById: machines,
      ).map((w) => w.id),
      ['99999999-0000'],
    );
  });

  test('pickNextWorkOrder prefers highest priority then earliest dueAt', () {
    final highEarly = _wo(
      id: 'high-early',
      priority: Priority.high,
      dueAt: now.add(const Duration(hours: 1)),
    );
    final critLate = _wo(
      id: 'crit-late',
      priority: Priority.critical,
      dueAt: now.add(const Duration(hours: 4)),
    );
    final critEarly = _wo(
      id: 'crit-early',
      priority: Priority.critical,
      dueAt: now.add(const Duration(hours: 2)),
    );

    expect(
      pickNextWorkOrder([highEarly, critLate, critEarly])?.id,
      'crit-early',
    );
  });

  testWidgets(
    'WorkOrdersListScreen keeps search field and tabs pinned after scrolling 2000px',
    (tester) async {
      const tech = UserModel(
        id: 'tech-1',
        name: 'Ali Tech',
        email: 'ali@test.local',
        role: UserRole.maintenanceTech,
        department: DepartmentType.drawing,
      );
      const machine = MachineModel(
        id: 'm-1',
        code: 'DR01',
        name: 'Copper Drawing 01',
        department: DepartmentType.drawing,
        status: MachineStatus.running,
        subCategory: 'drawing',
      );
      final manyOrders = List.generate(
        25,
        (i) => _wo(
          id: 'wo-scroll-${i.toString().padLeft(2, '0')}',
          title: 'Work order #$i',
          machineId: 'm-1',
          status: WorkOrderStatus.inProgress,
          assignee: 'tech-1',
          createdAt: DateTime.utc(2026, 12, 4, 8, i),
          dueAt: DateTime.utc(2026, 12, 4, 6, 0),
        ),
      );

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<AuthCubit>(create: (_) => _StubAuthCubit(tech)),
            BlocProvider<MachineCubit>(
              create: (_) => _StubMachineCubit([machine]),
            ),
            BlocProvider<WorkOrderCubit>(
              create: (_) => _StubWorkOrderCubit(manyOrders),
            ),
          ],
          child: const MaterialApp(
            locale: Locale('ar'),
            supportedLocales: [Locale('ar'), Locale('en')],
            localizationsDelegates: [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: WorkOrdersListScreen(assignedOnly: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Scroll the CustomScrollView down by 2000px
      await tester.drag(
        find.byType(CustomScrollView),
        const Offset(0, -2000),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('my_work_search_field')).hitTestable(),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('my_work_tab_overdue')).hitTestable(),
        findsOneWidget,
      );
    },
  );
}

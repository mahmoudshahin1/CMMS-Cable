import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/config/app_config.dart';
import 'package:orning_and_evening_remembrances/core/sync/presentation/refusal_listener.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/models/machine_model.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/repositories/machine_repository.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/cubit/machine_cubit.dart';
import 'package:orning_and_evening_remembrances/features/auth/data/mock_users.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/core/errors/security_exceptions.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/logic/work_order_handshake_mutator.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/repositories/work_order_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_cubit.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/screens/work_order_detail_screen.dart';

import 'helpers/fake_auth_repository.dart';

class _Orders implements WorkOrderRepository {
  final WorkOrderModel order;
  final List<Symbol> done = [];
  Map<Symbol, dynamic> last = const {};
  Object? refuse;
  _Orders(this.order);

  @override
  Future<List<WorkOrderModel>> getAllWorkOrders() async => [order];

  @override
  dynamic noSuchMethod(Invocation invocation) async {
    if (refuse != null) throw refuse!;
    done.add(invocation.memberName);
    last = invocation.namedArguments;
  }
}

class _Machines implements MachineRepository {
  @override
  Future<List<MachineModel>> getAllMachines() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) async {}
}

void main() {
  const lead = MockUsers.maintenanceSupervisor;
  const technician = MockUsers.mechanicalTech;

  WorkOrderModel order(WorkOrderStatus status, {String? technicianId, String? failureCode, WorkOrderType type = WorkOrderType.breakdown}) =>
      WorkOrderModel(
        id: 'wo-1',
        title: 'Motor',
        description: '',
        machineId: 'DR01',
        type: type,
        status: status,
        priority: Priority.high,
        createdAt: DateTime.now().subtract(const Duration(hours: 1)),
        startedAt: DateTime.now().subtract(const Duration(minutes: 30, seconds: 5)),
        assignedToTechnicianId: technicianId,
        acknowledgedAt: DateTime.now(),
        rootCause: 'worn',
        actionsTaken: 'changed',
        failureCode: failureCode,
        failureCategories: const ['mechanical'],
      );

  void allow(List<String> permissions) {
    AppConfig.instance.setForTest({'permissions': permissions});
    addTearDown(() => AppConfig.instance.setForTest(null));
  }

  Future<_Orders> open(WidgetTester tester, UserModel user, WorkOrderModel wo, {Object? refuse}) async {
    final orders = _Orders(wo)..refuse = refuse;
    final auth = AuthCubit(FakeAuthRepository())..switchUser(user);
    final cubit = WorkOrderCubit(orders);
    final machines = MachineCubit(_Machines());
    addTearDown(auth.close);
    addTearDown(cubit.close);
    addTearDown(machines.close);
    await cubit.loadWorkOrders();
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider.value(value: auth),
          BlocProvider.value(value: cubit),
          BlocProvider.value(value: machines),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: RefusalListener(child: WorkOrderDetailScreen(workOrder: wo)),
        ),
      ),
    );
    await tester.pump();
    return orders;
  }

  Finder button(String key) => find.byKey(Key(key));

  testWidgets('both rights: the machine is tried and the report closed in one step', (tester) async {
    allow(['order_test', 'order_close']);
    final orders = await open(tester, lead, order(WorkOrderStatus.completed, technicianId: technician.id));
    expect(find.text('شغالة، اقفل البلاغ'), findsOneWidget);

    await tester.tap(button('test_and_close_btn'));
    await tester.pumpAndSettle();
    expect(orders.done, isEmpty);
    await tester.tap(button('test_and_close_confirm'));
    await tester.pumpAndSettle();
    expect(orders.done, [#confirmTestRun, #approveAndClose]);
    expect(find.text('الماكينة شغالة والبلاغ اتقفل.'), findsOneWidget);
  });

  testWidgets('whoever repaired it cannot close it with the test', (tester) async {
    allow(['order_test', 'order_close']);
    await open(tester, lead, order(WorkOrderStatus.completed, technicianId: lead.id));
    expect(button('test_and_close_btn'), findsNothing);
  });

  testWidgets('a refusal shows the reason and no success', (tester) async {
    allow(['order_close']);
    await open(
      tester,
      lead,
      order(WorkOrderStatus.verified, technicianId: technician.id),
      refuse: Exception('FORBIDDEN: reviewer_must_differ'),
    );
    await tester.tap(button('review_approve_btn'));
    await tester.pumpAndSettle();
    expect(find.text('اللي صلّح مينفعش يقفل البلاغ بنفسه'), findsOneWidget);
    expect(find.text('البلاغ اتقفل.'), findsNothing);
  });

  testWidgets('a lead starts a reported fault at once and assigning stays optional', (tester) async {
    allow(['order_assign', 'order_execute']);
    final orders = await open(tester, lead, order(WorkOrderStatus.open, type: WorkOrderType.corrective));
    expect(button('cwo_hs_self_assign_btn'), findsOneWidget);
    expect(button('cwo_hs_assign_btn'), findsOneWidget);
    await tester.tap(button('cwo_hs_self_assign_btn'));
    await tester.pumpAndSettle();
    expect(orders.done, [#startRepair]);
  });

  test('starting an open fault binds it to the lead', () {
    allow(['order_assign', 'order_execute']);
    final started = WorkOrderHandshakeMutator.applyStartRepair(order(WorkOrderStatus.open), lead);
    expect(started.status, WorkOrderStatus.inProgress);
    expect(started.assignedToTechnicianId, lead.id);
    expect(started.assignedBySupervisorId, lead.id);
  });

  test('a technician cannot start an unassigned open fault', () {
    allow(['order_execute']);
    expect(
      () => WorkOrderHandshakeMutator.applyStartRepair(order(WorkOrderStatus.open), technician),
      throwsA(isA<UnauthorizedRoleException>()),
    );
  });

    testWidgets('taking a repair oneself needs the right to repair', (tester) async {
    allow(['order_assign']);
    await open(tester, lead, order(WorkOrderStatus.open));
    expect(button('cwo_hs_assign_btn'), findsOneWidget);
    expect(button('cwo_hs_self_assign_btn'), findsNothing);
  });

  testWidgets('the technician can still be changed before the repair starts', (tester) async {
    allow(['order_assign']);
    await open(tester, lead, order(WorkOrderStatus.assigned, technicianId: technician.id));
    expect(button('change_technician_btn'), findsOneWidget);
  });

  testWidgets('finishing takes one tap and sends the kind of the chosen code', (tester) async {
    allow(['order_execute']);
    final orders = await open(
      tester,
      technician,
      order(WorkOrderStatus.inProgress, technicianId: technician.id, failureCode: 'ELEC-MOTOR'),
    );
    expect(find.textContaining('00:30:'), findsOneWidget);
    await tester.tap(button('cwo_hs_complete_btn'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(orders.done, [#completeWorkOrder]);
    expect(orders.last[#failureCategories], ['mechanical', 'electrical']);
    expect(orders.last[#downtimeMinutes], isNull);
  });
}

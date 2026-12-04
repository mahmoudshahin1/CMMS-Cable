import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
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
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/repositories/work_order_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_cubit.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_state.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/global_open_forms_strip.dart';

class _FakeAuthRepo implements AuthRepository {
  @override
  UserModel? get cachedUser => null;
  @override
  Future<UserModel> signIn({required String email, required String password}) =>
      throw UnimplementedError();
  @override
  Future<void> signOut() async {}
  @override
  Future<UserModel> getUserProfile(String userId) => throw UnimplementedError();
  @override
  Future<List<UserModel>> getUsersByRole(String role, {String? speciality}) async => [];
  @override
  List<UserModel> getLocalUsersByRole(String role, {String? speciality}) => [];
}

class _StubAuthCubit extends AuthCubit {
  _StubAuthCubit(UserModel user) : super(_FakeAuthRepo()) {
    emit(Authenticated(user));
  }
}

class _FakeMachineRepo implements MachineRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _StubMachineCubit extends MachineCubit {
  _StubMachineCubit(List<MachineModel> items) : super(_FakeMachineRepo()) {
    emit(MachineLoaded(allMachines: items, filteredMachines: items));
  }
}

class _FakeWoRepo implements WorkOrderRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _StubWoCubit extends WorkOrderCubit {
  _StubWoCubit(List<WorkOrderModel> items) : super(_FakeWoRepo()) {
    emit(WorkOrderLoaded(allWorkOrders: items, activeWorkOrders: items));
  }
}

void main() {
  const mDraw = MachineModel(
    id: 'm1',
    code: 'DRW-01',
    name: 'Drawing 1',
    department: DepartmentType.drawing,
    status: MachineStatus.running,
    subCategory: 'drawing',
  );
  const mStrand = MachineModel(
    id: 'm2',
    code: 'STR-01',
    name: 'Stranding 1',
    department: DepartmentType.stranding,
    status: MachineStatus.running,
    subCategory: 'stranding',
  );

  WorkOrderModel wo(
    String id,
    String machineId,
    WorkOrderStatus status, {
    String? techId,
  }) =>
      WorkOrderModel(
        id: id,
        title: 'WO $id',
        description: '',
        machineId: machineId,
        type: WorkOrderType.breakdown,
        status: status,
        priority: Priority.high,
        assignedToTechnicianId: techId,
        createdAt: DateTime(2026, 1, 1),
      );

  final sampleOrders = [
    wo('wo-1', 'm1', WorkOrderStatus.inProgress, techId: 'tech-1'),
    wo('wo-2', 'm2', WorkOrderStatus.open, techId: 'tech-2'),
    wo('wo-3', 'm1', WorkOrderStatus.completed, techId: 'tech-1'),
  ];

  Widget buildTree(UserModel user, List<WorkOrderModel> orders) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthCubit>(create: (_) => _StubAuthCubit(user)),
        BlocProvider<MachineCubit>(
          create: (_) => _StubMachineCubit(const [mDraw, mStrand]),
        ),
        BlocProvider<WorkOrderCubit>(create: (_) => _StubWoCubit(orders)),
      ],
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.build(Brightness.light, const Locale('ar')),
        home: const Scaffold(body: GlobalOpenFormsStrip()),
      ),
    );
  }

  testWidgets('hidden when no active orders in scope', (tester) async {
    const tech = UserModel(
      id: 'tech-99',
      name: 'Tech',
      email: 't@test.local',
      role: UserRole.maintenanceTech,
    );
    await tester.pumpWidget(buildTree(tech, sampleOrders));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('open_forms_pill')), findsNothing);
  });

  testWidgets('technician sees only own active orders and tapping opens sheet',
      (tester) async {
    const tech = UserModel(
      id: 'tech-1',
      name: 'Tech 1',
      email: 't1@test.local',
      role: UserRole.maintenanceTech,
    );
    await tester.pumpWidget(buildTree(tech, sampleOrders));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('open_forms_pill')), findsOneWidget);
    expect(find.text('جارية (1)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('open_forms_pill')));
    await tester.pumpAndSettle();
    expect(find.text('WO wo-1'), findsOneWidget);
    expect(find.text('WO wo-2'), findsNothing);
  });

  testWidgets('operator sees only own department active orders', (tester) async {
    const op = UserModel(
      id: 'op-1',
      name: 'Op 1',
      email: 'op@test.local',
      role: UserRole.operator,
      department: DepartmentType.drawing,
    );
    await tester.pumpWidget(buildTree(op, sampleOrders));
    await tester.pumpAndSettle();
    expect(find.text('جارية (1)'), findsOneWidget);
  });

  testWidgets('plant manager sees plant-wide active orders', (tester) async {
    const mgr = UserModel(
      id: 'mgr-1',
      name: 'Manager',
      email: 'm@test.local',
      role: UserRole.plantManager,
    );
    await tester.pumpWidget(buildTree(mgr, sampleOrders));
    await tester.pumpAndSettle();
    expect(find.text('جارية (2)'), findsOneWidget);
  });

  testWidgets('compact header pill mode renders inline without full-width bar and opens sheet',
      (tester) async {
    const op = UserModel(
      id: 'op-1',
      name: 'Op 1',
      email: 'op@test.local',
      role: UserRole.operator,
      department: DepartmentType.drawing,
    );
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AuthCubit>(create: (_) => _StubAuthCubit(op)),
          BlocProvider<MachineCubit>(
            create: (_) => _StubMachineCubit(const [mDraw, mStrand]),
          ),
          BlocProvider<WorkOrderCubit>(create: (_) => _StubWoCubit(sampleOrders)),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.build(Brightness.light, const Locale('ar')),
          home: const Scaffold(
            body: GlobalOpenFormsStrip(compact: true, onDarkHeader: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('open_forms_pill')), findsOneWidget);
    await tester.tap(find.byKey(const Key('open_forms_pill')));
    await tester.pumpAndSettle();
    expect(find.text('WO wo-1'), findsOneWidget);
  });
}

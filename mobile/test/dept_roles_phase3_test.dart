import 'package:orning_and_evening_remembrances/core/navigation/role_nav_config.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/department_type.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/screens/engineer_home_screen.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/screens/production_supervisor_home_screen.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/failure_codes_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/failure_category.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/repair/completion_sheet.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/repair/failure_code_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase 3 — Roles & Hive indices', () {
    test('parses PRODUCTION_ENGINEER and MAINTENANCE_ENGINEER from Supabase profile', () {
      final prodEng = UserModel.fromSupabaseProfile(
        {
          'id': 'u-1',
          'role': 'PRODUCTION_ENGINEER',
          'department': 'drawing',
          'full_name': 'Prod Eng',
        },
        email: 'pe@test.local',
      );
      final maintEng = UserModel.fromSupabaseProfile(
        {
          'id': 'u-2',
          'role': 'maintenance_engineer',
          'full_name': 'Maint Eng',
        },
        email: 'me@test.local',
      );

      expect(prodEng.role, UserRole.productionEngineer);
      expect(prodEng.department, DepartmentType.drawing);
      expect(maintEng.role, UserRole.maintenanceEngineer);
      expect(UserRole.values[5], UserRole.productionEngineer);
      expect(UserRole.values[6], UserRole.maintenanceEngineer);
    });

    testWidgets('RoleNavConfig gives productionEngineer and maintenanceEngineer 4-tab supervisor nav', (tester) async {
      late RoleNavConfig prodNav;
      late RoleNavConfig maintNav;
      late RoleNavConfig supNav;
      late RoleNavConfig managerNav;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Builder(
            builder: (ctx) {
              prodNav = RoleNavConfig.build(ctx, UserRole.productionEngineer, 0);
              maintNav = RoleNavConfig.build(ctx, UserRole.maintenanceEngineer, 0);
              supNav = RoleNavConfig.build(ctx, UserRole.productionSupervisor, 0);
              managerNav = RoleNavConfig.build(ctx, UserRole.plantManager, 0);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(prodNav.tabs.length, 4);
      expect(prodNav.screens.first, isA<EngineerHomeScreen>());
      expect(maintNav.tabs.length, 4);
      expect(maintNav.screens.first, isA<EngineerHomeScreen>());
      expect(supNav.screens.first, isA<ProductionSupervisorHomeScreen>());
      expect(supNav.tabs.length, 2);
      expect(managerNav.tabs.length, 4);
      expect(managerNav.screens.first, isA<EngineerHomeScreen>());
    });
  });

  group('Phase 3 — Categories & Failure Code Filtering', () {
    test('validateFailureCategories enforces at least one when required', () {
      expect(
        validateFailureCategories(categories: const [], required: true, isArabic: false),
        isNotNull,
      );
      expect(
        validateFailureCategories(categories: const ['mechanical'], required: true, isArabic: false),
        isNull,
      );
      expect(
        validateFailureCategories(categories: const [], required: false, isArabic: false),
        isNull,
      );
    });

    test('filterFailureCodesByCategories filters to selected categories', () {
      final filtered = filterFailureCodesByCategories(
        FailureCodesRepository.defaults,
        const ['electrical'],
      );
      expect(filtered, isNotEmpty);
      expect(filtered.every((c) => c.category == 'electrical'), isTrue);

      final all = filterFailureCodesByCategories(
        FailureCodesRepository.defaults,
        const [],
      );
      expect(all.length, FailureCodesRepository.defaults.length);
    });
  });

  group('Phase 3 — Completion Sheet Downtime Auto vs Override', () {
    final wo = WorkOrderModel(
      id: 'wo-1',
      title: 'Test WO',
      description: 'Desc',
      machineId: 'm-1',
      type: WorkOrderType.breakdown,
      status: WorkOrderStatus.inProgress,
      priority: Priority.high,
      createdAt: DateTime(2026, 12, 8, 9, 0),
    );

    testWidgets('returns null downtimeMinutes when auto value is not edited', (tester) async {
      ({int? downtimeMinutes})? result;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  result = await showCompletionSheet(
                    ctx,
                    workOrder: wo,
                    rootCause: 'Bearing failure',
                    actionsTaken: 'Replaced bearing',
                    initialDowntimeMinutes: 25,
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('completion_downtime_readonly')), findsOneWidget);
      expect(find.byKey(const Key('completion_downtime_field')), findsNothing);

      await tester.tap(find.byKey(const Key('cwo_confirm_complete_btn')));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.downtimeMinutes, isNull);
    });

    testWidgets('returns overridden downtimeMinutes after tapping Edit', (tester) async {
      ({int? downtimeMinutes})? result;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  result = await showCompletionSheet(
                    ctx,
                    workOrder: wo,
                    rootCause: 'Bearing failure',
                    actionsTaken: 'Replaced bearing',
                    initialDowntimeMinutes: 25,
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('completion_downtime_edit_btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('completion_downtime_field')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('completion_downtime_field')), '42');
      await tester.pump();

      await tester.tap(find.byKey(const Key('cwo_confirm_complete_btn')));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.downtimeMinutes, 42);
    });
  });
}

import 'package:orning_and_evening_remembrances/core/navigation/role_nav_config.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/department_type.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/screens/engineer_home_screen.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/screens/production_supervisor_home_screen.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/failure_codes_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/failure_category.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/repair/downtime_field.dart';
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
      expect(supNav.tabs.length, 4);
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

    test('sortFailureCodes puts the reported kind first and hides nothing', () {
      final sorted = sortFailureCodes(
        FailureCodesRepository.defaults,
        const ['electrical'],
      );
      expect(sorted.first.category, 'electrical');
      expect(sorted.length, FailureCodesRepository.defaults.length);
    });
  });

  testWidgets('downtime is counted from the report until somebody writes it', (tester) async {
    int? minutes;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DowntimeField(
            reportedAt: DateTime.now().subtract(const Duration(minutes: 25)),
            onChanged: (m) => minutes = m,
          ),
        ),
      ),
    );
    expect(find.textContaining('25 min'), findsOneWidget);
    expect(minutes, isNull);

    await tester.tap(find.byKey(const Key('downtime_edit_btn')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('downtime_field')), '٤٢');
    expect(minutes, 42);
  });
}

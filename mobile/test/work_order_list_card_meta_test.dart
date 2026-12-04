import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/auth/user_directory_helper.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/enums/user_role.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/work_order_list_card.dart';

import 'helpers/golden_fonts.dart';

/// Visual-QA regression: on an overdue, in-progress row the overdue chip and
/// the live downtime counter used to push the assignee out of a horizontal
/// scroller, leaving one clipped letter. The meta line now wraps, so the
/// assignee stays fully on screen at phone width.
void main() {
  const tech = UserModel(
    id: 'tech-meta-1',
    name: 'Amr Salah',
    email: 'amr@example.com',
    role: UserRole.maintenanceTech,
  );

  setUpAll(loadGoldenFonts);
  setUp(() => UserDirectoryHelper.registerUsers([tech]));

  testWidgets('assignee stays visible next to overdue + downtime chips',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    final wo = WorkOrderModel(
      id: 'wo-meta-test',
      title: 'Capstan belt slipping',
      description: 'Belt slips under load',
      machineId: 'EX01',
      type: WorkOrderType.breakdown,
      status: WorkOrderStatus.inProgress,
      priority: Priority.high,
      assignedToTechnicianId: tech.id,
      createdAt: now.subtract(const Duration(days: 1)),
      startedAt: now.subtract(const Duration(hours: 3)),
      dueAt: now.subtract(const Duration(hours: 1)),
    );

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.build(Brightness.light, const Locale('ar')),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: WorkOrderListCard(workOrder: wo),
          ),
        ),
      ),
    );
    await tester.pump();

    final name = find.text('Amr Salah');
    expect(name, findsOneWidget);
    final rect = tester.getRect(name);
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(360));
    // RTL: the meta area is right of the age label. The old horizontal
    // scroller laid the name out past the age label, i.e. clipped away.
    final age = tester.getRect(find.text('منذ 1 يوم'));
    expect(rect.left, greaterThanOrEqualTo(age.right));
    // Rendered in full, not squeezed to a letter.
    expect(rect.width, greaterThan(40));
    expect(tester.takeException(), isNull);
  });
}

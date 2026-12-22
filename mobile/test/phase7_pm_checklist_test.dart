import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/pm_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/pm/pm_checklist_section.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/repair/repair_progress.dart';

PmItem _numericItem({
  String id = 'item-1',
  String labelAr = 'حرارة الموتور',
  double min = 20,
  double max = 50,
  String unit = '°C',
  bool required = true,
}) {
  return PmItem(
    id: id,
    templateId: 'tpl-1',
    position: 1,
    labelAr: labelAr,
    labelEn: 'Motor temperature',
    itemType: PmItemType.numeric,
    unit: unit,
    minValue: min,
    maxValue: max,
    isRequired: required,
  );
}

PmItem _passFailItem({
  String id = 'item-2',
  String labelAr = 'حالة السيور',
  bool required = true,
}) {
  return PmItem(
    id: id,
    templateId: 'tpl-1',
    position: 2,
    labelAr: labelAr,
    labelEn: 'Belt condition',
    itemType: PmItemType.passFail,
    isRequired: required,
  );
}

void main() {
  group('isPmException', () {
    final item = _numericItem(min: 20, max: 50);

    test('inclusive bounds 20 and 50 are NOT exceptions', () {
      expect(isPmException(item, value: 20), isFalse);
      expect(isPmException(item, value: 50), isFalse);
      expect(isPmException(item, value: 35.5), isFalse);
    });

    test('19.9 and 50.1 ARE exceptions', () {
      expect(isPmException(item, value: 19.9), isTrue);
      expect(isPmException(item, value: 50.1), isTrue);
    });

    test('pass_fail true is OK, false is exception', () {
      final pf = _passFailItem();
      expect(isPmException(pf, pass: true), isFalse);
      expect(isPmException(pf, pass: false), isTrue);
    });
  });

  group('normalizeNumericInput', () {
    test('converts Arabic-Indic digits and Arabic decimal separator', () {
      expect(normalizeNumericInput('٥٥٫٥'), '55.5');
      expect(normalizeNumericInput('٢٠'), '20');
      expect(normalizeNumericInput(' 30,25 '), '30.25');
      expect(normalizeNumericInput('۰۱۲۳۴۵۶۷۸۹'), '0123456789');
    });
  });

  group('pmProgress & repairProgress', () {
    test('pmProgress counts completed items', () {
      final items = List.generate(
        9,
        (i) => _numericItem(id: 'i-$i', labelAr: 'بند $i'),
      );
      final readings = {
        'i-0': PmReading(
          workOrderId: 'wo-1',
          itemId: 'i-0',
          numericValue: 35,
          isException: false,
        ),
        'i-1': PmReading(
          workOrderId: 'wo-1',
          itemId: 'i-1',
          numericValue: 55,
          comment: 'Overheating',
          isException: true,
        ),
        'i-2': PmReading(
          workOrderId: 'wo-1',
          itemId: 'i-2',
          numericValue: 40,
          isException: false,
        ),
      };
      final p = pmProgress(items, readings);
      expect(p.done, 3);
      expect(p.total, 9);
      expect(isPmChecklistComplete(items, readings), isFalse);
    });

    test(
      'preventive WO does not require root_cause and blocks finish until checklist complete',
      () {
        final wo = WorkOrderModel(
          id: 'wo-pm-1',
          title: 'فحص أسبوعي',
          description: '',
          machineId: 'DR01',
          type: WorkOrderType.preventive,
          status: WorkOrderStatus.inProgress,
          priority: Priority.medium,
          createdAt: DateTime(2026, 12, 1),
          pmTemplateId: 'tpl-1',
        );

        final incomplete = repairProgress(
          wo,
          isPreventive: true,
          rootCauseOverride: '',
          actionsTakenOverride: 'تم الفحص',
          pmChecklistComplete: false,
        );
        expect(incomplete.missingKeys, ['repair_missing_checklist']);

        final complete = repairProgress(
          wo,
          isPreventive: true,
          rootCauseOverride: '',
          actionsTakenOverride: 'تم الفحص',
          pmChecklistComplete: true,
        );
        expect(complete.missingKeys, isEmpty);
      },
    );
  });

  testWidgets('PmChecklistSection shows 3/9 and filters to استثناءات', (
    tester,
  ) async {
    final items = [
      _numericItem(id: 'i-1', labelAr: 'حرارة الموتور', min: 20, max: 50),
      _numericItem(
        id: 'i-2',
        labelAr: 'ضغط الزيت',
        min: 2,
        max: 6,
        unit: 'bar',
      ),
      _passFailItem(id: 'i-3', labelAr: 'حالة السيور'),
      for (var i = 4; i <= 9; i++)
        _passFailItem(id: 'i-$i', labelAr: 'بند إضافي $i'),
    ];
    final initialReadings = {
      'i-1': PmReading(
        workOrderId: 'wo-pm-1',
        itemId: 'i-1',
        numericValue: 55,
        comment: 'حرارة عالية',
        isException: true,
      ),
      'i-2': PmReading(
        workOrderId: 'wo-pm-1',
        itemId: 'i-2',
        numericValue: 4,
        isException: false,
      ),
      'i-3': PmReading(
        workOrderId: 'wo-pm-1',
        itemId: 'i-3',
        pass: true,
        isException: false,
      ),
    };

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: SingleChildScrollView(
              child: PmChecklistSection(
                workOrderId: 'wo-pm-1',
                templateId: 'tpl-1',
                enabled: true,
                initialItems: items,
                initialReadings: initialReadings,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('3/9'), findsOneWidget);
    expect(find.text('حرارة الموتور'), findsOneWidget);
    expect(find.text('ضغط الزيت'), findsOneWidget);

    // Verify limit hint renders range+unit inside an explicit LTR Text run
    final limitText = tester.widget<Text>(find.byKey(const Key('pm_limit_i-1')));
    expect(limitText.data, contains('20–50 °C'));
    expect(limitText.textDirection, TextDirection.ltr);

    await tester.tap(find.text('استثناءات (1)'));
    await tester.pumpAndSettle();

    expect(find.text('حرارة الموتور'), findsOneWidget);
    expect(find.text('ضغط الزيت'), findsNothing);
    expect(find.text('حالة السيور'), findsNothing);
  });
}

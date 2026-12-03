import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:orning_and_evening_remembrances/features/work_orders/data/spare_parts_catalog_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/catalog_part.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/parts_picker/localized_unit.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/parts_picker/parts_selection.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/parts_picker/spare_parts_picker_sheet.dart';

class _FakeCatalogRepo extends SparePartsCatalogRepository {
  final List<CatalogPart> parts;
  final List<String> bomIds;

  _FakeCatalogRepo(this.parts, {this.bomIds = const []});

  @override
  Future<List<CatalogPart>> getAll({bool refresh = false}) async => parts;

  @override
  Future<List<String>> bomPartIdsForMachine(String machineId) async => bomIds;
}

void main() {
  const piecePart = CatalogPart(
    id: 'p1',
    code: 'BRG-6205',
    name: 'Bearing 6205',
    unit: 'piece',
    onHand: 2,
    reorderLevel: 4,
    unitCost: 185,
  );
  const meterPart = CatalogPart(
    id: 'p2',
    code: 'WIRE-EAR16',
    name: 'Earthing Wire 16mm',
    unit: 'meter',
    onHand: 50,
    reorderLevel: 10,
    unitCost: 42.5,
  );
  final byId = {piecePart.id: piecePart, meterPart.id: meterPart};

  group('PartsSelection.validate', () {
    test('rejects empty selection', () {
      expect(PartsSelection().validate(byId), 'parts_err_empty');
    });

    test('rejects 0 and negative quantities', () {
      expect(PartsSelection({'p1': 0}).validate(byId), 'parts_err_qty');
      expect(PartsSelection({'p1': -1}).validate(byId), 'parts_err_qty');
    });

    test('rejects fractional quantity for piece part', () {
      expect(PartsSelection({'p1': 2.5}).validate(byId), 'parts_err_integer');
    });

    test('allows fractional quantity for non-piece (meter) part', () {
      expect(PartsSelection({'p2': 2.5}).validate(byId), isNull);
    });

    test('flags over-stock while keeping validation valid', () {
      final sel = PartsSelection({'p1': 5});
      expect(sel.isOverStock(piecePart), isTrue);
      expect(sel.validate(byId), isNull);
    });
  });

  testWidgets(
    'selecting 2 parts with over-stock shows warning, stays enabled, and returns 2 items on confirm',
    (tester) async {
      final repo = _FakeCatalogRepo(
        const [piecePart, meterPart],
        bomIds: const ['p1'],
      );
      List<({CatalogPart part, double qty})>? result;

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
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
                  result = await showSparePartsPicker(
                    ctx,
                    machineId: 'DR01',
                    catalogRepository: repo,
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

      // Select both parts
      await tester.tap(find.text('Bearing 6205'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Earthing Wire 16mm'));
      await tester.pumpAndSettle();

      // Increase Bearing 6205 (onHand=2) to 3 -> over-stock warning appears
      final addIcons = find.byIcon(Icons.add_rounded);
      await tester.tap(addIcons.first);
      await tester.pumpAndSettle();
      await tester.tap(addIcons.first);
      await tester.pumpAndSettle();

      expect(find.textContaining('أكثر من المتاح (2)'), findsOneWidget);

      // Submit button is enabled -> goes to confirm step
      await tester.tap(find.byKey(const Key('parts_picker_submit_btn')));
      await tester.pumpAndSettle();

      // Confirm deduction -> pops with 2 items
      await tester.tap(find.byKey(const Key('parts_picker_confirm_btn')));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.length, 2);
      expect(result!.first.part.code, 'BRG-6205');
      expect(result!.first.qty, 3.0);
    },
  );

  testWidgets('localizedUnit maps known units in Arabic and English and falls back for unknown', (tester) async {
    late String arPiece, arLiter, arMeter, arKg, arSet, arUnknown;
    late String enPiece, enLiter, enMeter;

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (ctx) {
            arPiece = localizedUnit(ctx, 'piece');
            arLiter = localizedUnit(ctx, 'liter');
            arMeter = localizedUnit(ctx, 'meter');
            arKg = localizedUnit(ctx, 'kg');
            arSet = localizedUnit(ctx, 'set');
            arUnknown = localizedUnit(ctx, 'spool');
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(arPiece, 'قطعة');
    expect(arLiter, 'لتر');
    expect(arMeter, 'متر');
    expect(arKg, 'كجم');
    expect(arSet, 'طقم');
    expect(arUnknown, 'spool');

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
            enPiece = localizedUnit(ctx, 'piece');
            enLiter = localizedUnit(ctx, 'liter');
            enMeter = localizedUnit(ctx, 'meter');
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    expect(enPiece, 'pcs');
    expect(enLiter, 'L');
    expect(enMeter, 'm');
  });
}

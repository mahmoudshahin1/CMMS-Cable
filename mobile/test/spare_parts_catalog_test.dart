import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:orning_and_evening_remembrances/features/work_orders/data/spare_parts_catalog_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/catalog_part.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('spare_parts_catalog_test_');
    Hive.init(tempDir.path);
  });

  tearDown(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('cache round-trip persists and returns cached parts when offline', () async {
    final onlineRepo = SparePartsCatalogRepository(
      fetchPartsRemote: () async => [
        {
          'id': 'p1',
          'part_code': 'BRG-6205',
          'name': 'رولمان بلي 6205',
          'unit': 'piece',
          'quantity_on_hand': 12,
          'reorder_level': 4,
          'unit_cost': 185.0,
        },
        {
          'id': 'p2',
          'part_code': 'OIL-GBX220',
          'name': 'زيت جيربوكس',
          'unit': 'liter',
          'quantity_on_hand': 40.5,
          'reorder_level': 10,
          'unit_cost': 160.0,
        },
      ],
    );

    final fetched = await onlineRepo.getAll(refresh: true);
    expect(fetched.length, 2);
    expect(fetched.first.code, 'BRG-6205');
    expect(fetched.first.isPiece, isTrue);
    expect(fetched.last.isPiece, isFalse);

    // Offline repo (remote throws) returns cached parts
    final offlineRepo = SparePartsCatalogRepository(
      fetchPartsRemote: () async => throw const SocketException('offline'),
    );
    final cached = await offlineRepo.getAll(refresh: true);
    expect(cached.length, 2);
    expect(cached.map((p) => p.code), containsAll(['BRG-6205', 'OIL-GBX220']));
  });

  test('search matches code case-insensitively and orders BOM parts first', () {
    final repo = SparePartsCatalogRepository();
    const parts = [
      CatalogPart(
        id: 'p1',
        code: 'BELT-V42',
        name: 'V-Belt B42',
        unit: 'piece',
        onHand: 8,
        reorderLevel: 3,
      ),
      CatalogPart(
        id: 'p2',
        code: 'BRG-6205',
        name: 'Bearing 6205',
        unit: 'piece',
        onHand: 14,
        reorderLevel: 4,
      ),
      CatalogPart(
        id: 'p3',
        code: 'BRG-6305',
        name: 'Bearing 6305',
        unit: 'piece',
        onHand: 2,
        reorderLevel: 4,
      ),
    ];

    final brgResults = repo.search(parts, 'brg');
    expect(brgResults.map((p) => p.code), containsAll(['BRG-6205', 'BRG-6305']));
    expect(brgResults.length, 2);

    final bomOrdered = repo.search(parts, '', bomPartIds: {'p3'});
    expect(bomOrdered.first.id, 'p3');
  });
}

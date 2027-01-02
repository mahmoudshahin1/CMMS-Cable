import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/chronology/plant_shift.dart';
import 'package:orning_and_evening_remembrances/features/auth/data/mock_users.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/presentation/screens/internal_stop_screen.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/screens/create_repair_request_screen.dart';
import 'package:orning_and_evening_remembrances/features/assets/presentation/widgets/machine_stops_tab.dart';

import '../helpers/golden_fonts.dart';
import '../helpers/stop_harness.dart';

/// How the two choices, the stop page and the machine's list of stops look on a phone.
void main() {
  setUpAll(loadGoldenFonts);
  Future<void> matches(String name) =>
      expectLater(find.byType(MaterialApp), matchesGoldenFile('../goldens/$name.png'));

  testWidgets('a fault or an internal stop', (t) async {
    useConfig(['order_create', 'stop_log']);
    await pumpFor(t, MockUsers.drawingLead, const CreateRepairRequestScreen(initialMachine: dr01));
    await matches('report_kind_ar');
  });

  testWidgets('the internal stop page, filled in', (t) async {
    useConfig(['stop_log']);
    await pumpFor(
      t, MockUsers.drawingLead,
      InternalStopScreen(initialMachine: dr01, repository: FakeStops(), clock: () => DateTime(2027, 1, 2, 10)),
    );
    await t.tap(find.byKey(const Key('internal_stop_reason')));
    await t.pumpAndSettle();
    await t.tap(find.text('تغيير مقاس').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('internal_quick_30')));
    await t.pumpAndSettle();
    await matches('internal_stop_ar');
  });

  testWidgets('the internal stops of a machine', (t) async {
    useConfig(const []);
    await pumpFor(
      t, MockUsers.plantManager,
      Scaffold(
        body: SafeArea(
          child: MachineStopsTab(
            machineId: dr01.id,
            month: DateTime(2027),
            version: 0,
            header: const SizedBox.shrink(),
            repository: FakeStops(events: [
              stopEvent('s1', 'تغيير مقاس', 1.5, DateTime(2027, 1, 2, 12), shift: PlantShift.shift1_Morning),
              stopEvent('s2', 'راحة', 0.5, DateTime(2027, 1, 2, 9), shift: PlantShift.shift1_Morning),
              stopEvent('s3', 'تنظيف', 0.75, DateTime(2027, 1, 1, 18), shift: PlantShift.shift2_Evening),
            ]),
          ),
        ),
      ),
    );
    await matches('machine_stops_ar');
  });
}

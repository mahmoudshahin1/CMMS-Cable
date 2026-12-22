import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/machine_month_row.dart';

void main() {
  group('MachineMonthRow', () {
    test('parses the report RPC row', () {
      final r = MachineMonthRow.fromJson({
        'machine_id': 'DR01',
        'code': 'DR01',
        'name': 'Copper Drawing',
        'department': 'drawing',
        'calendar_hours': 100.0,
        'running_hours': 75.5,
        'downtime_hours': 10,
        'breakdown_count': 3,
        'mechanical_count': 2,
        'electrical_count': 1,
        'both_count': 0,
        'internal_stop_hours': 14.5,
        'internal_stop_count': 4,
      });
      expect(r.code, 'DR01');
      expect(r.runningHours, 75.5);
      expect(r.downtimeHours, 10.0);
      expect(r.breakdownCount, 3);
      expect(r.internalStopCount, 4);
      expect(r.runningPercent, 76);
    });

    test('running percent is 0 when no time has elapsed', () {
      final r = MachineMonthRow.fromJson({'calendar_hours': 0, 'running_hours': 0});
      expect(r.runningPercent, 0);
    });

    test('internal stop category codes match the database', () {
      expect(InternalStopCategory.values.map((c) => c.code),
          ['internal', 'mechanical', 'electrical', 'mechanical_electrical']);
    });
  });
}

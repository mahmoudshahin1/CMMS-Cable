import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/features/analytics/domain/oee_calculator.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/department_type.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/machine_status.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/models/machine_model.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/models/process_log_model.dart';

MachineModel _machine(
  String id, {
  MachineStatus status = MachineStatus.running,
  String subCategory = 'Extruder', // design speed 450 m/min
  DepartmentType department = DepartmentType.extrusion,
  double speed = 0,
  double meters = 0,
}) {
  return MachineModel(
    id: id,
    code: id.toUpperCase(),
    name: 'Machine $id',
    department: department,
    status: status,
    subCategory: subCategory,
    currentSpeedMpm: speed,
    totalMetersProduced: meters,
  );
}

ProcessLogModel _log(
  String machineId, {
  required double speed,
  required DateTime at,
  double meters = 0,
}) {
  return ProcessLogModel(
    id: '$machineId-${at.millisecondsSinceEpoch}-$speed',
    machineId: machineId,
    operatorId: 'op',
    timestamp: at,
    meterCount: meters,
    speedMpm: speed,
  );
}

PlantAnalyticsData _calc(
  List<MachineModel> machines, {
  List<ProcessLogModel> logs = const [],
  DateTime? now,
  DepartmentType? dept,
}) {
  return OeeCalculator.calculate(
    machines: machines,
    downtimeLogs: const [],
    workOrders: const [],
    processLogs: logs,
    filterDepartment: dept,
    now: now,
  );
}

void main() {
  final now = DateTime.utc(2026, 12, 2, 12);

  group('OeeCalculator performance basis', () {
    test('no real speed -> design fallback and flag', () {
      final data = _calc([_machine('a')], now: now);

      expect(data.performanceBasis, PerformanceBasis.design);
      expect(data.performanceIsActual, isFalse);
      expect(data.machinesWithActualSpeed, 0);
      // 85% of the 450 m/min design speed.
      expect(data.performance, closeTo(85.0, 0.001));
    });

    test('fresh logged speed is used and flagged as actual', () {
      final data = _calc(
        [_machine('a')],
        logs: [
          _log('a', speed: 225, at: now.subtract(const Duration(hours: 2))),
        ],
        now: now,
      );

      expect(data.performanceBasis, PerformanceBasis.actual);
      expect(data.performanceIsActual, isTrue);
      expect(data.machinesWithActualSpeed, 1);
      expect(data.performance, closeTo(50.0, 0.001));
    });

    test('newest log wins over older ones', () {
      final data = _calc(
        [_machine('a')],
        logs: [
          _log('a', speed: 45, at: now.subtract(const Duration(hours: 5))),
          _log('a', speed: 225, at: now.subtract(const Duration(hours: 1))),
        ],
        now: now,
      );

      expect(data.performance, closeTo(50.0, 0.001));
    });

    test('machine row speed counts as actual when there is no log', () {
      final data = _calc([_machine('a', speed: 360)], now: now);

      expect(data.performanceBasis, PerformanceBasis.actual);
      expect(data.performance, closeTo(80.0, 0.001));
    });

    test('stale log is ignored and falls back to design speed', () {
      final data = _calc(
        [_machine('a')],
        logs: [
          _log('a', speed: 100, at: now.subtract(const Duration(hours: 30))),
        ],
        now: now,
      );

      expect(data.performanceBasis, PerformanceBasis.design);
      expect(data.performance, closeTo(85.0, 0.001));
    });

    test('some machines with real speed -> mixed', () {
      final data = _calc(
        [_machine('a'), _machine('b')],
        logs: [
          _log('a', speed: 450, at: now.subtract(const Duration(hours: 1))),
        ],
        now: now,
      );

      expect(data.performanceBasis, PerformanceBasis.mixed);
      expect(data.machinesWithActualSpeed, 1);
      expect(data.runningMachinesCount, 2);
      // (450 + 450 * 0.85) / (450 + 450)
      expect(data.performance, closeTo(92.5, 0.001));
    });

    test('speed above design is capped at design speed', () {
      final data = _calc(
        [_machine('a')],
        logs: [
          _log('a', speed: 900, at: now.subtract(const Duration(hours: 1))),
        ],
        now: now,
      );

      expect(data.performance, closeTo(100.0, 0.001));
    });

    test('logs of non-running machines do not count as actual', () {
      final data = _calc(
        [_machine('a', status: MachineStatus.idle)],
        logs: [
          _log('a', speed: 300, at: now.subtract(const Duration(hours: 1))),
        ],
        now: now,
      );

      expect(data.machinesWithActualSpeed, 0);
      expect(data.performanceBasis, PerformanceBasis.design);
    });

    test('very low real performance is not overridden by the legacy floor', () {
      final data = _calc(
        [_machine('a')],
        logs: [
          _log('a', speed: 9, at: now.subtract(const Duration(hours: 1))),
        ],
        now: now,
      );

      expect(data.performanceBasis, PerformanceBasis.actual);
      expect(data.performance, closeTo(2.0, 0.001));
    });

    test('department filter only considers that department', () {
      final data = _calc(
        [
          _machine('a', department: DepartmentType.extrusion),
          _machine(
            'b',
            department: DepartmentType.drawing,
            subCategory: 'Drawing',
          ),
        ],
        logs: [
          _log('a', speed: 450, at: now.subtract(const Duration(hours: 1))),
        ],
        now: now,
        dept: DepartmentType.drawing,
      );

      expect(data.totalMachinesCount, 1);
      expect(data.performanceBasis, PerformanceBasis.design);
    });
  });

  group('OeeCalculator production output', () {
    test('uses logged meters when higher than the machine counter', () {
      final data = _calc(
        [_machine('a', meters: 1000)],
        logs: [
          _log('a',
              speed: 100,
              meters: 1500,
              at: now.subtract(const Duration(hours: 3))),
          _log('a',
              speed: 100,
              meters: 1500,
              at: now.subtract(const Duration(hours: 1))),
        ],
        now: now,
      );

      expect(data.totalProductionKm, closeTo(3.0, 0.0001));
    });

    test('keeps the machine counter when it already includes the logs', () {
      final data = _calc(
        [_machine('a', meters: 5000)],
        logs: [
          _log('a',
              speed: 100,
              meters: 300,
              at: now.subtract(const Duration(hours: 1))),
        ],
        now: now,
      );

      expect(data.totalProductionKm, closeTo(5.0, 0.0001));
    });

    test('scrap is always flagged as estimated', () {
      final data = _calc([_machine('a', meters: 1000)], now: now);
      expect(data.scrapIsEstimated, isTrue);
    });

    test('helpers expose design speed and produced meters', () {
      expect(OeeCalculator.designSpeedFor('Wire Drawing'), 1200.0);
      expect(
        OeeCalculator.producedMetersFor(_machine('a', meters: 10), const []),
        10.0,
      );
    });
  });
}

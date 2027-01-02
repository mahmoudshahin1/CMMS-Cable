import 'package:orning_and_evening_remembrances/features/machine_reports/data/machine_report_repository.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/machine_report.dart';
import 'package:orning_and_evening_remembrances/features/machine_reports/domain/models/stop_event.dart';

/// A small plant: one long breakdown, one internal stop, one machine stopped
/// without a report and one that never stopped.
class FakeMachineReportRepository extends MachineReportRepository {
  final bool fails;
  const FakeMachineReportRepository({this.fails = false});

  static const rows = [
    MachineReportRow(
        machineId: 'BN02', code: 'BN02', name: 'Buncher 630 - Line 02 with a long name', department: 'stranding',
        status: 'downtimeMaintenance', calendarHours: 720, runningHours: 382, downtimeHours: 338,
        breakdownCount: 2, mechanicalCount: 1, finishedCount: 1, finishedHours: 6),
    MachineReportRow(
        machineId: 'DR01', code: 'DR01', department: 'drawing', calendarHours: 720, runningHours: 718, internalStopCount: 3),
    MachineReportRow(
        machineId: 'DR02', code: 'DR02', department: 'drawing', status: 'underRepair', calendarHours: 720, runningHours: 720),
    MachineReportRow(machineId: 'DR03', code: 'DR03', department: 'drawing', calendarHours: 720, runningHours: 720),
  ];

  @override
  Future<MachineReport> report(DateTime from, DateTime to) async =>
      fails ? throw Exception('offline') : const MachineReport(rows);

  @override
  Future<List<StopDay>> stopDays(DateTime from, DateTime to) async => [
        StopDay(day: from, department: 'stranding', breakdown: 24),
        StopDay(day: from, department: 'drawing', other: 2),
        StopDay(day: to, department: 'stranding', breakdown: 9),
      ];

  @override
  Future<List<StopEvent>> stopEvents(DateTime from, DateTime to,
      {String? machineId, DateTime? before, bool repairs = false}) async {
    if (fails) throw Exception('offline');
    StopEvent event(String id, String code, String department, StopKind kind, int startHour, double hours,
            {String? workOrderId}) =>
        StopEvent(
          id: id, workOrderId: workOrderId, machineId: code, code: code, name: '$code line', department: department,
          kind: kind, title: 'fault $id', status: 'verifiedClosed',
          startedAt: from.add(Duration(hours: startHour)),
          endedAt: from.add(Duration(minutes: startHour * 60 + (hours * 60).round())),
          hours: hours,
        );
    return [
      event('m1', 'BN02', 'stranding', StopKind.mechanical, 0, 0.5, workOrderId: 'w1'),
      event('e1', 'BN02', 'stranding', StopKind.electrical, 0, 0.25, workOrderId: 'w2'),
      event('i1', 'DR01', 'drawing', StopKind.internal, 0, 0.5),
    ];
  }
}

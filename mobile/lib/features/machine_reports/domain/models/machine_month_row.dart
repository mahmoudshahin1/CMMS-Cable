import 'package:equatable/equatable.dart';

/// One machine's month summary, as returned by `rpc_machine_month_report`.
class MachineMonthRow extends Equatable {
  final String machineId;
  final String code;
  final String name;
  final String department;
  final double calendarHours;
  final double runningHours;
  final double downtimeHours;
  final int breakdownCount;
  final int mechanicalCount;
  final int electricalCount;
  final int bothCount;
  final double internalStopHours;
  final int internalStopCount;

  const MachineMonthRow({
    required this.machineId,
    required this.code,
    required this.name,
    required this.department,
    required this.calendarHours,
    required this.runningHours,
    required this.downtimeHours,
    required this.breakdownCount,
    required this.mechanicalCount,
    required this.electricalCount,
    required this.bothCount,
    required this.internalStopHours,
    required this.internalStopCount,
  });

  factory MachineMonthRow.fromJson(Map<String, dynamic> j) {
    double d(String k) => (j[k] as num?)?.toDouble() ?? 0;
    int i(String k) => (j[k] as num?)?.toInt() ?? 0;
    return MachineMonthRow(
      machineId: (j['machine_id'] ?? '').toString(),
      code: (j['code'] ?? '').toString(),
      name: (j['name'] ?? '').toString(),
      department: (j['department'] ?? '').toString(),
      calendarHours: d('calendar_hours'),
      runningHours: d('running_hours'),
      downtimeHours: d('downtime_hours'),
      breakdownCount: i('breakdown_count'),
      mechanicalCount: i('mechanical_count'),
      electricalCount: i('electrical_count'),
      bothCount: i('both_count'),
      internalStopHours: d('internal_stop_hours'),
      internalStopCount: i('internal_stop_count'),
    );
  }

  /// Share of the elapsed month the machine actually ran (0–100).
  int get runningPercent =>
      calendarHours <= 0 ? 0 : (runningHours / calendarHours * 100).round();

  @override
  List<Object?> get props => [machineId, runningHours, downtimeHours, breakdownCount, internalStopHours];
}

enum InternalStopCategory {
  internal('internal'),
  mechanical('mechanical'),
  electrical('electrical'),
  mechanicalElectrical('mechanical_electrical');

  final String code;
  const InternalStopCategory(this.code);
}

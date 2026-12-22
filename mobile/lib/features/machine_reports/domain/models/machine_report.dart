import 'dart:math' as math;

import 'package:equatable/equatable.dart';

/// How a stretch of clock time was spent. [other] is internal and process stops
/// outside breakdowns, so an hour is never counted twice.
class HoursSplit extends Equatable {
  final double running;
  final double breakdown;
  final double other;

  const HoursSplit({required this.running, required this.breakdown, required this.other});

  double get stopped => breakdown + other;
  double get total => running + stopped;

  /// Anything under six minutes is noise, not a stop worth listing.
  bool get hasStop => stopped >= 0.1;

  /// Running share, 0–100. Never rounds up to 100 while any time was lost.
  int get runningPercent {
    if (total <= 0) return 0;
    final pct = (running / total * 100).round();
    return pct == 100 && hasStop ? 99 : pct;
  }

  @override
  List<Object?> get props => [running, breakdown, other];
}

/// One machine's hours in a period, as returned by `rpc_machine_report`.
class MachineReportRow extends Equatable {
  final String machineId;
  final String code;
  final String name;
  final String department;
  final String status;
  final double calendarHours;
  final double runningHours;
  final double downtimeHours;
  final int breakdownCount;
  final int mechanicalCount;
  final int electricalCount;
  final int bothCount;
  final int internalStopCount;
  final int finishedCount;
  final double finishedHours;

  const MachineReportRow({
    required this.machineId,
    required this.code,
    this.name = '',
    required this.department,
    this.status = 'running',
    required this.calendarHours,
    required this.runningHours,
    this.downtimeHours = 0,
    this.breakdownCount = 0,
    this.mechanicalCount = 0,
    this.electricalCount = 0,
    this.bothCount = 0,
    this.internalStopCount = 0,
    this.finishedCount = 0,
    this.finishedHours = 0,
  });

  factory MachineReportRow.fromJson(Map<String, dynamic> j) {
    double d(String k) => (j[k] as num?)?.toDouble() ?? 0;
    int i(String k) => (j[k] as num?)?.toInt() ?? 0;
    String s(String k) => (j[k] ?? '').toString();
    return MachineReportRow(
      machineId: s('machine_id'),
      code: s('code'),
      name: s('name'),
      department: s('department').toLowerCase(),
      status: s('status'),
      calendarHours: d('calendar_hours'),
      runningHours: d('running_hours'),
      downtimeHours: d('downtime_hours'),
      breakdownCount: i('breakdown_count'),
      mechanicalCount: i('mechanical_count'),
      electricalCount: i('electrical_count'),
      bothCount: i('both_count'),
      internalStopCount: i('internal_stop_count'),
      finishedCount: i('finished_count'),
      finishedHours: d('finished_hours'),
    );
  }

  HoursSplit get split {
    // The hours arrive rounded; what the rounding leaves over is not a stop.
    final rest = calendarHours - runningHours - downtimeHours;
    return HoursSplit(
      running: runningHours,
      breakdown: downtimeHours,
      other: rest < 0.05 ? 0 : rest,
    );
  }

  bool get isStoppedNow => status != 'running' && status != 'idle';

  @override
  List<Object?> get props =>
      [machineId, status, runningHours, downtimeHours, breakdownCount, internalStopCount, finishedCount];
}

/// Totals of a group of machines plus the lists both report pages show.
class MachineReport {
  final List<MachineReportRow> rows;
  const MachineReport(this.rows);

  double _hours(double Function(MachineReportRow) f) => rows.fold(0, (a, r) => a + f(r));
  int _count(int Function(MachineReportRow) f) => rows.fold(0, (a, r) => a + f(r));

  HoursSplit get split => HoursSplit(
        running: _hours((r) => r.runningHours),
        breakdown: _hours((r) => r.downtimeHours),
        other: _hours((r) => r.split.other),
      );

  int get breakdowns => _count((r) => r.breakdownCount);
  int get mechanical => _count((r) => r.mechanicalCount);
  int get electrical => _count((r) => r.electricalCount);
  int get both => _count((r) => r.bothCount);
  int get unspecified => math.max(0, breakdowns - mechanical - electrical - both);
  int get stoppedNow => rows.where((r) => r.isStoppedNow).length;

  /// Average hours from report to finished repair; null when no repair ended in the period.
  double? get repairHours {
    final finished = _count((r) => r.finishedCount);
    return finished == 0 ? null : _hours((r) => r.finishedHours) / finished;
  }

  /// Average running hours per breakdown; null when there was no breakdown.
  double? get hoursBetween => breakdowns == 0 ? null : split.running / breakdowns;

  /// Machines that lost time, the most stopped first.
  List<MachineReportRow> get stopped => rows.where((r) => r.split.hasStop).toList()
    ..sort((a, b) {
      final byHours = b.split.stopped.compareTo(a.split.stopped);
      return byHours != 0 ? byHours : a.code.compareTo(b.code);
    });

  /// Stopped right now although nothing in the period explains it: their hours cannot be counted.
  List<MachineReportRow> get unexplained =>
      rows.where((r) => r.isStoppedNow && !r.split.hasStop).toList();

  MachineReport where(bool Function(MachineReportRow) test) => MachineReport(rows.where(test).toList());

  /// Department codes in the order the machines came.
  List<String> get departments => {for (final r in rows) r.department}.toList();

  MachineReport ofDepartment(String? code) =>
      code == null ? this : where((r) => r.department == code);
}

/// Stopped hours of one day. The server sends one row per department and skips
/// days without stops.
class StopDay extends Equatable {
  final DateTime day;
  final String department;
  final double breakdown;
  final double other;

  const StopDay({required this.day, this.department = '', this.breakdown = 0, this.other = 0});

  factory StopDay.fromJson(Map<String, dynamic> j) => StopDay(
        day: DateTime.parse(j['day'].toString()),
        department: (j['department'] ?? '').toString().toLowerCase(),
        breakdown: (j['breakdown_hours'] as num?)?.toDouble() ?? 0,
        other: (j['other_hours'] as num?)?.toDouble() ?? 0,
      );

  double get total => breakdown + other;

  /// One entry per day from [from] to [to], with zero for days without stops.
  static List<StopDay> fill(Iterable<StopDay> rows, DateTime from, DateTime to) {
    DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
    final byDay = <DateTime, StopDay>{};
    for (final r in rows) {
      final key = dateOnly(r.day);
      final seen = byDay[key];
      byDay[key] = StopDay(
        day: key,
        breakdown: (seen?.breakdown ?? 0) + r.breakdown,
        other: (seen?.other ?? 0) + r.other,
      );
    }
    final last = dateOnly(to);
    return [
      for (var d = dateOnly(from); !d.isAfter(last); d = DateTime(d.year, d.month, d.day + 1))
        byDay[d] ?? StopDay(day: d),
    ];
  }

  @override
  List<Object?> get props => [day, department, breakdown, other];
}

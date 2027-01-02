import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import '../../../../core/chronology/plant_shift.dart';
import '../../../../core/chronology/shift_clock.dart';

/// Every kind of stop the engineer's report can show.
enum StopKind {
  mechanical('mechanical', 'ميكانيكا', 'Mechanical'),
  electrical('electrical', 'كهرباء', 'Electrical'),
  both('mechanical_electrical', 'ميكانيكا وكهرباء', 'Mechanical + electrical'),
  internal('internal', 'توقفات داخلية', 'Internal stops'),
  unspecified('unspecified', 'النوع مش متحدد', 'Type not set');

  final String code;
  final String ar;
  final String en;
  const StopKind(this.code, this.ar, this.en);

  String label(bool isArabic) => isArabic ? ar : en;

  static StopKind fromCode(String? code) =>
      values.firstWhere((k) => k.code == code, orElse: () => unspecified);
}

/// One breakdown or internal stop, with the hours it took inside the chosen
/// period, as returned by `rpc_stop_events`.
class StopEvent extends Equatable {
  final String id;

  /// Null for internal stops: they never become a maintenance report.
  final String? workOrderId;

  /// `DT01-012`, null for internal stops.
  final String? workOrderCode;
  final String machineId;
  final String code;
  final String name;
  final String department;
  final StopKind kind;
  final String title;
  final String cause;
  final String actionTaken;
  final String technician;
  final String status;
  final DateTime startedAt;
  final DateTime? endedAt;
  final double hours;

  /// Set when only the shift and the length are known. The clock times are then
  /// just a place inside that shift, so they are never shown.
  final PlantShift? shift;
  final DateTime? shiftDay;

  /// Who reported or logged it.
  final String? reporter;

  /// Who repaired it, and in the same order the hours of each; null where nobody recorded when he worked.
  final List<String> people;
  final List<double?> peopleHours;
  final List<String> helpers;
  final DateTime? repairStartedAt;

  /// Hours of work on it inside the period: without the wait for a part or for somebody to take it.
  final double? repairHours;

  /// When the fault was repaired for good; only on its last stop. Null on one after which the machine ran
  /// in part, or the work came back.
  final DateTime? repairedAt;

  const StopEvent({
    required this.id,
    this.workOrderId,
    this.workOrderCode,
    required this.machineId,
    required this.code,
    this.name = '',
    required this.department,
    required this.kind,
    this.title = '',
    this.cause = '',
    this.actionTaken = '',
    this.technician = '',
    this.status = '',
    required this.startedAt,
    this.endedAt,
    required this.hours,
    this.shift,
    this.shiftDay,
    this.reporter,
    this.people = const [],
    this.peopleHours = const [],
    this.helpers = const [],
    this.repairStartedAt,
    this.repairHours,
    this.repairedAt,
  });

  factory StopEvent.fromJson(Map<String, dynamic> j) {
    String s(String k) => (j[k] ?? '').toString();
    DateTime? moment(String k) => DateTime.tryParse(s(k))?.toLocal();
    List<String> ids(String k) => [for (final id in j[k] as List? ?? const []) '$id'];
    double? hours(Object? h) => h is num ? math.max(0, h.toDouble()) : null;
    return StopEvent(
      id: s('event_id'),
      workOrderId: j['work_order_id']?.toString(),
      workOrderCode: j['work_order_code']?.toString(),
      machineId: s('machine_id'),
      code: s('code'),
      name: s('name'),
      department: s('department').toLowerCase(),
      kind: StopKind.fromCode(j['kind'] as String?),
      title: s('title'),
      cause: s('cause'),
      actionTaken: s('action_taken'),
      technician: s('technician'),
      status: s('status'),
      startedAt: DateTime.parse(s('started_at')).toLocal(),
      endedAt: moment('ended_at'),
      hours: hours(j['hours']) ?? 0,
      shift: shiftFromKey(j['shift'] as String?),
      shiftDay: DateTime.tryParse(s('shift_day')),
      reporter: j['reporter']?.toString(),
      people: ids('people'),
      peopleHours: [for (final h in j['people_hours'] as List? ?? const []) hours(h)],
      helpers: ids('helpers'),
      repairStartedAt: moment('repair_started_at'),
      repairHours: hours(j['repair_hours']),
      repairedAt: moment('repaired_at'),
    );
  }

  /// Everyone from maintenance who was on it: who repaired it, then who helped.
  List<String> get crew => [...people, ...helpers];

  /// The hours one of the repairers worked on it; null when nobody recorded them.
  double? hoursOf(String person) {
    final i = people.indexOf(person);
    return i < 0 || i >= peopleHours.length ? null : peopleHours[i];
  }

  @override
  List<Object?> get props => [id, workOrderId, kind, status, startedAt, endedAt, hours, title, shift, shiftDay, reporter, people, helpers, repairedAt];

  /// "وردية الصبح" and its day, or null when the clock times are known.
  (PlantShift, DateTime)? get byShift {
    final shift = this.shift, day = shiftDay;
    return shift == null || day == null ? null : (shift, day);
  }
}

/// Hours a set of stops took between [from] and [to]. Two stops of one machine
/// at the same time count once.
double mergedStopHours(Iterable<StopEvent> events, DateTime from, DateTime to, {DateTime? now}) {
  final clock = now ?? DateTime.now();
  final end = to.isBefore(clock) ? to : clock;
  DateTime later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;
  final spans = <String, List<(DateTime, DateTime)>>{};
  for (final e in events) {
    final start = later(e.startedAt, from);
    final ended = e.endedAt ?? end;
    final stop = ended.isBefore(end) ? ended : end;
    if (stop.isAfter(start)) spans.putIfAbsent(e.machineId, () => []).add((start, stop));
  }
  var total = Duration.zero;
  for (final list in spans.values) {
    list.sort((a, b) => a.$1.compareTo(b.$1));
    var reached = from;
    for (final (start, stop) in list) {
      final fresh = later(start, reached);
      if (stop.isAfter(fresh)) total += stop.difference(fresh);
      reached = later(reached, stop);
    }
  }
  return total.inMicroseconds / Duration.microsecondsPerHour;
}

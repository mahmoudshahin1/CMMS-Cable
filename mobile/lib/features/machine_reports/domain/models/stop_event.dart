import 'dart:math' as math;

import 'package:equatable/equatable.dart';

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
  });

  factory StopEvent.fromJson(Map<String, dynamic> j) {
    String s(String k) => (j[k] ?? '').toString();
    final ended = j['ended_at'];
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
      endedAt: ended == null ? null : DateTime.parse(ended.toString()).toLocal(),
      hours: math.max(0, (j['hours'] as num?)?.toDouble() ?? 0),
    );
  }

  @override
  List<Object?> get props => [id, workOrderId, kind, status, startedAt, endedAt, hours];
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
  return total.inSeconds / 3600;
}

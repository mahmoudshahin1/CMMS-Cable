import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/di/service_locator.dart';
import '../../../core/sync/outbox/command_error_classifier.dart';
import '../../../core/sync/outbox/outbox_command.dart';
import '../../../core/sync/outbox/outbox_sync_engine.dart';
import '../domain/models/machine_report.dart';
import '../domain/models/stop_entry.dart';
import '../domain/models/stop_event.dart';

/// Reads the machine reports and writes internal stops through RPCs.
class MachineReportRepository {
  final SupabaseClient? _injected;

  const MachineReportRepository({SupabaseClient? client}) : _injected = client;

  SupabaseClient get _client => _injected ?? Supabase.instance.client;

  /// Hours of every machine between two moments.
  Future<MachineReport> report(DateTime from, DateTime to) async {
    final data = await _client.rpc('rpc_machine_report', params: {
      'p_from': from.toUtc().toIso8601String(),
      'p_to': to.toUtc().toIso8601String(),
      'p_department': null,
    });
    return MachineReport([
      for (final row in data as List<dynamic>)
        MachineReportRow.fromJson(Map<String, dynamic>.from(row as Map)),
    ]);
  }

  /// The server returns at most this many stops at a time.
  static const int eventLimit = 1000;

  /// Every breakdown and internal stop between two moments, newest first; of one machine when it is given.
  /// [before]: only those that began by then. [repairs]: also the faults whose repair was finished in the
  /// period while the machine had been running in part since before it.
  Future<List<StopEvent>> stopEvents(DateTime from, DateTime to,
      {String? machineId, DateTime? before, bool repairs = false}) async {
    final data = await _client.rpc('rpc_stop_events', params: {
      'p_from': from.toUtc().toIso8601String(),
      'p_to': to.toUtc().toIso8601String(),
      'p_machine_id': ?machineId,
      'p_before': ?before?.toUtc().toIso8601String(),
      if (repairs) 'p_repairs': true,
    });
    return [
      for (final row in data as List<dynamic>) StopEvent.fromJson(Map<String, dynamic>.from(row as Map)),
    ];
  }

  /// The report asks again for what did not fit, up to this many stops.
  static const int reportLimit = 5000;

  /// Every stop of the period, however many times the server has to be asked.
  /// `more`: there were even more than that.
  Future<({List<StopEvent> events, bool more})> reportStops(DateTime from, DateTime to) async {
    final found = <String, StopEvent>{};
    var more = false;
    // The newest come first, so what did not fit began no later than the last one that came.
    for (DateTime? before; ;) {
      final rows = await stopEvents(from, to, before: before, repairs: true);
      final known = found.length;
      for (final e in rows) {
        found.putIfAbsent(e.id, () => e);
      }
      if (rows.length < eventLimit) break;
      more = found.length > reportLimit || found.length == known;
      if (more) break;
      before = rows.last.startedAt;
    }
    return (events: more ? found.values.take(reportLimit).toList() : found.values.toList(), more: more);
  }

  /// Stopped hours per day and department.
  Future<List<StopDay>> stopDays(DateTime from, DateTime to) async {
    String day(DateTime d) => DateTime(d.year, d.month, d.day).toIso8601String().substring(0, 10);
    final data = await _client.rpc('rpc_stop_hours_daily', params: {'p_from': day(from), 'p_to': day(to)});
    return [
      for (final row in data as List<dynamic>) StopDay.fromJson(Map<String, dynamic>.from(row as Map)),
    ];
  }

  /// Logs an internal stop now, or keeps it on the phone until the server answers.
  /// True when the server has it. A refusal is thrown, so the person can correct it.
  Future<bool> logStop(StopEntry entry) async {
    final command = entry.toCommand();
    try {
      await sendStop(command);
      return true;
    } catch (e) {
      if (!CommandErrorClassifier.isRetryable(e)) rethrow;
      await keepForLater(command);
      return false;
    }
  }

  /// Sends one stop; also how the queue sends the ones that waited.
  Future<void> sendStop(OutboxCommand command) => _client
      .rpc(command.payload['rpc'] as String, params: Map<String, dynamic>.from(command.payload['params'] as Map))
      .timeout(const Duration(seconds: 10));

  Future<void> keepForLater(OutboxCommand command) => getIt<OutboxSyncEngine>().enqueueAndTrigger(command);
}

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../domain/models/internal_stop_category.dart';
import '../domain/models/machine_report.dart';
import '../domain/models/stop_event.dart';

/// Reads the machine reports and writes internal stops through RPCs.
class MachineReportRepository {
  final SupabaseClient? _injected;
  final Uuid _uuid;

  const MachineReportRepository({SupabaseClient? client, Uuid uuid = const Uuid()})
      : _injected = client,
        _uuid = uuid;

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

  /// The server returns at most this many stops; the page says so instead of hiding it.
  static const int eventLimit = 1000;

  /// Every breakdown and internal stop between two moments, newest first.
  Future<List<StopEvent>> stopEvents(DateTime from, DateTime to) async {
    final data = await _client.rpc('rpc_stop_events', params: {
      'p_from': from.toUtc().toIso8601String(),
      'p_to': to.toUtc().toIso8601String(),
    });
    return [
      for (final row in data as List<dynamic>) StopEvent.fromJson(Map<String, dynamic>.from(row as Map)),
    ];
  }

  /// Stopped hours per day and department.
  Future<List<StopDay>> stopDays(DateTime from, DateTime to) async {
    String day(DateTime d) => DateTime(d.year, d.month, d.day).toIso8601String().substring(0, 10);
    final data = await _client.rpc('rpc_stop_hours_daily', params: {'p_from': day(from), 'p_to': day(to)});
    return [
      for (final row in data as List<dynamic>) StopDay.fromJson(Map<String, dynamic>.from(row as Map)),
    ];
  }

  Future<void> logInternalStop({
    required String machineId,
    required DateTime startedAt,
    required DateTime endedAt,
    required InternalStopCategory category,
    String reason = '',
    String? commandId,
  }) async {
    await _client.rpc('rpc_log_internal_stop', params: {
      'p_command_id': commandId ?? _uuid.v4(),
      'p_machine_id': machineId,
      'p_started_at': startedAt.toUtc().toIso8601String(),
      'p_ended_at': endedAt.toUtc().toIso8601String(),
      'p_category': category.code,
      'p_reason': reason.trim(),
    });
  }
}

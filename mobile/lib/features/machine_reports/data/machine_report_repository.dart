import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../domain/models/machine_month_row.dart';

/// Reads the monthly machine report and writes internal stops through RPCs.
class MachineReportRepository {
  final SupabaseClient _client;
  final Uuid _uuid;

  MachineReportRepository({SupabaseClient? client, Uuid? uuid})
      : _client = client ?? Supabase.instance.client,
        _uuid = uuid ?? const Uuid();

  Future<List<MachineMonthRow>> monthReport(DateTime month) async {
    final first = DateTime(month.year, month.month, 1);
    final data = await _client.rpc('rpc_machine_month_report', params: {
      'p_month': first.toIso8601String().substring(0, 10),
      'p_department': null,
    });
    return (data as List<dynamic>)
        .map((e) => MachineMonthRow.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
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

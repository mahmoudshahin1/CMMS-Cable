import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../domain/models/specialty_track_item.dart';

class SpecialtyTracksService {
  SpecialtyTracksService({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;
  static const _uuid = Uuid();

  Future<List<SpecialtyTrackItem>> fetchTracks(String workOrderId) async {
    final rows = await _client
        .from('work_order_specialty_tracks')
        .select(
          'id, work_order_id, specialty, status, assigned_to, started_at, completed_at, duration_minutes, root_cause, actions_taken, failure_code, notes',
        )
        .eq('work_order_id', workOrderId)
        .order('specialty');
    return (rows as List)
        .map((r) => SpecialtyTrackItem.fromJson(r as Map<String, dynamic>))
        .toList();
  }

  Future<void> assign(String workOrderId, String specialty, String userId) async {
    await _client.rpc(
      'rpc_assign_specialty_track',
      params: {
        'p_command_id': _uuid.v4(),
        'p_wo_id': workOrderId,
        'p_specialty': specialty,
        'p_assignee_id': userId,
      },
    );
  }

  Future<void> startTrack(String workOrderId, String specialty) async {
    await _client.rpc(
      'rpc_start_specialty_track',
      params: {
        'p_command_id': _uuid.v4(),
        'p_wo_id': workOrderId,
        'p_specialty': specialty,
      },
    );
  }

  Future<void> completeTrack({
    required String workOrderId,
    required String specialty,
    required String rootCause,
    required String actionsTaken,
    String? failureCode,
    int? durationMinutes,
    String? notes,
  }) async {
    await _client.rpc(
      'rpc_complete_specialty_track',
      params: {
        'p_command_id': _uuid.v4(),
        'p_wo_id': workOrderId,
        'p_specialty': specialty,
        'p_root_cause': rootCause.trim(),
        'p_actions_taken': actionsTaken.trim(),
        'p_failure_code': failureCode,
        'p_duration_minutes': durationMinutes,
        'p_notes': notes?.trim().isEmpty == true ? null : notes?.trim(),
      },
    );
  }
}

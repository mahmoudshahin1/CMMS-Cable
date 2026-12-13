import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class SpecialtyTrackItem {
  final String id;
  final String workOrderId;
  final String specialty; // 'mechanical' | 'electrical'
  final String status; // 'open' | 'assigned' | 'inProgress' | 'completed'
  final String? assignedTo;
  final String? startedAt;
  final String? completedAt;
  final int? durationMinutes;
  final String? rootCause;
  final String? actionsTaken;
  final String? failureCode;
  final String? notes;

  const SpecialtyTrackItem({
    required this.id,
    required this.workOrderId,
    required this.specialty,
    required this.status,
    this.assignedTo,
    this.startedAt,
    this.completedAt,
    this.durationMinutes,
    this.rootCause,
    this.actionsTaken,
    this.failureCode,
    this.notes,
  });

  factory SpecialtyTrackItem.fromJson(Map<String, dynamic> json) {
    return SpecialtyTrackItem(
      id: json['id'] as String,
      workOrderId: json['work_order_id'] as String,
      specialty: json['specialty'] as String,
      status: json['status'] as String,
      assignedTo: json['assigned_to'] as String?,
      startedAt: json['started_at'] as String?,
      completedAt: json['completed_at'] as String?,
      durationMinutes: (json['duration_minutes'] as num?)?.toInt(),
      rootCause: json['root_cause'] as String?,
      actionsTaken: json['actions_taken'] as String?,
      failureCode: json['failure_code'] as String?,
      notes: json['notes'] as String?,
    );
  }
}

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

  Future<void> assignToSelf(String workOrderId, String specialty, String userId) async {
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

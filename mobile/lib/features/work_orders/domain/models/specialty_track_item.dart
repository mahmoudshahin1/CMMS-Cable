/// One trade's half of a breakdown: mechanical or electrical.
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

  bool get isDone => status == 'completed';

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

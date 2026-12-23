import 'package:uuid/uuid.dart';
import '../../domain/models/work_order_model.dart';
import '../../domain/models/spare_part_model.dart';
import '../../domain/models/repair_step_model.dart';
import '../../../../core/sync/outbox/outbox_command.dart';

/// Factory producing strongly-typed [OutboxCommand]s for work order mutations.
class WorkOrderOutboxFactory {
  static const _uuid = Uuid();

  /// Explicit set of every work-order command type produced by this factory.
  static const Set<String> commandTypes = {
    'create_work_order',
    'assign_work_order',
    'start_work_order',
    'add_work_order_part',
    'complete_work_order',
    'set_pending_parts',
    'resume_work_order',
    'reject_completion',
    'add_attachment',
    'add_comment',
    'record_pm_reading',
    'confirm_test_run',
    'close_work_order',
    'reopen_work_order',
    'acknowledge_work_order',
  };

  /// Comments and photos hang on the order without changing it.
  static bool changesOrder(String commandType) =>
      commandTypes.contains(commandType) &&
      commandType != 'add_comment' &&
      commandType != 'add_attachment';

  static OutboxCommand create(WorkOrderModel wo, {String? voiceNoteUrl}) {
    return OutboxCommand(
      commandId: _uuid.v4(),
      commandType: 'create_work_order',
      aggregateId: wo.id,
      payload: {
        'title': wo.title,
        'description': wo.description,
        'machine_id': wo.machineId,
        'type': wo.type.name,
        'priority': wo.priority.name,
        if (wo.failureCategories.isNotEmpty)
          'failure_categories': wo.failureCategories,
        if (wo.voiceNoteLocalPath != null)
          'voice_note_local_path': wo.voiceNoteLocalPath,
        if (wo.voiceNoteLocalPath != null) 'voice_note_command_id': _uuid.v4(),
        if (voiceNoteUrl != null || wo.voiceNoteUrl != null) ...{
          'voice_note_url': voiceNoteUrl ?? wo.voiceNoteUrl,
          'p_voice_note_url': voiceNoteUrl ?? wo.voiceNoteUrl,
        },
      },
      occurredAt: wo.createdAt,
      expectedVersion: 1,
    );
  }

  static OutboxCommand assign(
    WorkOrderModel wo,
    String technicianId, {
    int? expectedVersion,
  }) {
    return OutboxCommand(
      commandId: _uuid.v4(),
      commandType: 'assign_work_order',
      aggregateId: wo.id,
      payload: {'technician_id': technicianId},
      occurredAt: DateTime.now(),
      expectedVersion: expectedVersion ?? wo.version,
    );
  }

  static OutboxCommand start(WorkOrderModel wo, {int? expectedVersion}) {
    return OutboxCommand(
      commandId: _uuid.v4(),
      commandType: 'start_work_order',
      aggregateId: wo.id,
      payload: {},
      occurredAt: DateTime.now(),
      expectedVersion: expectedVersion ?? wo.version,
    );
  }

  static OutboxCommand addPart(
    WorkOrderModel wo,
    SparePartModel part, {
    String? sparePartId,
  }) {
    return OutboxCommand(
      commandId: _uuid.v4(),
      commandType: 'add_work_order_part',
      aggregateId: wo.id,
      payload: {
        'part_id': part.id.isNotEmpty ? part.id : _uuid.v4(),
        if (sparePartId != null) 'spare_part_id': sparePartId,
        'part_code': part.partNumber,
        'part_name': part.name,
        'quantity': part.quantityUsed,
        'unit_cost': part.unitCost ?? 0.0,
      },
      occurredAt: DateTime.now(),
    );
  }

  static OutboxCommand complete(
    WorkOrderModel wo, {
    required String rootCause,
    required String actionsTaken,
    List<RepairStepModel>? repairSteps,
    String? repairVoiceUrl,
    String? failureCode,
    List<String>? failureCategories,
    int? downtimeMinutes,
    int? expectedVersion,
  }) {
    return OutboxCommand(
      commandId: _uuid.v4(),
      commandType: 'complete_work_order',
      aggregateId: wo.id,
      payload: {
        'root_cause': rootCause,
        'actions_taken': actionsTaken,
        'repair_steps': (repairSteps ?? wo.repairSteps)
            .map((e) => e.toJson())
            .toList(),
        'p_repair_steps': (repairSteps ?? wo.repairSteps)
            .map((e) => e.toJson())
            .toList(),
        if (repairVoiceUrl != null || wo.repairVoiceUrl != null) ...{
          'repair_voice_url': repairVoiceUrl ?? wo.repairVoiceUrl,
          'p_repair_voice_url': repairVoiceUrl ?? wo.repairVoiceUrl,
        },
        if (failureCode != null && failureCode.trim().isNotEmpty)
          'failure_code': failureCode.trim(),
        if (failureCategories != null && failureCategories.isNotEmpty)
          'failure_categories': failureCategories,
        if (downtimeMinutes != null) 'downtime_minutes': downtimeMinutes,
      },
      occurredAt: DateTime.now(),
      expectedVersion: expectedVersion ?? wo.version,
    );
  }

  static OutboxCommand setPendingParts(
    WorkOrderModel wo, {
    required String note,
    String reason = 'spare_part',
    int? expectedVersion,
  }) {
    return OutboxCommand(
      commandId: _uuid.v4(),
      commandType: 'set_pending_parts',
      aggregateId: wo.id,
      payload: {'note': note.trim(), 'reason': reason},
      occurredAt: DateTime.now(),
      expectedVersion: expectedVersion ?? wo.version,
    );
  }

  static OutboxCommand resumeWorkOrder(
    WorkOrderModel wo, {
    int? expectedVersion,
  }) {
    return OutboxCommand(
      commandId: _uuid.v4(),
      commandType: 'resume_work_order',
      aggregateId: wo.id,
      payload: {},
      occurredAt: DateTime.now(),
      expectedVersion: expectedVersion ?? wo.version,
    );
  }

  static OutboxCommand rejectCompletion(
    WorkOrderModel wo, {
    required String reason,
    int? expectedVersion,
  }) {
    return OutboxCommand(
      commandId: _uuid.v4(),
      commandType: 'reject_completion',
      aggregateId: wo.id,
      payload: {'reason': reason.trim()},
      occurredAt: DateTime.now(),
      expectedVersion: expectedVersion ?? wo.version,
    );
  }

  static OutboxCommand reopen(
    WorkOrderModel wo, {
    required String reason,
    int? expectedVersion,
  }) {
    return OutboxCommand(
      commandId: _uuid.v4(),
      commandType: 'reopen_work_order',
      aggregateId: wo.id,
      payload: {'reason': reason.trim()},
      occurredAt: DateTime.now(),
      expectedVersion: expectedVersion ?? wo.version,
    );
  }

  static OutboxCommand acknowledge(
    WorkOrderModel wo, {
    DateTime? acknowledgedAt,
  }) {
    return OutboxCommand(
      commandId: _uuid.v4(),
      commandType: 'acknowledge_work_order',
      aggregateId: wo.id,
      payload: {},
      occurredAt: acknowledgedAt ?? DateTime.now(),
      expectedVersion: wo.version,
    );
  }

  /// Only the ending of the name goes to the server: it refuses Arabic letters in a path.
  static String _extensionOf(String fileName) {
    final dot = fileName.lastIndexOf('.');
    return dot == -1 ? '' : fileName.substring(dot).toLowerCase();
  }

  static OutboxCommand addAttachment(
    String woId, {
    required String localPath,
    String kind = 'photo',
    String? storagePath,
    String? phase,
  }) {
    final cmdId = _uuid.v4();
    final fileName = Uri.file(localPath).pathSegments.isNotEmpty
        ? Uri.file(localPath).pathSegments.last
        : 'photo.jpg';
    return OutboxCommand(
      commandId: cmdId,
      commandType: 'add_attachment',
      aggregateId: woId,
      payload: {
        'local_path': localPath,
        'kind': kind,
        if (phase != null) 'phase': phase,
        'storage_path': storagePath ?? '$woId/$kind-$cmdId${_extensionOf(fileName)}',
      },
      occurredAt: DateTime.now(),
      expectedVersion: 0,
    );
  }

  static OutboxCommand addComment(String woId, {required String body}) {
    return OutboxCommand(
      commandId: _uuid.v4(),
      commandType: 'add_comment',
      aggregateId: woId,
      payload: {'body': body.trim()},
      occurredAt: DateTime.now(),
      expectedVersion: 0,
    );
  }

  static OutboxCommand confirmTestRun(
    WorkOrderModel wo, {
    String outcome = 'fixed',
    String? comments,
    int? confirmedDowntimeMinutes,
    int? expectedVersion,
  }) {
    return OutboxCommand(
      commandId: _uuid.v4(),
      commandType: 'confirm_test_run',
      aggregateId: wo.id,
      payload: {
        'outcome': outcome,
        if (comments != null) 'comments': comments,
        if (confirmedDowntimeMinutes != null)
          'confirmed_downtime_minutes': confirmedDowntimeMinutes,
      },
      occurredAt: DateTime.now(),
      expectedVersion: expectedVersion ?? wo.version,
    );
  }

  static OutboxCommand recordPmReading(
    String woId, {
    required String itemId,
    double? numericValue,
    bool? pass,
    String? comment,
  }) {
    return OutboxCommand(
      commandId: _uuid.v4(),
      commandType: 'record_pm_reading',
      aggregateId: woId,
      payload: {
        'item_id': itemId,
        if (numericValue != null) 'numeric_value': numericValue,
        if (pass != null) 'pass': pass,
        if (comment != null && comment.trim().isNotEmpty)
          'comment': comment.trim(),
      },
      occurredAt: DateTime.now(),
      expectedVersion: 0,
    );
  }

  static OutboxCommand close(WorkOrderModel wo, {int? expectedVersion}) {
    return OutboxCommand(
      commandId: _uuid.v4(),
      commandType: 'close_work_order',
      aggregateId: wo.id,
      payload: {},
      occurredAt: DateTime.now(),
      expectedVersion: expectedVersion ?? wo.version,
    );
  }
}

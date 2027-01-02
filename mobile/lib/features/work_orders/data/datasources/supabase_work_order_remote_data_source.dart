import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/storage/attachment_service.dart';
import '../../domain/models/work_order_model.dart';
import '../../../../core/sync/outbox/command_error_classifier.dart';
import '../../../../core/sync/outbox/outbox_aggregate_reconciler.dart';
import '../../../../core/sync/outbox/outbox_command.dart';
import 'work_order_remote_data_source.dart';
import 'work_order_remote_mapper.dart';
import 'confirm_test_run_rpc_params.dart';

/// Real Supabase-backed implementation of [WorkOrderRemoteDataSource].
class SupabaseWorkOrderRemoteDataSource
    implements WorkOrderRemoteDataSource, WorkOrderIdSource {
  final SupabaseClient _client;
  final AttachmentService? _attachmentService;

  SupabaseWorkOrderRemoteDataSource({
    SupabaseClient? client,
    AttachmentService? attachmentService,
  }) : _client = client ?? Supabase.instance.client,
       _attachmentService = attachmentService;

  @override
  Future<List<WorkOrderModel>> fetchWorkOrders() async {
    final rows = await _client
        .from('work_orders')
        .select('*, work_order_parts(*), work_order_events(*)')
        .order('created_at', ascending: false);

    return (rows as List).map((row) {
      final parts =
          (row['work_order_parts'] as List?)?.cast<Map<String, dynamic>>() ??
          [];
      final events =
          (row['work_order_events'] as List?)?.cast<Map<String, dynamic>>() ??
          [];
      return WorkOrderRemoteMapper.fromSupabaseRow(
        row as Map<String, dynamic>,
        partsRows: parts,
        eventsRows: events,
      );
    }).toList();
  }

  @override
  Future<Set<String>> fetchVisibleIds() async {
    // The server caps every answer, so read page by page until a short one.
    const page = 500;
    final ids = <String>{};
    for (var from = 0; ; from += page) {
      final rows = await _client
          .from('work_orders')
          .select('id')
          .order('id')
          .range(from, from + page - 1);
      ids.addAll(rows.map((r) => r['id'] as String));
      if (rows.length < page) return ids;
    }
  }

  @override
  Future<WorkOrderModel?> fetchWorkOrderById(String id) async {
    final row = await _client
        .from('work_orders')
        .select('*, work_order_parts(*), work_order_events(*)')
        .eq('id', id)
        .maybeSingle();

    if (row == null) return null;

    final parts =
        (row['work_order_parts'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    final events =
        (row['work_order_events'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    return WorkOrderRemoteMapper.fromSupabaseRow(
      row,
      partsRows: parts,
      eventsRows: events,
    );
  }

  @override
  Future<List<WorkOrderModel>> fetchModifiedAfter(DateTime cursor) async {
    final rows = await _client
        .from('work_orders')
        .select('*, work_order_parts(*), work_order_events(*)')
        .gt('updated_at', cursor.toUtc().toIso8601String())
        .order('updated_at', ascending: true);

    return (rows as List).map((row) {
      final parts =
          (row['work_order_parts'] as List?)?.cast<Map<String, dynamic>>() ??
          [];
      final events =
          (row['work_order_events'] as List?)?.cast<Map<String, dynamic>>() ??
          [];
      return WorkOrderRemoteMapper.fromSupabaseRow(
        row as Map<String, dynamic>,
        partsRows: parts,
        eventsRows: events,
      );
    }).toList();
  }

  @override
  Future<void> syncWorkOrder(WorkOrderModel workOrder) async {
    // Direct sync fallback if not dispatched via outbox
    debugPrint(
      '📡 SupabaseWorkOrderRemoteDataSource: syncWorkOrder ${workOrder.id}',
    );
  }

  @override
  Future<void> deleteRemoteWorkOrder(String id) async {
    // Direct deletions revoked at database layer; soft-close via RPC instead
    debugPrint('⚠️ Direct deletion of work order is revoked by server policy');
  }

  @override
  Future<Map<String, dynamic>> executeCommand(dynamic command) async {
    final outboxCmd = command is OutboxCommand
        ? command
        : OutboxCommand.fromJson(command as Map<String, dynamic>);

    if (outboxCmd.commandType == 'add_attachment') {
      return _executeAddAttachment(outboxCmd);
    }
    if (outboxCmd.commandType == 'add_comment') {
      return _executeAddComment(outboxCmd);
    }
    if (outboxCmd.commandType == 'acknowledge_work_order') {
      return _executeAcknowledge(outboxCmd);
    }

    final rpcName = _resolveRpcName(outboxCmd.commandType);
    final params = _buildRpcParams(outboxCmd);
    if (outboxCmd.commandType == 'complete_work_order') {
      params['p_repair_voice_url'] = await _uploadRepairVoice(
        outboxCmd.aggregateId,
        params['p_repair_voice_url'] as String?,
      );
    }

    _ensureAuthorSignedIn(outboxCmd);
    debugPrint(
      '📡 Supabase RPC Call: $rpcName [cmdId: ${outboxCmd.commandId}]',
    );
    final response = await _client.rpc(rpcName, params: params);

    if (outboxCmd.commandType == 'create_work_order' &&
        outboxCmd.payload['voice_note_local_path'] is String) {
      await _uploadAndAttachVoiceNote(outboxCmd);
    }

    if (response is Map) {
      return Map<String, dynamic>.from(response);
    }
    return {'result': response};
  }

  /// Uploads a queued photo/attachment and links it via
  /// `rpc_add_work_order_attachment`. Follows the same non-blocking rule as
  /// voice notes: missing local file, client validation failure, permanent
  /// storage 4xx, or permanent RPC rejection are skipped and logged so a bad
  /// photo never blocks subsequent work-order commands in the outbox queue.
  Future<Map<String, dynamic>> _executeAddAttachment(
    OutboxCommand command,
  ) async {
    try {
      return await _executeAddAttachmentOrThrow(command);
    } on VoiceNoteSkipped catch (skip) {
      debugPrint(
        '⚠️ Photo attachment skipped for WO ${command.aggregateId}: ${skip.reason}',
      );
      return {'skipped': true, 'reason': skip.reason};
    }
  }

  Future<Map<String, dynamic>> _executeAddAttachmentOrThrow(
    OutboxCommand command,
  ) async {
    final localPath = command.payload['local_path'] as String?;
    final kind = (command.payload['kind'] as String?) ?? 'photo';
    final plannedPath = command.payload['storage_path'] as String?;

    if (localPath == null || localPath.trim().isEmpty) {
      throw const VoiceNoteSkipped('missing local_path');
    }
    final file = File(localPath);
    if (!await file.exists()) {
      throw VoiceNoteSkipped('local file is missing ($localPath)');
    }

    final service = _attachmentService ?? AttachmentService(client: _client);
    final String uploadedPath;
    try {
      uploadedPath = kind == 'voice'
          ? await service.uploadVoiceNote(
              workOrderId: command.aggregateId,
              bytes: await file.readAsBytes(),
              fileName: file.uri.pathSegments.last,
              storagePath: plannedPath,
              upsert: true,
            )
          : await service.uploadPhoto(
              command.aggregateId,
              file,
              storagePath: plannedPath,
              upsert: true,
            );
    } on AttachmentValidationException catch (e) {
      throw VoiceNoteSkipped('rejected by client validation: ${e.message}');
    } on StorageException catch (e) {
      if (isPermanentStorageRejection(e.statusCode)) {
        throw VoiceNoteSkipped(
          'rejected by storage (${e.statusCode}): ${e.message}',
        );
      }
      rethrow;
    }

    _ensureAuthorSignedIn(command);
    try {
      final response = await _client.rpc(
        'rpc_add_work_order_attachment',
        params: {
          'p_command_id': command.commandId,
          'p_wo_id': command.aggregateId,
          'p_storage_path': uploadedPath,
          'p_kind': kind,
          if (command.payload['phase'] != null) 'p_phase': command.payload['phase'],
        },
      );
      if (response is Map) {
        return Map<String, dynamic>.from(response);
      }
      return {'storage_path': uploadedPath, 'result': response};
    } on PostgrestException catch (e) {
      if (!CommandErrorClassifier.isRetryable(e)) {
        throw VoiceNoteSkipped('link rejected (${e.code}): ${e.message}');
      }
      rethrow;
    }
  }

  /// A slow upload can outlast the session. Nothing is recorded under the next
  /// person; the command stays queued and goes when its author signs in again.
  void _ensureAuthorSignedIn(OutboxCommand command) {
    if (command.ownerId != null && _client.auth.currentUser?.id != command.ownerId) {
      throw TimeoutException('The signed-in person changed while sending');
    }
  }

  Future<Map<String, dynamic>> _executeAddComment(OutboxCommand command) async {
    final body = (command.payload['body'] as String? ?? '').trim();
    if (body.isEmpty) return {'skipped': true, 'reason': 'empty_comment'};
    try {
      final inserted = await _client
          .from('work_order_comments')
          .insert({'id': command.commandId, 'work_order_id': command.aggregateId, 'body': body})
          .select()
          .maybeSingle();
      return inserted ?? {'ok': true};
    } on PostgrestException catch (e) {
      // It was written the time before and only the answer was lost.
      if (e.code == '23505') return {'ok': true};
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _executeAcknowledge(
    OutboxCommand command,
  ) async {
    try {
      final response = await _client.rpc(
        'rpc_acknowledge_work_order',
        params: {
          'p_command_id': command.commandId,
          'p_wo_id': command.aggregateId,
          'p_occurred_at': command.occurredAt.toUtc().toIso8601String(),
        },
      );
      if (response is Map) {
        return Map<String, dynamic>.from(response);
      }
      return {'result': response};
    } on PostgrestException catch (e) {
      if (CommandErrorClassifier.serverAway(e)) rethrow;
      final code = e.code ?? '';
      // If migration not yet applied on server (PGRST202 / 42883), caller lacks
      // maintenance lead role (42501), or any client-side 4xx/PGRST error,
      // skip cleanly so the outbox queue never stalls.
      if (code == 'PGRST202' ||
          code == '42883' ||
          code == '42501' ||
          code.startsWith('PGRST') ||
          command.attempts >= 3) {
        debugPrint(
          '⚠️ Acknowledge skipped for WO ${command.aggregateId} ($code): ${e.message}',
        );
        return {'skipped': true, 'reason': code};
      }
      rethrow;
    } catch (e) {
      if (CommandErrorClassifier.serverAway(e)) rethrow;
      if (command.attempts >= 3) {
        debugPrint(
          '⚠️ Acknowledge dropped after ${command.attempts} retries for WO ${command.aggregateId}: $e',
        );
        return {'skipped': true, 'reason': 'max_retries'};
      }
      rethrow;
    }
  }

  /// Uploads the queued voice note and links it to the (already created) work
  /// order. The work order itself is committed before this runs, so a voice
  /// note problem that can never succeed (file gone, rejected by size / type /
  /// permission) must NOT fail the whole create command: that would either
  /// retry forever and block the outbox queue, or mark a work order that
  /// exists on the server as rejected. Such cases are skipped and logged; the
  /// local file is kept (the reconciler only deletes it once the server
  /// confirms the link). Transport errors still propagate so the command is
  /// retried; every step is idempotent (upsert + attach command id).
  Future<void> _uploadAndAttachVoiceNote(OutboxCommand command) async {
    try {
      await _uploadAndAttachVoiceNoteOrThrow(command);
    } on VoiceNoteSkipped catch (skip) {
      debugPrint(
        '⚠️ Voice note skipped for WO ${command.aggregateId}: ${skip.reason}',
      );
    }
  }

  Future<void> _uploadAndAttachVoiceNoteOrThrow(OutboxCommand command) async {
    final uploadedPath = await _uploadVoiceFile(
      command.aggregateId,
      command.payload['voice_note_local_path'] as String,
    );
    _ensureAuthorSignedIn(command);
    final attachCommandId = command.payload['voice_note_command_id'] as String?;
    if (attachCommandId == null || attachCommandId.isEmpty) {
      throw VoiceNoteSkipped('missing idempotency key');
    }
    try {
      await _client.rpc(
        'rpc_attach_work_order_voice_note',
        params: {
          'p_command_id': attachCommandId,
          'p_wo_id': command.aggregateId,
          'p_voice_note_url': uploadedPath,
          'p_occurred_at': command.occurredAt.toUtc().toIso8601String(),
        },
      );
    } on PostgrestException catch (e) {
      // Nobody answered -> retry; any application rejection is permanent.
      if (!CommandErrorClassifier.isRetryable(e)) {
        throw VoiceNoteSkipped('link rejected (${e.code}): ${e.message}');
      }
      rethrow;
    }
  }

  /// The voice note of the repair is still a file on the phone when the repair
  /// is finished; the server gets the path of the uploaded copy. A recording
  /// that can never be uploaded does not stop the repair from being finished.
  Future<String?> _uploadRepairVoice(String orderId, String? recording) async {
    if (recording == null || !isRecordingOnPhone(orderId, recording)) {
      return recording;
    }
    try {
      return await _uploadVoiceFile(orderId, recording);
    } on VoiceNoteSkipped catch (skip) {
      debugPrint('⚠️ Repair voice skipped for WO $orderId: ${skip.reason}');
      return null;
    }
  }

  Future<String> _uploadVoiceFile(String orderId, String localPath) async {
    final file = File(localPath);
    if (!await file.exists()) {
      throw VoiceNoteSkipped('local file is missing ($localPath)');
    }
    final service = _attachmentService ?? AttachmentService(client: _client);
    try {
      return await service.uploadVoiceNote(
        workOrderId: orderId,
        bytes: await file.readAsBytes(),
        fileName: Uri.file(localPath).pathSegments.last,
        storagePath: voiceNoteStoragePath(orderId, localPath),
        upsert: true,
      );
    } on AttachmentValidationException catch (e) {
      throw VoiceNoteSkipped('rejected by client validation: ${e.message}');
    } on StorageException catch (e) {
      if (isPermanentStorageRejection(e.statusCode)) {
        throw VoiceNoteSkipped(
          'rejected by storage (${e.statusCode}): ${e.message}',
        );
      }
      rethrow;
    }
  }

  String _resolveRpcName(String commandType) {
    switch (commandType) {
      case 'create_work_order':
        return 'rpc_create_work_order';
      case 'assign_work_order':
        return 'rpc_assign_work_order';
      case 'start_work_order':
        return 'rpc_start_work_order';
      case 'add_work_order_part':
        return 'rpc_add_work_order_part';
      case 'complete_work_order':
        return 'rpc_complete_work_order';
      case 'confirm_test_run':
        return 'rpc_confirm_test_run';
      case 'close_work_order':
        return 'rpc_close_work_order';
      case 'reopen_work_order':
        return 'rpc_reopen_work_order';
      case 'set_pending_parts':
        return 'rpc_set_pending_parts';
      case 'resume_work_order':
        return 'rpc_resume_work_order';
      case 'reject_completion':
        return 'rpc_reject_completion';
      case 'record_pm_reading':
        return 'rpc_record_pm_reading';
      case 'acknowledge_work_order':
        return 'rpc_acknowledge_work_order';
      default:
        throw ArgumentError('Unknown work order command type: $commandType');
    }
  }

  Map<String, dynamic> _buildRpcParams(OutboxCommand cmd) {
    final p = cmd.payload;
    final occurredIso = cmd.occurredAt.toUtc().toIso8601String();

    switch (cmd.commandType) {
      case 'create_work_order':
        return {
          'p_command_id': cmd.commandId,
          'p_wo_id': cmd.aggregateId,
          'p_title': p['title'],
          'p_description': p['description'] ?? '',
          'p_machine_id': p['machine_id'],
          'p_type': p['type'] ?? 'breakdown',
          'p_priority': p['priority'] ?? 'medium',
          if (p['failure_categories'] != null)
            'p_failure_categories': p['failure_categories'],
          'p_voice_note_url': p['p_voice_note_url'] ?? p['voice_note_url'],
          'p_occurred_at': occurredIso,
        };
      case 'assign_work_order':
        return {
          'p_command_id': cmd.commandId,
          'p_wo_id': cmd.aggregateId,
          'p_expected_version':
              cmd.expectedVersion ?? p['expected_version'] ?? 1,
          'p_technician_id': p['technician_id'],
          'p_occurred_at': occurredIso,
        };
      case 'start_work_order':
        return {
          'p_command_id': cmd.commandId,
          'p_wo_id': cmd.aggregateId,
          'p_expected_version':
              cmd.expectedVersion ?? p['expected_version'] ?? 1,
          'p_occurred_at': occurredIso,
        };
      case 'add_work_order_part':
        return {
          'p_command_id': cmd.commandId,
          'p_part_id': p['part_id'],
          'p_wo_id': cmd.aggregateId,
          'p_part_code': p['part_code'] ?? '',
          'p_part_name': p['part_name'],
          'p_quantity': p['quantity'],
          'p_unit_cost': p['unit_cost'] ?? 0.0,
          'p_occurred_at': occurredIso,
          if (p['spare_part_id'] != null) 'p_spare_part_id': p['spare_part_id'],
        };
      case 'complete_work_order':
        return {
          'p_command_id': cmd.commandId,
          'p_wo_id': cmd.aggregateId,
          'p_expected_version':
              cmd.expectedVersion ?? p['expected_version'] ?? 1,
          'p_root_cause': p['root_cause'] ?? '',
          'p_actions_taken': p['actions_taken'] ?? '',
          'p_repair_steps': p['p_repair_steps'] ?? p['repair_steps'] ?? [],
          'p_repair_voice_url':
              p['p_repair_voice_url'] ?? p['repair_voice_url'],
          'p_failure_code': p['failure_code'],
          if (p['failure_categories'] != null)
            'p_failure_categories': p['failure_categories'],
          'p_downtime_minutes': p['downtime_minutes'],
          'p_occurred_at': occurredIso,
        };
      case 'set_pending_parts':
        return {
          'p_command_id': cmd.commandId,
          'p_wo_id': cmd.aggregateId,
          'p_expected_version':
              cmd.expectedVersion ?? p['expected_version'] ?? 1,
          'p_note': p['note'] ?? '',
          // Left out for a spare part: that is what a server from before 1.5 means too.
          if (p['reason'] != null && p['reason'] != 'spare_part') 'p_reason': p['reason'],
          'p_occurred_at': occurredIso,
        };
      case 'resume_work_order':
        return {
          'p_command_id': cmd.commandId,
          'p_wo_id': cmd.aggregateId,
          'p_expected_version':
              cmd.expectedVersion ?? p['expected_version'] ?? 1,
          'p_occurred_at': occurredIso,
        };
      case 'reject_completion':
        return {
          'p_command_id': cmd.commandId,
          'p_wo_id': cmd.aggregateId,
          'p_expected_version':
              cmd.expectedVersion ?? p['expected_version'] ?? 1,
          'p_reason': p['reason'] ?? '',
          'p_occurred_at': occurredIso,
        };
      case 'reopen_work_order':
        return {
          'p_command_id': cmd.commandId,
          'p_wo_id': cmd.aggregateId,
          'p_expected_version':
              cmd.expectedVersion ?? p['expected_version'] ?? 1,
          'p_reason': p['reason'] ?? '',
          'p_occurred_at': occurredIso,
        };
      case 'record_pm_reading':
        return {
          'p_command_id': cmd.commandId,
          'p_wo_id': cmd.aggregateId,
          'p_item_id': p['item_id'],
          'p_numeric_value': p['numeric_value'],
          'p_pass': p['pass'],
          'p_comment': p['comment'],
        };
      case 'confirm_test_run':
        return confirmTestRunRpcParams(cmd);
      case 'close_work_order':
        return {
          'p_command_id': cmd.commandId,
          'p_wo_id': cmd.aggregateId,
          'p_expected_version':
              cmd.expectedVersion ?? p['expected_version'] ?? 1,
          'p_occurred_at': occurredIso,
        };
      default:
        return {'p_command_id': cmd.commandId, ...p};
    }
  }
}

/// Whether [recording] is a file on this phone and not already on the server.
@visibleForTesting
bool isRecordingOnPhone(String orderId, String recording) =>
    !recording.startsWith('$orderId/') &&
    !recording.startsWith('voice-notes/') &&
    !recording.startsWith('http');

/// Raised internally when a queued voice note can never be uploaded/linked.
/// Caught inside the data source; never escapes to the outbox engine.
class VoiceNoteSkipped implements Exception {
  final String reason;
  const VoiceNoteSkipped(this.reason);
  @override
  String toString() => 'VoiceNoteSkipped: $reason';
}

/// Storage HTTP statuses that will fail identically on every retry
/// (bad request, forbidden, not found, conflict, too large, bad type).
/// 401 (expired token), 408 and 429 stay retryable.
@visibleForTesting
bool isPermanentStorageRejection(String? statusCode) {
  final status = int.tryParse(statusCode ?? '');
  if (status == null) return false;
  return status >= 400 &&
      status < 500 &&
      status != 401 &&
      status != 408 &&
      status != 429;
}

import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import '../../database/hive_boxes.dart';
import '../../../features/work_orders/domain/models/work_order_model.dart';
import '../../../features/work_orders/data/datasources/work_order_remote_data_source.dart';
import 'outbox_local_data_source.dart';

/// Replaces local aggregate state with server authority after a command resolves.
class OutboxAggregateReconciler {
  /// With [outboxLocal], an order that still has unsent changes keeps them and
  /// only takes over the server's version.
  static Future<void> reconcile({
    required String aggregateId,
    required WorkOrderRemoteDataSource workOrderRemote,
    OutboxLocalDataSource? outboxLocal,
  }) async {
    try {
      // The queue waits for this answer, so it may not take for ever.
      final authoritative = await workOrderRemote
          .fetchWorkOrderById(aggregateId)
          .timeout(const Duration(seconds: 15));
      final box = _box;
      if (authoritative == null || box == null) return;
      if (await outboxLocal?.hasPendingForAggregate(aggregateId) ?? false) {
        return;
      }
      final previous = box.get(authoritative.id);
      final localVoicePath = previous?.voiceNoteLocalPath;
      final voiceNoteConfirmed = _isUploadOf(
        localVoicePath,
        authoritative.voiceNoteUrl,
        authoritative.id,
      );
      await box.put(
        authoritative.id,
        !voiceNoteConfirmed && localVoicePath != null
            ? authoritative.copyWith(voiceNoteLocalPath: localVoicePath)
            : authoritative,
      );
      if (voiceNoteConfirmed) await _deleteIfThere(localVoicePath!);
      final repairVoice = previous?.repairVoiceUrl;
      if (_isUploadOf(repairVoice, authoritative.repairVoiceUrl, authoritative.id)) {
        await _deleteIfThere(repairVoice!);
      }
      debugPrint(
        '🔄 Reconciled WorkOrder ${authoritative.id} to server version: ${authoritative.version}',
      );
    } catch (error) {
      debugPrint(
        '⚠️ OutboxSyncEngine failed to reconcile aggregate $aggregateId: $error',
      );
    }
  }

  /// Raises the version of the phone's copy, so the next action starts from it.
  static Future<void> storeVersion(String id, int version) async {
    final box = _box;
    final order = box?.get(id);
    if (box == null || order == null || order.version >= version) return;
    await box.put(id, order.copyWith(version: version));
  }

  static Box<WorkOrderModel>? get _box => Hive.isBoxOpen(HiveBoxes.workOrdersBox)
      ? Hive.box<WorkOrderModel>(HiveBoxes.workOrdersBox)
      : null;

  /// Whether [stored] on the server is the recording kept at [localPath].
  static bool _isUploadOf(String? localPath, String? stored, String orderId) =>
      localPath != null &&
      localPath != stored &&
      stored == voiceNoteStoragePath(orderId, localPath);

  static Future<void> _deleteIfThere(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }
}

/// Where a recording made on the phone is kept on the server.
String voiceNoteStoragePath(String orderId, String localPath) =>
    '$orderId/voice-notes/${Uri.file(localPath).pathSegments.last}';

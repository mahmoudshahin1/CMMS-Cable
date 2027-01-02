part of 'outbox_sync_engine.dart';

/// Which feature sends which kind of command.
extension OutboxDispatch on OutboxSyncEngine {
  Future<Map<String, dynamic>> _dispatchCommand(OutboxCommand cmd) async {
    if (WorkOrderOutboxFactory.commandTypes.contains(cmd.commandType)) {
      return _workOrderRemote.executeCommand(cmd);
    }
    if (DowntimeOutboxFactory.commandTypes.contains(cmd.commandType)) {
      return _downtimeRemote.executeCommand(cmd);
    }
    if (cmd.commandType == StopEntry.commandType && _sendStop != null) {
      await _sendStop(cmd);
      return const {};
    }
    throw ArgumentError('Unknown commandType: ${cmd.commandType}');
  }
}

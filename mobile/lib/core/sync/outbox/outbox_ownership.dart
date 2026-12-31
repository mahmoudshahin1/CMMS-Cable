part of 'outbox_sync_engine.dart';

/// Whose queued work may be sent from a phone that several people use.
extension OutboxOwnership on OutboxSyncEngine {
  bool get _isSignedIn {
    try {
      return Supabase.instance.client.auth.currentSession != null;
    } catch (_) {
      return true; // Supabase is not set up in tests.
    }
  }

  bool _maySend(OutboxCommand command) =>
      command.ownerId == null || command.ownerId == _signedInUserId();

  /// Gives work queued by an older version to the person it came from.
  Future<void> adoptQueuedWork(String userId) => _outboxLocal.adoptUnowned(userId);

  /// This person's commands not sent yet, those waiting for another try too.
  Future<int> ownPendingCount() async =>
      (await _outboxLocal.getUnsentCommands()).where(_maySend).length;

  /// Resolves when the run that is going now has finished.
  Future<void> waitForRun() async {
    await _running;
  }
}

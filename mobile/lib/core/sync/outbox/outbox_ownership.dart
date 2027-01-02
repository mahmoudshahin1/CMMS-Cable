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

  /// This person's commands that were given up on after many tries.
  Future<List<OutboxCommand>> givenUp() async =>
      (await _outboxLocal.getDeadLetterCommands()).where(_maySend).toList();

  /// Puts them back in the queue; [since] leaves out what is older.
  Future<void> requeueGivenUp({DateTime? since}) async {
    for (final command in await givenUp()) {
      if (since != null && command.occurredAt.isBefore(since)) continue;
      await _outboxLocal.enqueue(command.copyWith(status: OutboxCommandStatus.pending, attempts: 0));
    }
    await _updateCount();
  }

  /// What is not on the server yet, of this person or, signed out, of anybody who used this phone.
  Future<int> unsentCount({bool everybody = false}) async => [
        ...await _outboxLocal.getUnsentCommands(),
        ...await _outboxLocal.getDeadLetterCommands(),
      ]
          .where((c) => everybody
              // Somebody who left does not keep the line on the login page for ever.
              ? c.occurredAt.isAfter(DateTime.now().subtract(const Duration(days: 30)))
              : _maySend(c))
          .length;

  /// Resolves when the run that is going now has finished.
  Future<void> waitForRun() async {
    await _running;
  }
}

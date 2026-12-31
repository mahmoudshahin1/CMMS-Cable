import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'command_error_classifier.dart';
import 'outbox_command.dart';
import 'outbox_local_data_source.dart';
import 'outbox_terminal_failure.dart';
import '../network/network_connectivity_checker.dart';
import '../../../features/work_orders/data/datasources/work_order_outbox_factory.dart';
import '../../../features/work_orders/data/datasources/work_order_remote_data_source.dart';
import '../../../features/downtime/data/datasources/downtime_outbox_factory.dart';
import '../../../features/downtime/data/datasources/downtime_remote_data_source.dart';
import 'order_versions.dart';
import 'outbox_aggregate_reconciler.dart';

export 'outbox_terminal_failure.dart';

enum SyncEngineState { idle, syncing, offline, error }

/// Sends queued changes in order per aggregate, with backoff and reconciliation.
class OutboxSyncEngine {
  final OutboxLocalDataSource _outboxLocal;
  final WorkOrderRemoteDataSource _workOrderRemote;
  final DowntimeRemoteDataSource _downtimeRemote;
  final NetworkConnectivityChecker? _networkChecker;
  final String? Function() _signedInUserId;

  final _stateController = StreamController<SyncEngineState>.broadcast();
  final _countController = StreamController<int>.broadcast();
  final _terminalFailureController =
      StreamController<OutboxTerminalFailure>.broadcast();

  late final _versions = OrderVersions(_outboxLocal);
  Future<int>? _running;
  bool _needsResync = false;
  DateTime? _lastBackgroundSyncAt;
  final Random _random = Random();
  StreamSubscription<bool>? _netSub;
  Timer? _periodicTimer;

  OutboxSyncEngine({
    required OutboxLocalDataSource outboxLocal,
    required WorkOrderRemoteDataSource workOrderRemote,
    required DowntimeRemoteDataSource downtimeRemote,
    NetworkConnectivityChecker? networkChecker,
    Duration periodicInterval = const Duration(seconds: 15),
    bool autoStartSync = true,
    String? Function()? signedInUserId,
  }) : _signedInUserId = signedInUserId ?? currentSessionUserId,
       _outboxLocal = outboxLocal,
       _workOrderRemote = workOrderRemote,
       _downtimeRemote = downtimeRemote,
       _networkChecker = networkChecker {
    _initConnectivityListener();
    _initPeriodicSync(periodicInterval);
    if (autoStartSync) unawaited(syncNow());
  }

  Stream<SyncEngineState> get stateStream => _stateController.stream;
  Stream<int> get pendingCountStream => _countController.stream;
  Stream<OutboxTerminalFailure> get terminalFailureStream =>
      _terminalFailureController.stream;

  void _initConnectivityListener() {
    _netSub = _networkChecker?.onConnectivityChanged.listen((isOnline) {
      if (isOnline) {
        final now = DateTime.now();
        final last = _lastBackgroundSyncAt;
        if (last != null && now.difference(last).inSeconds < 2) return;
        _lastBackgroundSyncAt = now;
        debugPrint('🌐 Network restored: triggering OutboxSyncEngine');
        syncNow();
      }
    });
  }

  void _initPeriodicSync(Duration interval) {
    if (interval > Duration.zero) {
      _periodicTimer = Timer.periodic(interval, (_) {
        if (_running == null) syncNow();
      });
    }
  }

  Future<void> enqueueAndTrigger(OutboxCommand command) async {
    await _outboxLocal.enqueue(command);
    await _updateCount();
    unawaited(syncNow());
  }

  /// Sends a command again that was given up after too many tries.
  Future<void> retry(OutboxCommand command) => enqueueAndTrigger(
        command.copyWith(status: OutboxCommandStatus.pending, attempts: 0),
      );

  /// Sends what is waiting. While that runs, every caller waits for the same
  /// run, which also takes what was queued in the meantime.
  Future<int> syncNow() {
    final running = _running;
    if (running != null) {
      _needsResync = true;
      return running;
    }
    return _running = _drain().whenComplete(() => _running = null);
  }

  Future<int> _drain() async {
    int left;
    do {
      _needsResync = false;
      try {
        await _sendPending();
      } catch (e) {
        debugPrint('❌ OutboxSyncEngine unhandled sync error: $e');
        _show(SyncEngineState.error);
      }
      left = await _updateCount();
    } while (_needsResync);
    return left;
  }

  Future<void> _sendPending() async {
    if (_networkChecker != null && !(await _networkChecker.isOnline)) {
      _show(SyncEngineState.offline);
      return;
    }
    if (!_isSignedIn) return;
    _show(SyncEngineState.syncing);
    final grouped = <String, List<OutboxCommand>>{};
    for (final cmd in await _outboxLocal.getPendingCommands()) {
      grouped.putIfAbsent(cmd.aggregateId, () => []).add(cmd);
    }
    for (final commands in grouped.values) {
      await _processAggregateCommands(commands);
    }
    await _outboxLocal.clearCompleted();
    _show(SyncEngineState.idle);
  }

  bool get _isSignedIn {
    try {
      return Supabase.instance.client.auth.currentSession != null;
    } catch (_) {
      return true; // Supabase is not set up in tests.
    }
  }

  bool _maySend(OutboxCommand command) =>
      command.ownerId == null || command.ownerId == _signedInUserId();

  Future<void> adoptQueuedWork(String userId) => _outboxLocal.adoptUnowned(userId);

  /// This person's commands still waiting to go.
  Future<int> ownPendingCount() async =>
      (await _outboxLocal.getPendingCommands()).where(_maySend).length;

  /// Resolves when the run that is going now has finished.
  Future<void> waitForRun() async {
    await _running;
  }

  Future<void> _processAggregateCommands(List<OutboxCommand> commands) async {
    final aggregateId = commands.first.aggregateId;
    var orderChanged = false;
    OutboxTerminalFailure? failure;
    for (final queued in commands) {
      // Somebody else's work waits until they sign in again, and what was done
      // to the same order after it waits too. Checked before every send, because
      // the person can change while a run is going.
      if (!_isSignedIn || !_maySend(queued)) break;
      final cmd = _versions.apply(queued);
      await _outboxLocal.markInFlight(cmd.commandId);
      try {
        final result = await _dispatchCommand(cmd);
        await _versions.handOver(cmd, result);
        await _outboxLocal.markCompleted(cmd.commandId);
        orderChanged |= WorkOrderOutboxFactory.changesOrder(cmd.commandType);
      } catch (e) {
        final known = CommandErrorClassifier.classify(e);
        final gaveUp = known.isRetryable && cmd.attempts >= 10;
        debugPrint('⚠️ ${cmd.commandType} ${cmd.commandId} [${known.type.name}]: $e');
        if (known.isRetryable) {
          await _outboxLocal.markFailed(
            cmd.commandId,
            '$e',
            isDeadLetter: gaveUp,
            nextRetryAt: gaveUp ? null : _nextTry(cmd, known),
          );
          if (!gaveUp) break;
        } else {
          await _outboxLocal.markTerminalFailure(cmd.commandId, '$e',
              status: known.terminalStatus);
        }
        failure = OutboxTerminalFailure(
          command: cmd,
          classification: gaveUp ? CommandClassification.gaveUp : known,
          rawError: '$e',
        );
        break;
      }
    }
    final refused = failure != null &&
        WorkOrderOutboxFactory.changesOrder(failure.command.commandType);
    if (orderChanged || refused) {
      await OutboxAggregateReconciler.reconcile(
        aggregateId: aggregateId,
        workOrderRemote: _workOrderRemote,
        // After a refusal the phone always goes back to what the server has.
        outboxLocal: refused ? null : _outboxLocal,
      );
    }
    if (orderChanged && !refused) await _versions.forgetRefused(aggregateId);
    await _updateCount();
    if (failure != null && !_terminalFailureController.isClosed) {
      _terminalFailureController.add(failure);
    }
  }

  Future<Map<String, dynamic>> _dispatchCommand(OutboxCommand cmd) async {
    if (WorkOrderOutboxFactory.commandTypes.contains(cmd.commandType)) {
      return _workOrderRemote.executeCommand(cmd);
    }
    if (DowntimeOutboxFactory.commandTypes.contains(cmd.commandType)) {
      return _downtimeRemote.executeCommand(cmd);
    }
    throw ArgumentError('Unknown commandType: ${cmd.commandType}');
  }

  bool isPermanentRejection(Object error) =>
      CommandErrorClassifier.isTerminal(error);
  bool isRateLimited(Object error) =>
      CommandErrorClassifier.isRateLimited(error);

  DateTime _nextTry(OutboxCommand cmd, CommandClassification known) =>
      DateTime.now().add(
        Duration(
          seconds: calculateBackoff(
            cmd.attempts,
            isRateLimited: known.type == CommandFailureType.retryableRateLimit,
          ),
        ),
      );

  int calculateBackoff(int attempts, {bool isRateLimited = false}) => min(
        60,
        isRateLimited
            ? 30 + attempts * 5 + _random.nextInt(6)
            : pow(2, min(5, attempts)).toInt() + _random.nextInt(3),
      );

  void _show(SyncEngineState state) {
    if (!_stateController.isClosed) _stateController.add(state);
  }

  Future<int> _updateCount() async {
    final count = await _outboxLocal.getPendingCount();
    if (!_countController.isClosed) _countController.add(count);
    return count;
  }

  void dispose() {
    _periodicTimer?.cancel();
    _netSub?.cancel();
    _stateController.close();
    _countController.close();
    _terminalFailureController.close();
  }
}

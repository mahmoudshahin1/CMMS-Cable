import '../../../features/work_orders/data/datasources/work_order_outbox_factory.dart';
import 'outbox_aggregate_reconciler.dart';
import 'outbox_command.dart';
import 'outbox_local_data_source.dart';

/// Every change raises an order's version, and the server refuses a command that
/// names an older one. This hands the version a command produced to the ones
/// queued behind it, so work done offline goes through in order.
class OrderVersions {
  final OutboxLocalDataSource _outbox;

  /// The last version of each order that this phone's own commands produced.
  final Map<String, int> _latest = {};

  OrderVersions(this._outbox);

  OutboxCommand apply(OutboxCommand cmd) {
    final latest = _latest[cmd.aggregateId];
    final expected = cmd.expectedVersion;
    // 0 or null: the command does not depend on the version.
    if (latest == null || expected == null || expected == 0) return cmd;
    return latest > expected ? cmd.copyWith(expectedVersion: latest) : cmd;
  }

  /// A jump of more than one means somebody else changed the order too, so the
  /// waiting commands keep their version and the server decides.
  Future<void> handOver(OutboxCommand cmd, Map<String, dynamic> result) async {
    final version = result['version'];
    if (version is! num ||
        result['id'] != cmd.aggregateId ||
        !WorkOrderOutboxFactory.changesOrder(cmd.commandType) ||
        version > (cmd.expectedVersion ?? version) + 1) {
      return;
    }
    _latest[cmd.aggregateId] = version.toInt();
    await OutboxAggregateReconciler.storeVersion(
      cmd.aggregateId,
      version.toInt(),
    );
    for (final waiting in await _outbox.getCommandsForAggregate(cmd.aggregateId)) {
      if (waiting.commandId == cmd.commandId ||
          (waiting.status != OutboxCommandStatus.pending &&
              waiting.status != OutboxCommandStatus.inFlight)) {
        continue;
      }
      final updated = apply(waiting);
      if (updated != waiting) await _outbox.enqueue(updated);
    }
  }

  /// A later change went through, so an older refusal no longer matters.
  Future<void> forgetRefused(String orderId) async {
    for (final old in await _outbox.getCommandsForAggregate(orderId)) {
      if (old.status == OutboxCommandStatus.failedConflict ||
          old.status == OutboxCommandStatus.failedRejected) {
        await _outbox.deleteCommand(old.commandId);
      }
    }
  }
}

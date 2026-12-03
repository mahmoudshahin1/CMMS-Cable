import '../../../downtime/domain/models/downtime_log_model.dart';
import '../../../work_orders/domain/enums/work_order_type.dart';
import '../../../work_orders/domain/models/work_order_model.dart';

/// One row of a machine's breakdown history ("تاريخ الأعطال").
///
/// A row is either a breakdown/corrective work order, or a recorded downtime
/// log that is NOT linked to one of those work orders ("توقف مسجّل").
class BreakdownHistoryEntry {
  final String id;
  final DateTime at;
  final WorkOrderModel? workOrder;
  final DowntimeLogModel? downtimeLog;
  final String? failureCode;
  final int? downtimeMinutes;

  const BreakdownHistoryEntry({
    required this.id,
    required this.at,
    this.workOrder,
    this.downtimeLog,
    this.failureCode,
    this.downtimeMinutes,
  });

  bool get isWorkOrder => workOrder != null;
}

int _logMinutes(DowntimeLogModel log) =>
    ((log.endTime ?? DateTime.now()).difference(log.startTime).inMinutes)
        .clamp(0, 1 << 30);

/// Merges a machine's breakdown/corrective work orders with its standalone
/// downtime logs, newest first. Downtime logs linked to one of the listed
/// work orders are folded into that work order (used as its downtime when the
/// work order has no `downtimeMinutes` yet).
List<BreakdownHistoryEntry> buildBreakdownHistory({
  required List<WorkOrderModel> workOrders,
  required List<DowntimeLogModel> downtimeLogs,
}) {
  final breakdowns = workOrders
      .where((w) =>
          w.type == WorkOrderType.breakdown ||
          w.type == WorkOrderType.corrective)
      .toList();
  final ids = breakdowns.map((w) => w.id).toSet();

  final linkedMinutes = <String, int>{};
  for (final log in downtimeLogs) {
    final woId = log.workOrderId;
    if (woId != null && ids.contains(woId)) {
      linkedMinutes[woId] = (linkedMinutes[woId] ?? 0) + _logMinutes(log);
    }
  }

  final rows = <BreakdownHistoryEntry>[
    for (final w in breakdowns)
      BreakdownHistoryEntry(
        id: w.id,
        at: w.createdAt,
        workOrder: w,
        failureCode: w.failureCode,
        downtimeMinutes: w.downtimeMinutes ?? linkedMinutes[w.id],
      ),
    for (final log in downtimeLogs)
      if (log.workOrderId == null || !ids.contains(log.workOrderId))
        BreakdownHistoryEntry(
          id: log.id,
          at: log.startTime,
          downtimeLog: log,
          downtimeMinutes: _logMinutes(log),
        ),
  ]..sort((a, b) => b.at.compareTo(a.at));
  return rows;
}

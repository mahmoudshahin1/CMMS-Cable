import '../enums/work_order_status.dart';
import '../models/work_order_model.dart';
import 'work_order_code.dart';

enum MyWorkTab { all, requests, active, review, overdue }

/// Work still in a technician's hands.
const Set<WorkOrderStatus> repairWaitingStatuses = {
  WorkOrderStatus.assigned,
  WorkOrderStatus.inProgress,
  WorkOrderStatus.pendingParts,
};

const Set<WorkOrderStatus> _openWorkOrderStatuses = {WorkOrderStatus.open, ...repairWaitingStatuses};

/// Everything that is not closed yet.
final Set<WorkOrderStatus> notClosedStatuses = {
  for (final s in WorkOrderStatus.values)
    if (s.isActive) s,
};

/// Returns true when a work order is past its SLA due date (`dueAt < now`,
/// strictly before `now`) and still in an active/open status.
bool isWorkOrderOverdue(WorkOrderModel wo, DateTime now) {
  final due = wo.dueAt;
  if (due == null) return false;
  if (!_openWorkOrderStatuses.contains(wo.status)) return false;
  return due.isBefore(now);
}

/// Pure filter powering the "My Work" tabs and search bar.
///
/// - [MyWorkTab.requests]:
///   - Technician (`isSupervisor == false`): assigned to tech and not started (`assigned`)
///   - Everyone else (`isSupervisor == true`): `open`, also one that was opened again
/// - [MyWorkTab.active]: `inProgress` or `pendingParts`; for a supervisor also `assigned`,
///   so every open report sits in exactly one stage
/// - [MyWorkTab.review]: repaired, waiting for the test run or for closing
/// - [MyWorkTab.overdue]: `dueAt < now` and still open/assigned/inProgress/pendingParts
/// - [query]: case-insensitive match against title, its code, machineId,
///   or machine code/name when [machinesById] is provided.
List<WorkOrderModel> filterMyWork(
  List<WorkOrderModel> all, {
  required MyWorkTab tab,
  required String query,
  required DateTime now,
  bool isSupervisor = false,
  Set<WorkOrderStatus>? statuses,
  Map<String, ({String code, String name})>? machinesById,
}) {
  final q = query.trim().toLowerCase();

  return all.where((wo) {
    final tabMatch = switch (tab) {
      MyWorkTab.all => true,
      MyWorkTab.requests =>
        isSupervisor
            ? wo.status == WorkOrderStatus.open
            : wo.status == WorkOrderStatus.assigned,
      MyWorkTab.active =>
        wo.status == WorkOrderStatus.inProgress ||
            wo.status == WorkOrderStatus.pendingParts ||
            (isSupervisor && wo.status == WorkOrderStatus.assigned),
      MyWorkTab.review =>
        wo.status == WorkOrderStatus.completed ||
            wo.status == WorkOrderStatus.verified,
      MyWorkTab.overdue => isWorkOrderOverdue(wo, now),
    };
    if (!tabMatch) return false;
    if (statuses != null && !statuses.contains(wo.status)) return false;

    if (q.isEmpty) return true;
    final m = machinesById?[wo.machineId];
    return wo.title.toLowerCase().contains(q) ||
        woNumber(wo, m?.code).toLowerCase().contains(q) ||
        wo.machineId.toLowerCase().contains(q) ||
        (m?.code.toLowerCase().contains(q) ?? false) ||
        (m?.name.toLowerCase().contains(q) ?? false);
  }).toList();
}

/// Picks the next job for a technician: highest priority first (`critical` >
/// `high` > `medium` > `low`), then earliest `dueAt` (falling back to
/// `createdAt`).
WorkOrderModel? pickNextWorkOrder(List<WorkOrderModel> candidates) {
  final eligible = candidates
      .where(
        (w) =>
            repairWaitingStatuses.contains(w.status),
      )
      .toList();
  if (eligible.isEmpty) return null;
  eligible.sort((a, b) {
    final byPriority = b.priority.index.compareTo(a.priority.index);
    if (byPriority != 0) return byPriority;
    final aDue = a.dueAt ?? a.createdAt;
    final bDue = b.dueAt ?? b.createdAt;
    return aDue.compareTo(bDue);
  });
  return eligible.first;
}

import '../../../../core/config/app_config.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/domain/models/user_model.dart';
import '../models/specialty_track_item.dart';
import '../enums/work_order_status.dart';
import '../enums/work_order_type.dart';
import '../models/work_order_model.dart';

/// May this person do a repair themselves?
bool canExecuteRepairs(UserModel user) => AppConfig.instance.can(
      'order_execute',
      orElse: user.role == UserRole.maintenanceTech || user.role.isMaintenanceLead,
    );

/// A supervisor of one trade manages only that one; the others lead both.
bool leadsTrade(UserModel user, String specialty) {
  final spec = user.role == UserRole.maintenanceSupervisor ? (user.speciality ?? '').trim().toLowerCase() : '';
  return spec.isEmpty || spec == 'both' || spec == specialty;
}

/// The fault is with the trade this supervisor does not lead: it is handed over
/// before they can work on it.
bool isOtherTrade(WorkOrderModel order, UserModel user) => _withOtherTrade(order.breakdownType, user);

/// Only a supervisor of mechanical or electrical is kept to their own trade, as
/// the server does; one of any other speciality is not.
bool _withOtherTrade(String? trade, UserModel user) {
  if (user.role != UserRole.maintenanceSupervisor) return false;
  final spec = (user.speciality ?? '').trim().toLowerCase();
  const trades = {'mechanical', 'electrical'};
  return trades.contains(trade) && trades.contains(spec) && trade != spec;
}

/// The trade [user] may hand this fault to, or null. The server checks again:
/// a supervisor hands over their own trade's faults, the engineer either way.
String? handOverTarget(WorkOrderModel order, UserModel? user) {
  if (user == null || !user.role.isMaintenanceLead || !canExecuteRepairs(user)) return null;
  if (order.breakdownType == 'mechanical_electrical') return null;
  if (order.type != WorkOrderType.breakdown && order.type != WorkOrderType.corrective) return null;
  if (!const {
    WorkOrderStatus.open,
    WorkOrderStatus.assigned,
    WorkOrderStatus.inProgress,
    WorkOrderStatus.pendingParts,
  }.contains(order.status)) {
    return null;
  }
  final from = order.breakdownType ??
      (order.failureCategories.contains('electrical') ? 'electrical' : 'mechanical');
  if (_withOtherTrade(from, user)) return null;
  return from == 'mechanical' ? 'electrical' : 'mechanical';
}

/// A repair with two trades where the halves were given out: each technician
/// finishes their own, and the order has no form of its own. It has one again
/// when both are done and the order was sent back.
bool finishedByTrades(List<SpecialtyTrackItem> tracks) =>
    tracks.length > 1 &&
    tracks.any((t) => t.assignedTo != null) &&
    !tracks.every((t) => t.isDone);

/// Did this person repair the order, or a half of it?
bool didRepair(
  UserModel user,
  WorkOrderModel order,
  List<SpecialtyTrackItem> tracks,
) =>
    order.assignedToTechnicianId == user.id ||
    tracks.any((t) => t.assignedTo == user.id);

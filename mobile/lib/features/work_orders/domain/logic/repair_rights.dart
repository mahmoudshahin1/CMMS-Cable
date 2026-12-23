import '../../../../core/config/app_config.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/domain/models/user_model.dart';
import '../models/specialty_track_item.dart';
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

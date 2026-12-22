import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hive/hive.dart';

import '../../features/auth/domain/enums/user_role.dart';
import '../../features/auth/domain/models/user_model.dart';
import '../database/hive_boxes.dart';

/// Persists and evaluates the "Show other departments" toggle for
/// department-scoped production leads ([UserRole.productionSupervisor] and
/// [UserRole.productionEngineer]).
class DepartmentScopeCubit extends Cubit<bool> {
  static const String _settingsKey = 'show_other_departments';

  DepartmentScopeCubit() : super(_readInitial());

  /// Reads [DepartmentScopeCubit] if provided above [context], else returns null.
  static DepartmentScopeCubit? maybeOf(
    BuildContext context, {
    bool listen = true,
  }) {
    try {
      return listen
          ? context.watch<DepartmentScopeCubit>()
          : context.read<DepartmentScopeCubit>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  static bool evalHasToggle(UserModel? user) =>
      user != null && user.role.isProductionLead && user.allDepartmentCodes.isNotEmpty;

  static bool evalLockedToOwnDept(UserModel? user, {bool showOther = false}) {
    if (user == null) return false;
    if (user.role == UserRole.operator) return true;
    if (user.role.isProductionLead && user.allDepartmentCodes.isNotEmpty) {
      return !showOther;
    }
    return false;
  }

  static bool _readInitial() {
    try {
      if (Hive.isBoxOpen(HiveBoxes.settingsBox)) {
        final raw = Hive.box(HiveBoxes.settingsBox).get(_settingsKey);
        if (raw is bool) return raw;
      }
    } catch (_) {
      // Hive may not be initialized in unit/widget tests.
    }
    return false;
  }

  bool get showOtherDepartments => state;

  /// Only production leads with an assigned department have the toggle.
  bool hasToggle(UserModel? user) => evalHasToggle(user);

  /// True when the user's views should be filtered to their own department.
  bool isLockedToOwnDept(UserModel? user) =>
      evalLockedToOwnDept(user, showOther: state);

  Future<void> setShowOtherDepartments(bool value) async {
    emit(value);
    try {
      if (Hive.isBoxOpen(HiveBoxes.settingsBox)) {
        await Hive.box(HiveBoxes.settingsBox).put(_settingsKey, value);
      }
    } catch (_) {
      // Ignore storage failures in test environments.
    }
  }

  Future<void> toggle() => setShowOtherDepartments(!state);
}

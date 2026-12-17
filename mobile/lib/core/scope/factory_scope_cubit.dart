import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hive/hive.dart';

import '../../features/auth/domain/models/user_model.dart';
import '../database/hive_boxes.dart';

/// Holds the active factory selection (`'power'`, `'telecom'`, or `'all'`)
/// for cross-factory users (Admin, Maintenance, Plant Manager), and locks
/// single-factory users to their assigned factory.
class FactoryScopeCubit extends Cubit<String> {
  static const String _settingsKey = 'selected_factory_code';
  static const String allFactories = 'all';

  FactoryScopeCubit() : super(_readInitial());

  static FactoryScopeCubit? maybeOf(
    BuildContext context, {
    bool listen = true,
  }) {
    try {
      return listen
          ? context.watch<FactoryScopeCubit>()
          : context.read<FactoryScopeCubit>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  static String _readInitial() {
    try {
      if (Hive.isBoxOpen(HiveBoxes.settingsBox)) {
        final raw = Hive.box(HiveBoxes.settingsBox).get(_settingsKey);
        if (raw is String && raw.trim().isNotEmpty) {
          return raw.trim().toLowerCase();
        }
      }
    } catch (_) {}
    return allFactories;
  }

  /// Ensures [state] is valid for [user]. Single-factory users are locked
  /// to their assigned factory; cross-factory users keep their choice (or `'all'`).
  void syncWithUser(UserModel? user) {
    if (user == null) return;
    final allowed = user.accessibleFactoryCodes;
    if (!user.isCrossFactory) {
      final locked = allowed.isNotEmpty ? allowed.first : 'power';
      if (state != locked) {
        selectFactory(locked);
      }
      return;
    }
    if (state != allFactories && !allowed.contains(state)) {
      selectFactory(allFactories);
    }
  }

  Future<void> selectFactory(String code) async {
    final clean = code.trim().toLowerCase();
    final next = clean.isEmpty ? allFactories : clean;
    if (state != next) {
      emit(next);
    }
    try {
      if (Hive.isBoxOpen(HiveBoxes.settingsBox)) {
        await Hive.box(HiveBoxes.settingsBox).put(_settingsKey, next);
      }
    } catch (_) {}
  }
}

import 'package:flutter/material.dart';

import '../../features/assets/domain/enums/machine_status.dart';
import '../../features/assets/domain/models/machine_model.dart';
import '../theme/c_palette.dart';

/// Concept C status vocabulary for machines:
/// running = green, idle = amber, stopped = red, under repair = purple.
///
/// Single source of truth for status color / icon / label key so the plant
/// floor cards, status pills, scanner and sheets always agree.
class MachineStatusStyle {
  final Color color;
  final IconData icon;

  /// Localization key (see ar/en_redesign_assets_strings.dart).
  final String labelKey;

  const MachineStatusStyle._(this.color, this.icon, this.labelKey);

  static MachineStatusStyle of(MachineStatus status) {
    switch (status) {
      case MachineStatus.running:
        return const MachineStatusStyle._(
          CPalette.done,
          Icons.play_circle_rounded,
          'c_status_running',
        );
      case MachineStatus.idle:
        return const MachineStatusStyle._(
          CPalette.assigned,
          Icons.pause_circle_rounded,
          'c_status_idle',
        );
      case MachineStatus.downtimeProcess:
      case MachineStatus.downtimeMaintenance:
        return const MachineStatusStyle._(
          CPalette.critical,
          Icons.error_rounded,
          'c_status_stopped',
        );
      case MachineStatus.preventiveMaintenance:
      case MachineStatus.underRepair:
        return const MachineStatusStyle._(
          CPalette.fixing,
          Icons.handyman_rounded,
          'c_status_repair',
        );
      case MachineStatus.offline:
        return const MachineStatusStyle._(
          Color(0xFF64748B),
          Icons.power_settings_new_rounded,
          'c_status_offline',
        );
    }
  }
}

/// Machine counts bucketed the way the plant-floor header shows them.
class MachineStatusCounts {
  final int running;
  final int idle;
  final int stopped;
  final int underRepair;

  const MachineStatusCounts({
    required this.running,
    required this.idle,
    required this.stopped,
    required this.underRepair,
  });

  factory MachineStatusCounts.fromMachines(Iterable<MachineModel> machines) {
    var running = 0, idle = 0, stopped = 0, repair = 0;
    for (final m in machines) {
      switch (m.status) {
        case MachineStatus.running:
          running++;
        case MachineStatus.idle:
          idle++;
        case MachineStatus.downtimeProcess:
        case MachineStatus.downtimeMaintenance:
        case MachineStatus.offline:
          stopped++;
        case MachineStatus.preventiveMaintenance:
        case MachineStatus.underRepair:
          repair++;
      }
    }
    return MachineStatusCounts(
      running: running,
      idle: idle,
      stopped: stopped,
      underRepair: repair,
    );
  }
}

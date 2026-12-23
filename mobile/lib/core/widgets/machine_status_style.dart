import 'package:flutter/material.dart';

import '../../features/assets/domain/enums/machine_status.dart';
import '../../features/assets/domain/models/machine_model.dart';
import '../design/status_styles.dart' as ds;

/// Bridge wrapper preserving the legacy `MachineStatusStyle.of(status)` API
/// while delegating to the unified [ds.MachineStatusStyle].
class MachineStatusStyle {
  final Color color;
  final Color backgroundColor;
  final IconData icon;
  final String labelKey;

  const MachineStatusStyle._(
    this.color,
    this.backgroundColor,
    this.icon,
    this.labelKey,
  );

  static MachineStatusStyle of(
    MachineStatus status, {
    Brightness brightness = Brightness.light,
  }) {
    final v = ds.MachineStatusStyle.of(status, brightness: brightness);
    return MachineStatusStyle._(v.fg, v.bg, v.icon, v.labelKey);
  }
}

/// Machine counts bucketed the way the plant-floor header shows them.
class MachineStatusCounts {
  final int running;
  final int idle;
  final int stopped;
  final int underRepair;

  /// In work, but not at full power: counted among the running ones on the bar.
  final int partial;

  const MachineStatusCounts({
    required this.running,
    required this.idle,
    required this.stopped,
    required this.underRepair,
    this.partial = 0,
  });

  factory MachineStatusCounts.fromMachines(Iterable<MachineModel> machines) {
    var running = 0, idle = 0, stopped = 0, repair = 0, partial = 0;
    for (final m in machines) {
      switch (m.status) {
        case MachineStatus.running:
          running++;
        case MachineStatus.partial:
          partial++;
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
      partial: partial,
    );
  }
}

import 'package:flutter/material.dart';

import '../../features/assets/domain/enums/machine_status.dart';
import '../localization/app_strings.dart';
import 'c_kit.dart';
import 'machine_status_style.dart';

/// Concept C tinted status pill for a [MachineStatus].
///
/// [animateGlow] is kept for API compatibility; the redesigned pill is flat.
class StatusBadge extends StatelessWidget {
  final MachineStatus status;
  final bool animateGlow;
  final bool compact;

  const StatusBadge({
    super.key,
    required this.status,
    this.animateGlow = true,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final style = MachineStatusStyle.of(status);
    return CStatusPill(
      label: context.tr(style.labelKey),
      color: style.color,
      icon: compact ? null : style.icon,
    );
  }
}

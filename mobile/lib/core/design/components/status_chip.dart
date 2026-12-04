import 'package:flutter/material.dart';

import '../../../features/assets/domain/enums/machine_status.dart';
import '../../../features/work_orders/domain/enums/work_order_status.dart';
import '../../localization/app_strings.dart';
import '../app_typography.dart';
import '../status_styles.dart';
import '../tokens.dart';

/// Compact tonal status badge backed by [StatusStyle].
///
/// Always pairs colour with an icon and text so status is never conveyed by
/// colour alone.
class StatusChip extends StatelessWidget {
  final String label;
  final Color fg;
  final Color bg;
  final IconData icon;
  final bool compact;

  const StatusChip({
    super.key,
    required this.label,
    required this.fg,
    required this.bg,
    required this.icon,
    this.compact = false,
  });

  factory StatusChip.fromStyle(
    StatusVisual style, {
    Key? key,
    required String label,
    bool compact = false,
  }) =>
      StatusChip(
        key: key,
        label: label,
        fg: style.fg,
        bg: style.bg,
        icon: style.icon,
        compact: compact,
      );

  factory StatusChip.workOrder(
    BuildContext context,
    WorkOrderStatus status, {
    Key? key,
    String? label,
    bool compact = false,
  }) {
    final style = WoStatusStyle.of(
      status,
      brightness: Theme.of(context).brightness,
    );
    return StatusChip.fromStyle(
      style,
      key: key,
      label: label ?? context.tr(style.labelKey),
      compact: compact,
    );
  }

  factory StatusChip.machine(
    BuildContext context,
    MachineStatus status, {
    Key? key,
    String? label,
    bool compact = false,
  }) {
    final style = MachineStatusStyle.of(
      status,
      brightness: Theme.of(context).brightness,
    );
    return StatusChip.fromStyle(
      style,
      key: key,
      label: label ?? context.tr(style.labelKey),
      compact: compact,
    );
  }

  factory StatusChip.ticket(
    BuildContext context,
    String status, {
    Key? key,
    String? label,
    bool compact = false,
  }) {
    final style = TicketStatusStyle.of(
      status,
      brightness: Theme.of(context).brightness,
    );
    return StatusChip.fromStyle(
      style,
      key: key,
      label: label ?? context.tr(style.labelKey),
      compact: compact,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? AppSpace.xs + 2 : AppSpace.sm,
          vertical: compact ? 3 : AppSpace.xs,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: AppRadius.pillAll,
          border: Border.all(color: fg.withValues(alpha: 0.24)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: compact ? 13 : AppIconSize.sm - 1, color: fg),
            const SizedBox(width: AppSpace.xs),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.caption(context).copyWith(
                  color: fg,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

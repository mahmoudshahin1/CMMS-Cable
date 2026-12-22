import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../features/assets/domain/enums/department_type.dart';
import '../../features/assets/domain/enums/machine_status.dart';
import '../../features/assets/domain/models/machine_model.dart';
import '../../features/work_orders/domain/models/work_order_model.dart';
import '../../features/work_orders/presentation/cubit/work_order_cubit.dart';
import '../../features/work_orders/presentation/cubit/work_order_state.dart';
import '../../features/work_orders/presentation/widgets/live_downtime_counter_widget.dart';
import '../design/app_typography.dart';
import '../design/cmms_colors.dart';
import '../design/components/components.dart';
import '../design/status_styles.dart' as design_styles;
import '../design/tokens.dart';
import '../localization/app_strings.dart';
import '../utils/bidi_text.dart';

/// Plant-floor machine tile built on [AppCard] with natural height (no fixed
/// 150 px clipping): logical-start status edge, LTR-safe machine name,
/// code · department, [StatusChip], live downtime if down, and an optional
/// >= 48 dp report icon button shown ONLY when [onReportDowntime] is provided.
class MachineCard extends StatelessWidget {
  final MachineModel machine;
  final WorkOrderModel? activeWorkOrder;
  final VoidCallback onTap;
  final VoidCallback? onReportDowntime;

  const MachineCard({
    super.key,
    required this.machine,
    this.activeWorkOrder,
    required this.onTap,
    this.onReportDowntime,
  });

  WorkOrderModel? _resolveActiveWorkOrder(
    BuildContext context,
    bool isDowntime,
  ) {
    if (activeWorkOrder != null) return activeWorkOrder;
    if (!isDowntime) return null;
    try {
      final woState = context.watch<WorkOrderCubit>().state;
      if (woState is WorkOrderLoaded) {
        final mid = machine.id.toLowerCase();
        final code = machine.code.toLowerCase();
        for (final w in woState.activeWorkOrders) {
          final target = w.machineId.toLowerCase();
          if (target == mid || target == code) return w;
        }
      }
    } catch (_) {}
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isDowntime = machine.status.isDowntime;
    final activeWo = _resolveActiveWorkOrder(context, isDowntime);
    final statusStyle = design_styles.MachineStatusStyle.of(
      machine.status,
      brightness: Theme.of(context).brightness,
    );

    return AppCard(
      key: Key('factory_machine_tile_${machine.code}'),
      variant: AppCardVariant.accentEdge,
      accentColor: statusStyle.fg,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm,
        vertical: AppSpace.xs + 1,
      ),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: AppSpace.xs + 2,
                  runSpacing: AppSpace.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      machine.code,
                      textDirection: TextDirection.ltr,
                      style: AppText.caption(context).copyWith(
                        color: colors.inkMuted,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    StatusChip.machine(context, machine.status, compact: true),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  machine.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textDirection: textDirectionFor(machine.name),
                  style: AppText.heading(context)
                      .copyWith(color: colors.ink, fontSize: 14),
                ),
                const SizedBox(height: 2),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      machine.departmentLabel(context.isArabic),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption(context).copyWith(
                        color: colors.inkMuted,
                      ),
                    ),
                    if (activeWo != null)
                      LiveDowntimeCounterWidget.fromWorkOrder(activeWo),
                  ],
                ),
              ],
            ),
          ),
          if (onReportDowntime != null) ...[
            const SizedBox(width: AppSpace.xs),
            IconButton(
              key: Key('factory_machine_report_${machine.code}'),
              tooltip: context.tr('pf_report_issue'),
              onPressed: onReportDowntime,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              style: IconButton.styleFrom(
                backgroundColor: (isDowntime ? colors.danger : colors.brand)
                    .withValues(alpha: 0.10),
                foregroundColor: isDowntime ? colors.danger : colors.brand,
              ),
              icon: const Icon(Icons.warning_amber_rounded, size: 20),
            ),
          ] else ...[
            const SizedBox(width: AppSpace.xs),
            Icon(
              Icons.chevron_right_rounded,
              size: AppIconSize.md,
              color: colors.inkMuted,
            ),
          ],
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../features/assets/domain/enums/department_type.dart';
import '../../features/assets/domain/enums/machine_status.dart';
import '../../features/assets/domain/models/machine_model.dart';
import '../../features/work_orders/domain/models/work_order_model.dart';
import '../../features/work_orders/presentation/cubit/work_order_cubit.dart';
import '../../features/work_orders/presentation/cubit/work_order_state.dart';
import '../../features/work_orders/presentation/widgets/live_downtime_counter_widget.dart';
import '../localization/app_strings.dart';
import '../theme/app_colors.dart';
import 'c_kit.dart';
import 'machine_status_style.dart';
import 'status_badge.dart';

/// Concept C plant-floor machine card: accent strip colored by machine
/// status, name, "code · department", status pill and a quick report action.
class MachineCard extends StatelessWidget {
  /// Fixed card height used by the plant-floor grid.
  static const double height = 150;

  final MachineModel machine;
  final WorkOrderModel? activeWorkOrder;
  final VoidCallback onTap;
  final VoidCallback onReportDowntime;

  const MachineCard({
    super.key,
    required this.machine,
    this.activeWorkOrder,
    required this.onTap,
    required this.onReportDowntime,
  });

  WorkOrderModel? _resolveActiveWorkOrder(BuildContext context, bool isDowntime) {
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
    final isDowntime = machine.status.isDowntime;
    final activeWo = _resolveActiveWorkOrder(context, isDowntime);
    final style = MachineStatusStyle.of(machine.status);
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15);

    // Strip (5) + vertical padding (14 * 2) + the 1px dark-mode border (2)
    // are consumed by CAccentCard / CCard.
    const contentHeight = height - 5 - 28 - 2;

    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: scaler),
      child: CAccentCard(
        accent: style.color,
        onTap: onTap,
        child: SizedBox(
          height: contentHeight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    machine.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: cTitleColor(context),
                      fontSize: 14.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${machine.code} · ${machine.department.localizedName(context.isArabic)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: cMutedColor(context),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (activeWo != null) ...[
                    const SizedBox(height: 4),
                    LiveDowntimeCounterWidget.fromWorkOrder(activeWo),
                  ],
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: StatusBadge(
                          status: machine.status,
                          compact: true,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Tooltip(
                    message: isDowntime
                        ? context.tr('pf_view_downtime')
                        : context.tr('pf_report_issue'),
                    child: InkWell(
                      onTap: onReportDowntime,
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: (isDowntime
                                  ? AppColors.downMaintenanceRed
                                  : cMutedColor(context))
                              .withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          isDowntime
                              ? Icons.timer_outlined
                              : Icons.warning_amber_rounded,
                          size: 16,
                          color: isDowntime
                              ? AppColors.downMaintenanceRed
                              : cMutedColor(context),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../../work_orders/presentation/cubit/work_order_state.dart';
import '../../../domain/enums/machine_status.dart';
import '../../../domain/models/machine_model.dart';
import '../../../domain/models/process_log_model.dart';
import '../../cubit/machine_cubit.dart';
import '../../cubit/machine_state.dart';

/// Speed to display for [machine]: the newest logged reading when one exists,
/// otherwise the machine row's own `currentSpeedMpm`. Returns `null` when the
/// machine is meant to be running but no reading is available.
double? resolveDisplaySpeed(MachineModel machine, ProcessLogModel? latestLog) {
  if (machine.status != MachineStatus.running) return 0;
  final speed = latestLog?.speedMpm ?? machine.currentSpeedMpm;
  return speed > 0 ? speed : null;
}

/// Three soft stat tiles (current speed / last maintenance / open work
/// orders) shown inside the scanned-machine sheet. All values are real: speed
/// comes from the latest logged process reading (or the machine row), the open
/// order count from [WorkOrderCubit].
class ScannedMachineMetricsCard extends StatefulWidget {
  final MachineModel machine;

  const ScannedMachineMetricsCard({
    super.key,
    required this.machine,
  });

  @override
  State<ScannedMachineMetricsCard> createState() =>
      _ScannedMachineMetricsCardState();
}

class _ScannedMachineMetricsCardState extends State<ScannedMachineMetricsCard> {
  ProcessLogModel? _latestLog;

  @override
  void initState() {
    super.initState();
    _loadLatestLog();
  }

  @override
  void didUpdateWidget(covariant ScannedMachineMetricsCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.machine.id != widget.machine.id) _loadLatestLog();
  }

  Future<void> _loadLatestLog() async {
    try {
      final logs = await context
          .read<MachineCubit>()
          .repository
          .getProcessLogsForMachine(widget.machine.id);
      if (!mounted) return;
      ProcessLogModel? latest;
      for (final log in logs) {
        if (latest == null || log.timestamp.isAfter(latest.timestamp)) {
          latest = log;
        }
      }
      setState(() => _latestLog = latest);
    } catch (_) {
      // Process-log storage unavailable (e.g. tests): fall back to the row.
    }
  }

  MachineModel _freshMachine(MachineState state) {
    if (state is MachineLoaded) {
      for (final m in state.allMachines) {
        if (m.id == widget.machine.id) return m;
      }
    }
    return widget.machine;
  }

  int _openOrders(BuildContext context, MachineModel machine) {
    try {
      final woState = context.watch<WorkOrderCubit>().state;
      if (woState is WorkOrderLoaded) {
        final id = machine.id.toLowerCase();
        final code = machine.code.toLowerCase();
        return woState.activeWorkOrders.where((w) {
          final target = w.machineId.toLowerCase();
          return target == id || target == code;
        }).length;
      }
    } catch (_) {}
    return 0;
  }

  String _lastMaintenance(BuildContext context, MachineModel machine) {
    final at = machine.lastMaintenanceAt;
    if (at == null) return '—';
    final days = DateTime.now().difference(at).inDays;
    if (days <= 0) return context.tr('sm_today');
    return context.trArgs('sm_days', {'n': '$days'});
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<MachineCubit, MachineState>(
      listener: (_, __) => _loadLatestLog(),
      child: Builder(
        builder: (context) {
          final machine = _freshMachine(context.watch<MachineCubit>().state);
          final speed = resolveDisplaySpeed(machine, _latestLog);
          final orders = _openOrders(context, machine);

          return Row(
            children: [
              Expanded(
                child: _MetricTile(
                  value: speed == null
                      ? '—'
                      : context.trArgs('sm_speed_value', {
                          'val': speed.toStringAsFixed(
                            speed % 1 == 0 ? 0 : 1,
                          ),
                        }),
                  label: context.tr('sm_speed'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricTile(
                  value: _lastMaintenance(context, machine),
                  label: context.tr('sm_last_maint'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MetricTile(
                  value: '$orders',
                  label: context.tr('sm_open_orders'),
                  valueColor: orders > 0 ? CPalette.high : AppColors.runningEmerald,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  final String value;
  final String label;
  final Color? valueColor;

  const _MetricTile({
    required this.value,
    required this.label,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
      decoration: BoxDecoration(
        color: cFieldColor(context),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                color: valueColor ?? cTitleColor(context),
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: cMutedColor(context),
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

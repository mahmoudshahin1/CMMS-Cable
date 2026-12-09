import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/scope/department_scope_cubit.dart';
import '../../../../../core/widgets/machine_status_style.dart';
import '../../../../auth/presentation/cubit/auth_cubit.dart';
import '../../cubit/machine_cubit.dart';
import '../../cubit/machine_state.dart';

/// Compact status summary strip (running / idle / stopped / under repair)
/// respecting the signed-in user's department scope.
class PlantFactoryKpiBar extends StatelessWidget {
  const PlantFactoryKpiBar({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return BlocBuilder<MachineCubit, MachineState>(
      builder: (context, state) {
        final scope = DepartmentScopeCubit.maybeOf(context);
        final currentUser = context.watch<AuthCubit>().currentUser;
        final hasDeptScope = DepartmentScopeCubit.evalLockedToOwnDept(
          currentUser,
          showOther: scope?.state ?? false,
        );

        var counts = const MachineStatusCounts(
          running: 0,
          idle: 0,
          stopped: 0,
          underRepair: 0,
        );

        if (state is MachineLoaded) {
          final scoped = (hasDeptScope &&
                  currentUser != null &&
                  currentUser.allDepartments.isNotEmpty)
              ? state.allMachines
                  .where((m) => currentUser.ownsDepartment(m.department))
              : state.allMachines;
          counts = MachineStatusCounts.fromMachines(scoped);
        }

        final items = [
          (value: '${counts.running}', label: context.tr('pf_stat_running'), color: colors.success),
          (value: '${counts.idle}', label: context.tr('pf_stat_idle'), color: colors.warning),
          (value: '${counts.stopped}', label: context.tr('pf_stat_stopped'), color: colors.danger),
          (value: '${counts.underRepair}', label: context.tr('pf_stat_repair'), color: colors.info),
        ];

        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.xs + 2,
                      vertical: AppSpace.sm,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceAlt,
                      borderRadius: AppRadius.mdAll,
                      border: Border.all(color: colors.border),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          items[i].value,
                          style: AppText.heading(context).copyWith(
                            color: items[i].color,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          items[i].label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: AppText.caption(context).copyWith(
                            color: colors.inkMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

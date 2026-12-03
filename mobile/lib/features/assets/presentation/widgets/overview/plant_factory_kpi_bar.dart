import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../../../core/widgets/machine_status_style.dart';
import '../../../../auth/domain/enums/user_role.dart';
import '../../../../auth/presentation/cubit/auth_cubit.dart';
import '../../cubit/machine_cubit.dart';
import '../../cubit/machine_state.dart';

/// Glass stat tiles (running / idle / stopped / under repair) shown inside the
/// plant-floor gradient header. Counts come from real [MachineCubit] data and
/// respect the signed-in user's department scope.
class PlantFactoryKpiBar extends StatelessWidget {
  const PlantFactoryKpiBar({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MachineCubit, MachineState>(
      builder: (context, state) {
        final currentUser = context.watch<AuthCubit>().currentUser;
        final userDept = currentUser?.department;
        final isPlantManager = currentUser?.role == UserRole.plantManager;
        final isOperator = currentUser?.role == UserRole.operator;
        final hasDeptScope = isOperator || (userDept != null && !isPlantManager);

        var counts = const MachineStatusCounts(
          running: 0,
          idle: 0,
          stopped: 0,
          underRepair: 0,
        );

        if (state is MachineLoaded) {
          final scoped = (hasDeptScope && userDept != null)
              ? state.allMachines.where((m) => m.department == userDept)
              : state.allMachines;
          counts = MachineStatusCounts.fromMachines(scoped);
        }

        return CGlassStatRow(
          stats: [
            (value: '${counts.running}', label: context.tr('pf_stat_running')),
            (value: '${counts.idle}', label: context.tr('pf_stat_idle')),
            (value: '${counts.stopped}', label: context.tr('pf_stat_stopped')),
            (value: '${counts.underRepair}', label: context.tr('pf_stat_repair')),
          ],
        );
      },
    );
  }
}

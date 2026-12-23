import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/components/app_surface.dart';
import '../../../../../core/design/status_styles.dart';
import '../../../domain/enums/machine_status.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/scope/person_scope.dart';
import '../../../../../core/widgets/machine_status_style.dart' show MachineStatusCounts;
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
        final scope = PersonScope.of(context, context.watch<AuthCubit>().currentUser);

        var counts = const MachineStatusCounts(
          running: 0,
          idle: 0,
          stopped: 0,
          underRepair: 0,
        );

        if (state is MachineLoaded) {
          counts = MachineStatusCounts.fromMachines(state.allMachines.where(scope.seesMachine));
        }

        final items = [
          (value: '${counts.running}', label: context.tr('pf_stat_running'), color: colors.success),
          if (counts.partial > 0)
            (value: '${counts.partial}', label: context.tr('c_status_partial'), color: MachineStatusStyle.of(MachineStatus.partial, brightness: Theme.of(context).brightness).fg),
          (value: '${counts.idle}', label: context.tr('pf_stat_idle'), color: colors.warning),
          (value: '${counts.stopped}', label: context.tr('pf_stat_stopped'), color: colors.danger),
          (value: '${counts.underRepair}', label: context.tr('pf_stat_repair'), color: MachineStatusStyle.of(MachineStatus.underRepair, brightness: Theme.of(context).brightness).fg),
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
                      horizontal: AppSpace.xxs,
                      vertical: AppSpace.sm,
                    ),
                    // The same colours as the cards under it.
                    decoration: appSurface(context, radius: AppRadius.md, tint: items[i].color),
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
                            color: colors.ink,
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

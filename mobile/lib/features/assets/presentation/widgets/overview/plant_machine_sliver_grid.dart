import '../../../domain/enums/machine_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/departments/department_catalog.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/scope/person_scope.dart';
import '../../../../../core/widgets/machine_card.dart';
import '../../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../../work_orders/presentation/screens/create_repair_request_screen.dart';
import '../../../domain/models/machine_model.dart';
import '../../cubit/machine_cubit.dart';
import '../../cubit/machine_state.dart';
import '../../screens/machine_detail_screen.dart';
import '../scanner/scanned_machine_actions.dart';

/// Sliver list rendering plant machines with natural height (no fixed 150 px
/// clipping). Tapping a tile opens [MachineDetailScreen]; the report icon button
/// appears ONLY for permitted users via [canReportMachineBreakdown].
class PlantMachineSliverGrid extends StatelessWidget {
  final void Function(MachineModel machine)? onReportDowntime;

  const PlantMachineSliverGrid({
    super.key,
    this.onReportDowntime,
  });

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MachineCubit, MachineState>(
      builder: (context, state) {
        final currentUser = context.watch<AuthCubit>().currentUser;
        final scope = PersonScope.of(context, currentUser);
        final hasDeptScope = scope.lockedToOwnDepartments;

        if (state is MachineLoading) {
          return const SliverToBoxAdapter(child: LoadingView(itemCount: 4));
        }
        if (state is MachineError) {
          return SliverFillRemaining(
            hasScrollBody: false,
            child: ErrorView(
              message: context.isArabic ? 'الماكينات مظهرتش. جرّب تاني.' : 'The machines did not load. Try again.',
              onRetry: () => context.read<MachineCubit>().loadMachines(),
            ),
          );
        }
        if (state is MachineLoaded) {
          // The chips only count where the person can choose between departments.
          final owned = currentUser?.allDepartmentCodes ?? const <String>[];
          final chosen = (state.selectedDepartmentCode ?? '').toLowerCase();
          final noChoice = currentUser?.scopeLevel == 'machine' ||
              (hasDeptScope && (owned.length <= 1 || !owned.contains(chosen)));
          final machines = (noChoice ? state.allMachines : state.filteredMachines).where(scope.seesMachine).toList()
            // What needs somebody comes first: breakdowns, repairs, stops, then the running ones.
            ..sort((a, b) {
              final order = _urgency(a.status) - _urgency(b.status);
              return order != 0 ? order : a.code.compareTo(b.code);
            });

          if (machines.isEmpty) {
            return SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyView(
                icon: Icons.precision_manufacturing_outlined,
                title: hasDeptScope
                    ? context.trArgs('no_dept_machines', {
                        'dept': DepartmentCatalog.labelFor(
                          currentUser?.effectiveDepartmentCode,
                          isArabic: context.isArabic,
                        ),
                      })
                    : context.tr('no_machines_found'),
              ),
            );
          }

          return SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.md,
              AppSpace.xs,
              AppSpace.md,
              AppSpace.xl,
            ),
            sliver: SliverList.separated(
              itemCount: machines.length,
              separatorBuilder: (_, __) => const SizedBox(height: AppSpace.sm),
              itemBuilder: (context, index) {
                final machine = machines[index];
                final canReport = canReportMachineBreakdown(
                  currentUser,
                  machine,
                );
                return MachineCard(
                  machine: machine,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            MachineDetailScreen(machineCode: machine.code),
                      ),
                    );
                  },
                  onReportDowntime: canReport
                      ? () {
                          if (onReportDowntime != null) {
                            onReportDowntime!(machine);
                          } else {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => CreateRepairRequestScreen(
                                  initialMachine: machine,
                                ),
                              ),
                            );
                          }
                        }
                      : null,
                );
              },
            ),
          );
        }
        return const SliverToBoxAdapter(child: SizedBox.shrink());
      },
    );
  }
}

int _urgency(MachineStatus status) => switch (status) {
      MachineStatus.downtimeMaintenance => 0,
      MachineStatus.downtimeProcess => 1,
      MachineStatus.underRepair => 2,
      MachineStatus.partial => 3,
      MachineStatus.idle => 4,
      MachineStatus.preventiveMaintenance => 5,
      MachineStatus.running => 6,
      MachineStatus.offline => 7,
    };

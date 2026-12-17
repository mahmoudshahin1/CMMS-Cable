import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/departments/department_catalog.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/scope/department_scope_cubit.dart';
import '../../../../../core/scope/factory_scope_cubit.dart';
import '../../../../../core/widgets/machine_card.dart';
import '../../../../auth/domain/enums/user_role.dart';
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
        final scope = DepartmentScopeCubit.maybeOf(context);
        final factoryScope = FactoryScopeCubit.maybeOf(context);
        final currentUser = context.watch<AuthCubit>().currentUser;
        final isOperator = currentUser?.role == UserRole.operator;
        final hasDeptScope = DepartmentScopeCubit.evalLockedToOwnDept(
          currentUser,
          showOther: scope?.state ?? false,
        );
        final activeFactory = factoryScope?.state;

        if (state is MachineLoading) {
          return const SliverToBoxAdapter(child: LoadingView(itemCount: 4));
        }
        if (state is MachineError) {
          return SliverFillRemaining(
            hasScrollBody: false,
            child: ErrorView(
              message: state.message,
              onRetry: () => context.read<MachineCubit>().loadMachines(),
            ),
          );
        }
        if (state is MachineLoaded) {
          bool matchesFactory(MachineModel m) {
            if (currentUser != null && !currentUser.canAccessFactory(m.effectiveFactoryCode)) {
              return false;
            }
            if (activeFactory == null ||
                activeFactory == FactoryScopeCubit.allFactories) {
              return true;
            }
            return m.effectiveFactoryCode == activeFactory;
          }

          final List<MachineModel> machines;
          if (currentUser != null && currentUser.scopeLevel == 'machine') {
            machines = state.allMachines
                .where((m) => matchesFactory(m) && currentUser.canActOnMachine(m))
                .toList();
          } else if (hasDeptScope &&
              currentUser != null &&
              currentUser.allDepartmentCodes.isNotEmpty) {
            machines = state.allMachines
                .where(
                  (m) => matchesFactory(m) && currentUser.canActOnMachine(m),
                )
                .toList();
          } else {
            machines = (isOperator ? state.allMachines : state.filteredMachines)
                .where(matchesFactory)
                .toList();
          }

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

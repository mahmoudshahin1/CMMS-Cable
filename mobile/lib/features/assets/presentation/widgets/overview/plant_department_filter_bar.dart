import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/scope/department_scope_cubit.dart';
import '../../../../../core/widgets/department_chip_bar.dart';
import '../../../../auth/presentation/cubit/auth_cubit.dart';
import '../../cubit/machine_cubit.dart';
import '../../cubit/machine_state.dart';

/// Department horizontal filter chips locked to user department when scoped.
class PlantDepartmentFilterBar extends StatelessWidget {
  const PlantDepartmentFilterBar({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MachineCubit, MachineState>(
      builder: (context, state) {
        final scope = DepartmentScopeCubit.maybeOf(context);
        final currentUser = context.watch<AuthCubit>().currentUser;
        final userDept = currentUser?.department;
        final hasDeptScope = DepartmentScopeCubit.evalLockedToOwnDept(
          currentUser,
          showOther: scope?.state ?? false,
        );

        final ownedDepts = currentUser?.allDepartments ?? const [];
        final isLockedSingle = hasDeptScope && ownedDepts.length <= 1;
        final selectedDept = (isLockedSingle && userDept != null)
            ? userDept
            : ((state is MachineLoaded) ? state.selectedDepartment : null);

        return DepartmentChipBar(
          selectedDepartment: selectedDept,
          availableDepartments: (hasDeptScope && ownedDepts.isNotEmpty)
              ? ownedDepts
              : null,
          showAllOption: !isLockedSingle,
          onDepartmentSelected: (dept) {
            if (!isLockedSingle) {
              context.read<MachineCubit>().filterByDepartment(dept);
            }
          },
        );
      },
    );
  }
}

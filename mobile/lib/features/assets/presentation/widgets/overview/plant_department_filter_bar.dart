import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/scope/department_scope_cubit.dart';
import '../../../../../core/widgets/department_chip_bar.dart';
import '../../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../domain/enums/department_type.dart';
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

        final ownedCodes = currentUser?.allDepartmentCodes ?? const [];
        final isLockedSingle = hasDeptScope && ownedCodes.length <= 1;
        final selectedCode = (isLockedSingle && currentUser?.effectiveDepartmentCode != null)
            ? currentUser!.effectiveDepartmentCode
            : ((state is MachineLoaded)
                ? (state.selectedDepartmentCode ?? state.selectedDepartment?.code)
                : null);

        return DepartmentChipBar(
          selectedDepartmentCode: selectedCode,
          availableDepartmentCodes: (hasDeptScope && ownedCodes.isNotEmpty)
              ? ownedCodes
              : null,
          showAllOption: !isLockedSingle,
          onDepartmentCodeSelected: (code) {
            if (!isLockedSingle) {
              context.read<MachineCubit>().filterByDepartmentCode(code);
            }
          },
        );
      },
    );
  }
}

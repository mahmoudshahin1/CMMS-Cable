import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/departments/department_catalog.dart';
import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/scope/department_scope_cubit.dart';
import '../../../../auth/domain/enums/user_role.dart';
import '../../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../../auth/presentation/cubit/auth_state.dart';

/// One quiet line above the machines: whose departments are shown, or the
/// technician's speciality.
class PlantDepartmentScopeBanner extends StatelessWidget {
  const PlantDepartmentScopeBanner({super.key});

  Widget _line(BuildContext context, {required IconData icon, required String text}) {
    final colors = CmmsColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.md, AppSpace.sm, AppSpace.md, 0),
      child: Row(children: [
        Icon(icon, color: colors.inkMuted, size: AppIconSize.sm),
        const SizedBox(width: AppSpace.xs),
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption(context, color: colors.inkMuted),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthCubit, AuthState>(
      builder: (context, authState) {
        final scope = DepartmentScopeCubit.maybeOf(context);
        final currentUser =
            authState is Authenticated ? authState.user : null;
        final isTech =
            currentUser?.role == UserRole.maintenanceTech;
        final hasDeptScope = DepartmentScopeCubit.evalLockedToOwnDept(
          currentUser,
          showOther: scope?.state ?? false,
        );

        if (isTech) {
          final isElec = currentUser?.speciality?.toLowerCase() == 'electrical';
          return _line(
            context,
            icon: isElec ? Icons.bolt_rounded : Icons.build_circle_rounded,
            text: context.tr(isElec ? 'tech_banner_elec' : 'tech_banner_mech'),
          );
        }

        if (!hasDeptScope) {
          return const SizedBox.shrink();
        }

        return _line(
          context,
          icon: Icons.factory_outlined,
          text: context.trArgs('dept_machines_scope', {
            'dept': (currentUser?.allDepartmentCodes ?? const <String>[])
                .map((c) => DepartmentCatalog.labelFor(c, isArabic: context.isArabic))
                .join(context.isArabic ? '، ' : ', '),
          }),
        );
      },
    );
  }
}

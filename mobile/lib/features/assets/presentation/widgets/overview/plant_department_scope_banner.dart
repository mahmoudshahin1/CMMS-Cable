import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/scope/department_scope_cubit.dart';
import '../../../../auth/domain/enums/user_role.dart';
import '../../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../../auth/presentation/cubit/auth_state.dart';
import '../../../domain/enums/department_type.dart';

/// Department scope restriction banner or technician speciality badge for plant overview.
class PlantDepartmentScopeBanner extends StatelessWidget {
  const PlantDepartmentScopeBanner({super.key});

  Widget _banner(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String text,
  }) {
    final colors = CmmsColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.md, AppSpace.sm + 4, AppSpace.md, 0),
      child: AppCard(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm + 4,
          vertical: AppSpace.sm + 2,
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: AppRadius.smAll,
              ),
              child: Icon(icon, color: color, size: 18),
            ),
            const SizedBox(width: AppSpace.sm + 2),
            Expanded(
              child: Text(
                text,
                style: AppText.caption(context).copyWith(
                  color: colors.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return BlocBuilder<AuthCubit, AuthState>(
      builder: (context, authState) {
        final scope = DepartmentScopeCubit.maybeOf(context);
        final currentUser =
            authState is Authenticated ? authState.user : null;
        final userDept = currentUser?.department;
        final isTech =
            currentUser?.role == UserRole.maintenanceTech;
        final hasDeptScope = DepartmentScopeCubit.evalLockedToOwnDept(
          currentUser,
          showOther: scope?.state ?? false,
        );

        if (isTech) {
          final isElec = currentUser?.speciality == 'Electrical';
          return _banner(
            context,
            icon: isElec ? Icons.bolt_rounded : Icons.build_circle_rounded,
            color: colors.brand,
            text: context.tr(isElec ? 'tech_banner_elec' : 'tech_banner_mech'),
          );
        }

        if (!hasDeptScope) {
          return const SizedBox.shrink();
        }

        return _banner(
          context,
          icon: Icons.shield_outlined,
          color: colors.info,
          text: context.trArgs('dept_machines_scope', {
            'dept': userDept?.localizedName(context.isArabic) ?? '',
          }),
        );
      },
    );
  }
}

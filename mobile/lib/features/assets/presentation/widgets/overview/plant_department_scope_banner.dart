import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';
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
    required String trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: CCard(
        radius: 16,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            CIconTile(icon: icon, color: color, size: 34),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  color: cTitleColor(context),
                  fontWeight: FontWeight.w800,
                  fontSize: 12.5,
                ),
              ),
            ),
            if (trailing.isNotEmpty)
              Flexible(
                child: Text(
                  trailing,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color, fontSize: 11),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthCubit, AuthState>(
      builder: (context, authState) {
        final currentUser =
            authState is Authenticated ? authState.user : null;
        final userDept = currentUser?.department;
        final isPlantManager =
            currentUser?.role == UserRole.plantManager;
        final isTech =
            currentUser?.role == UserRole.maintenanceTech;
        final isOperator =
            currentUser?.role == UserRole.operator;
        final hasDeptScope =
            (userDept != null && !isPlantManager && !isTech) || isOperator;

        if (isTech) {
          final isElec = currentUser?.speciality == 'Electrical';
          return _banner(
            context,
            icon: isElec ? Icons.bolt_rounded : Icons.build_circle_rounded,
            color: isElec ? CPalette.sky : CPalette.blue,
            text: context.tr(isElec ? 'tech_banner_elec' : 'tech_banner_mech'),
            trailing: currentUser?.email ?? '',
          );
        }

        if (!hasDeptScope) {
          return const SizedBox.shrink();
        }

        return _banner(
          context,
          icon: Icons.shield_outlined,
          color: context.isDarkMode ? AppColors.cyberCyan : CPalette.blue,
          text: context.trArgs('dept_machines_scope', {
            'dept': userDept?.localizedName(context.isArabic) ?? '',
          }),
          trailing: currentUser?.email ?? '',
        );
      },
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../../core/design/cmms_colors.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/scope/department_scope_cubit.dart';
import '../../../../../core/scope/department_scope_toggle.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../../assets/domain/enums/department_type.dart';
import '../../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../../auth/presentation/cubit/auth_state.dart';
import '../../../domain/oee_calculator.dart';

/// Department comparison card: department name with its OEE percentage
/// colored by band (green / blue / orange / red).
class AnalyticsDepartmentComparisonList extends StatelessWidget {
  final Map<DepartmentType, DepartmentKpi> departmentKpis;

  const AnalyticsDepartmentComparisonList({
    super.key,
    required this.departmentKpis,
  });

  static Color colorForOee(double oee) {
    if (oee >= 85.0) return CmmsColors.light.success;
    if (oee >= 75.0) return CmmsColors.light.brand;
    if (oee >= 65.0) return CmmsColors.light.accent;
    return CmmsColors.light.danger;
  }

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthCubit>().state;
    final user = authState is Authenticated ? authState.user : null;
    final scope = DepartmentScopeCubit.maybeOf(context);
    return CCard(
      radius: 24,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CSectionTitle(context.tr('an_dept_compare')),
          const SizedBox(height: 14),
          for (final kpi in departmentKpis.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                kpi.department.localizedName(context.isArabic),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: cTitleColor(context),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (DepartmentScopeCubit.evalOtherDept(
                              user,
                              kpi.department,
                              showOther: scope?.state ?? false,
                            )) ...[
                              const SizedBox(width: 6),
                              const OtherDeptBadge(),
                            ],
                          ],
                        ),
                        Text(
                          context.trArgs('dept_machines_info', {
                            'running': kpi.runningMachines.toString(),
                            'total': kpi.totalMachines.toString(),
                            'km': kpi.productionKm.toStringAsFixed(1),
                          }),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: cMutedColor(context),
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${kpi.oee.toStringAsFixed(0)}%',
                    style: TextStyle(
                      color: colorForOee(kpi.oee),
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

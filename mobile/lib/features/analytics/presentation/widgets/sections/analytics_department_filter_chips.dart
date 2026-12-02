import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../../assets/domain/enums/department_type.dart';
import '../../cubit/analytics_cubit.dart';

/// Horizontal scrollable chips to filter analytics by factory department.
class AnalyticsDepartmentFilterChips extends StatelessWidget {
  final DepartmentType? selectedDept;

  const AnalyticsDepartmentFilterChips({
    super.key,
    required this.selectedDept,
  });

  Widget _chip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: CChip(label: label, selected: isSelected, onTap: onTap),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 42,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _chip(
            label: context.tr('all_depts_filter'),
            isSelected: selectedDept == null,
            onTap: () => context.read<AnalyticsCubit>().selectDepartment(null),
          ),
          ...DepartmentType.values.map((dept) {
            return _chip(
              label: dept.localizedName(context.isArabic),
              isSelected: selectedDept == dept,
              onTap: () => context.read<AnalyticsCubit>().selectDepartment(dept),
            );
          }),
        ],
      ),
    );
  }
}

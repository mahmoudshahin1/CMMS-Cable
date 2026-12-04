import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/design/components/components.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../assets/domain/enums/department_type.dart';
import '../../cubit/analytics_cubit.dart';

/// Department filter control built on [SegmentedTabs].
class AnalyticsDepartmentFilterChips extends StatelessWidget {
  final DepartmentType? selectedDept;

  const AnalyticsDepartmentFilterChips({
    super.key,
    required this.selectedDept,
  });

  @override
  Widget build(BuildContext context) {
    return SegmentedTabs<DepartmentType?>(
      selected: selectedDept,
      scrollable: true,
      onChanged: (dept) =>
          context.read<AnalyticsCubit>().selectDepartment(dept),
      items: [
        SegmentedTabItem<DepartmentType?>(
          value: null,
          label: context.tr('all_depts_filter'),
        ),
        for (final dept in DepartmentType.values)
          SegmentedTabItem<DepartmentType?>(
            value: dept,
            label: dept.localizedName(context.isArabic),
          ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../assets/domain/enums/department_type.dart';
import '../../cubit/analytics_cubit.dart';

/// Horizontally scrollable choice-chip row for filtering analytics by factory
/// department (8+ options, full labels without truncation, "All" first).
class AnalyticsDepartmentFilterChips extends StatelessWidget {
  final DepartmentType? selectedDept;

  const AnalyticsDepartmentFilterChips({
    super.key,
    required this.selectedDept,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    Widget buildChip({
      required String label,
      required bool selected,
      required VoidCallback onTap,
    }) {
      return Semantics(
        button: true,
        selected: selected,
        label: label,
        child: ChoiceChip(
          label: Text(
            label,
            style: AppText.label(context).copyWith(
              color: selected ? colors.onBrand : colors.ink,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
          selected: selected,
          showCheckmark: false,
          onSelected: (_) => onTap(),
          backgroundColor: colors.surface,
          selectedColor: colors.brand,
          side: BorderSide(
            color: selected
                ? colors.brand
                : (isDark ? colors.border : colors.border),
          ),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.pillAll),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.sm + 4,
            vertical: AppSpace.xs + 2,
          ),
          materialTapTargetSize: MaterialTapTargetSize.padded,
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          buildChip(
            label: context.tr('all_depts_filter'),
            selected: selectedDept == null,
            onTap: () => context.read<AnalyticsCubit>().selectDepartment(null),
          ),
          for (final dept in DepartmentType.values) ...[
            const SizedBox(width: AppSpace.xs + 2),
            buildChip(
              label: dept.localizedName(context.isArabic),
              selected: selectedDept == dept,
              onTap: () =>
                  context.read<AnalyticsCubit>().selectDepartment(dept),
            ),
          ],
        ],
      ),
    );
  }
}

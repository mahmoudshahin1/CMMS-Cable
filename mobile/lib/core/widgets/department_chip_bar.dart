import 'package:flutter/material.dart';

import '../../features/assets/domain/enums/department_type.dart';
import '../design/app_typography.dart';
import '../design/cmms_colors.dart';
import '../design/tokens.dart';
import '../localization/app_strings.dart';

/// Scrollable department filter chip bar with full department labels.
class DepartmentChipBar extends StatelessWidget {
  final DepartmentType? selectedDepartment;
  final ValueChanged<DepartmentType?> onDepartmentSelected;
  final List<DepartmentType>? availableDepartments;
  final bool showAllOption;

  const DepartmentChipBar({
    super.key,
    required this.selectedDepartment,
    required this.onDepartmentSelected,
    this.availableDepartments,
    this.showAllOption = true,
  });

  @override
  Widget build(BuildContext context) {
    final depts = availableDepartments ?? DepartmentType.values;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.xs,
      ),
      child: Row(
        children: [
          if (showAllOption)
            _chip(
              context,
              label: context.tr('pf_all'),
              isSelected: selectedDepartment == null,
              onTap: () => onDepartmentSelected(null),
            ),
          ...depts.map((dept) {
            final isSingleScope = !showAllOption && depts.length == 1;
            return _chip(
              context,
              label: dept.localizedName(context.isArabic),
              isSelected: selectedDepartment == dept || isSingleScope,
              onTap: () => onDepartmentSelected(dept),
            );
          }),
        ],
      ),
    );
  }

  Widget _chip(
    BuildContext context, {
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final colors = CmmsColors.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: AppSpace.sm),
      child: ChoiceChip(
        label: Text(label),
        selected: isSelected,
        onSelected: (_) => onTap(),
        selectedColor: colors.brand.withValues(alpha: 0.14),
        backgroundColor: colors.surface,
        side: BorderSide(color: isSelected ? colors.brand : colors.border),
        labelStyle: AppText.label(context).copyWith(
          color: isSelected ? colors.brand : colors.ink,
        ),
        showCheckmark: false,
      ),
    );
  }
}

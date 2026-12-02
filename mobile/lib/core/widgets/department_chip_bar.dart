import 'package:flutter/material.dart';
import '../../features/assets/domain/enums/department_type.dart';
import '../localization/app_strings.dart';
import 'c_kit.dart';

/// Concept C department filter row: pill chips, selected = navy.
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

    return SizedBox(
      height: 54,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        children: [
          if (showAllOption)
            _chip(
              label: context.tr('pf_all'),
              isSelected: selectedDepartment == null,
              onTap: () => onDepartmentSelected(null),
            ),
          ...depts.map((dept) {
            final isSingleScope = !showAllOption && depts.length == 1;
            return _chip(
              label: dept.localizedName(context.isArabic),
              isSelected: selectedDepartment == dept || isSingleScope,
              onTap: () => onDepartmentSelected(dept),
            );
          }),
        ],
      ),
    );
  }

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
}

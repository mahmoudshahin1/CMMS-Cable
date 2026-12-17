import 'package:flutter/material.dart';

import '../../features/assets/domain/enums/department_type.dart';
import '../departments/department_catalog.dart';
import '../design/app_typography.dart';
import '../design/cmms_colors.dart';
import '../design/tokens.dart';
import '../localization/app_strings.dart';

/// Scrollable department filter chip bar backed by [DepartmentCatalog].
///
/// Supports both dynamic department codes ([onDepartmentCodeSelected]) and
/// legacy [DepartmentType] callbacks ([onDepartmentSelected]).
class DepartmentChipBar extends StatelessWidget {
  final DepartmentType? selectedDepartment;
  final ValueChanged<DepartmentType?>? onDepartmentSelected;
  final List<DepartmentType>? availableDepartments;
  final String? selectedDepartmentCode;
  final ValueChanged<String?>? onDepartmentCodeSelected;
  final List<String>? availableDepartmentCodes;
  final String? factoryCode;
  final bool showAllOption;

  const DepartmentChipBar({
    super.key,
    this.selectedDepartment,
    this.onDepartmentSelected,
    this.availableDepartments,
    this.selectedDepartmentCode,
    this.onDepartmentCodeSelected,
    this.availableDepartmentCodes,
    this.factoryCode,
    this.showAllOption = true,
  });

  @override
  Widget build(BuildContext context) {
    final listenable = DepartmentCatalog.listenable();
    if (listenable != null) {
      return ValueListenableBuilder(
        valueListenable: listenable,
        builder: (context, _, __) => _buildContent(context),
      );
    }
    return _buildContent(context);
  }

  Widget _buildContent(BuildContext context) {
    final isArabic = context.isArabic;
    final dynamicCatalog = DepartmentCatalog.getAllForFactory(factoryCode);

    // Build ordered list of (code, localizedLabel) pairs.
    final List<({String code, String label})> items;
    if (availableDepartmentCodes != null) {
      items = availableDepartmentCodes!
          .map(
            (c) => (
              code: c,
              label: DepartmentCatalog.labelFor(c, isArabic: isArabic),
            ),
          )
          .toList();
    } else if (availableDepartments != null) {
      items = availableDepartments!
          .map(
            (d) => (
              code: d.code,
              label: DepartmentCatalog.labelFor(d.code, isArabic: isArabic),
            ),
          )
          .toList();
    } else {
      items = dynamicCatalog
          .map((d) => (code: d.code, label: d.localizedName(isArabic)))
          .toList();
    }

    final activeCode =
        (selectedDepartmentCode ?? selectedDepartment?.code)?.toLowerCase();

    void selectCode(String? code) {
      if (onDepartmentCodeSelected != null) {
        onDepartmentCodeSelected!(code);
      } else if (onDepartmentSelected != null) {
        onDepartmentSelected!(DepartmentTypeExtension.fromString(code));
      }
    }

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
              isSelected: activeCode == null || activeCode.isEmpty,
              onTap: () => selectCode(null),
            ),
          ...items.map((item) {
            final isSingleScope = !showAllOption && items.length == 1;
            return _chip(
              context,
              label: item.label,
              isSelected:
                  activeCode == item.code.toLowerCase() || isSingleScope,
              onTap: () => selectCode(item.code),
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

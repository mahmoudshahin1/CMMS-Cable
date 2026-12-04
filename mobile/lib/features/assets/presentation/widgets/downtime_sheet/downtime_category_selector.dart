import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../downtime/domain/enums/downtime_category.dart';
import 'downtime_choice_pill.dart';

/// Choice chips for selecting downtime category.
class DowntimeCategorySelector extends StatelessWidget {
  final DowntimeCategory selectedCategory;
  final ValueChanged<DowntimeCategory> onCategorySelected;

  const DowntimeCategorySelector({
    super.key,
    required this.selectedCategory,
    required this.onCategorySelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr('ds_category'),
          style: AppText.label(context).copyWith(color: colors.ink),
        ),
        const SizedBox(height: AppSpace.sm),
        Wrap(
          spacing: AppSpace.sm,
          runSpacing: AppSpace.sm,
          children: DowntimeCategory.values.map((cat) {
            return DowntimeChoicePill(
              label: cat.localizedName(context.isArabic),
              selected: selectedCategory == cat,
              onTap: () => onCategorySelected(cat),
            );
          }).toList(),
        ),
      ],
    );
  }
}

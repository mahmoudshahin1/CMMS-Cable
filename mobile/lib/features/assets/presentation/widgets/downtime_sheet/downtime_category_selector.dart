import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../../downtime/domain/enums/downtime_category.dart';
import 'downtime_choice_pill.dart';

/// Choice pills for selecting downtime category (selected = gradient).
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr('ds_category'),
          style: TextStyle(
            color: cTitleColor(context),
            fontSize: 14,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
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

import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';

/// Quick fault presets chips for cable plant common breakdowns.
/// Rendered without its own card (grouped with the type / priority card).
class CreateRequestQuickPresetsSection extends StatelessWidget {
  final List<String> quickFaults;
  final ValueChanged<String> onFaultSelected;

  const CreateRequestQuickPresetsSection({
    super.key,
    required this.quickFaults,
    required this.onFaultSelected,
  });

  @override
  Widget build(BuildContext context) {
    final fg = context.isDarkMode ? Colors.white : CPalette.navy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr('cwo_quick_presets'),
          style: TextStyle(
            color: cMutedColor(context),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: quickFaults.map((fault) {
            return Material(
              color: context.isDarkMode
                  ? AppColors.darkNavy
                  : const Color(0xFFEDF3FC),
              borderRadius: BorderRadius.circular(30),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onFaultSelected(fault),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  child: Text(
                    fault,
                    style: TextStyle(
                      color: fg,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ],
    );
  }
}

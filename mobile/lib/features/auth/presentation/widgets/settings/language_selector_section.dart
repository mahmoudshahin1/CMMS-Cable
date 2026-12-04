import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/localization/locale_cubit.dart';

/// Language selector using [SegmentedTabs] (Arabic / English).
class LanguageSelectorSection extends StatelessWidget {
  const LanguageSelectorSection({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);

    return BlocBuilder<LocaleCubit, Locale>(
      builder: (context, locale) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.language_rounded,
                  size: AppIconSize.md,
                  color: colors.brand,
                ),
                const SizedBox(width: AppSpace.sm),
                Text(
                  context.tr('c_settings_language'),
                  style: AppText.heading(context).copyWith(color: colors.ink),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.sm + 4),
            SegmentedTabs<String>(
              key: const Key('settings_language_selector'),
              selected: locale.languageCode,
              scrollable: false,
              onChanged: (code) =>
                  context.read<LocaleCubit>().setLocale(Locale(code)),
              items: const [
                SegmentedTabItem(value: 'ar', label: 'العربية'),
                SegmentedTabItem(value: 'en', label: 'English'),
              ],
            ),
          ],
        );
      },
    );
  }
}

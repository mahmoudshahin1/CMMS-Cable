import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/theme_cubit.dart';
import '../../../../../core/theme/theme_state.dart';

/// Appearance section: 3-way segmented selector for System / Light / Dark.
class ThemeAppearanceSection extends StatelessWidget {
  const ThemeAppearanceSection({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;

    return BlocBuilder<ThemeCubit, ThemeState>(
      builder: (context, themeState) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.brightness_6_outlined,
                  size: AppIconSize.md,
                  color: colors.brand,
                ),
                const SizedBox(width: AppSpace.sm),
                Text(
                  context.tr('c_settings_appearance'),
                  style: AppText.heading(context).copyWith(color: colors.ink),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.sm + 4),
            SegmentedTabs<ThemeMode>(
              key: const Key('settings_theme_selector'),
              selected: themeState.themeMode,
              scrollable: false,
              onChanged: (mode) => context.read<ThemeCubit>().setThemeMode(mode),
              items: [
                SegmentedTabItem(
                  key: const Key('settings_theme_system'),
                  value: ThemeMode.system,
                  label: isAr ? 'النظام' : 'System',
                  icon: Icons.brightness_auto_rounded,
                ),
                SegmentedTabItem(
                  key: const Key('settings_theme_light'),
                  value: ThemeMode.light,
                  label: isAr ? 'فاتح' : 'Light',
                  icon: Icons.light_mode_rounded,
                ),
                SegmentedTabItem(
                  key: const Key('settings_theme_dark'),
                  value: ThemeMode.dark,
                  label: isAr ? 'داكن' : 'Dark',
                  icon: Icons.dark_mode_rounded,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

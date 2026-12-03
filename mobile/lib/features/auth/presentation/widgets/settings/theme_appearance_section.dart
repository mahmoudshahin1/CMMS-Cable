import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/theme/theme_cubit.dart';
import '../../../../../core/theme/theme_state.dart';
import 'settings_row.dart';

/// Appearance row: dark / light mode switch.
class ThemeAppearanceSection extends StatelessWidget {
  const ThemeAppearanceSection({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ThemeCubit, ThemeState>(
      builder: (context, themeState) {
        final isDark = themeState.isDark;
        return SettingsRow(
          icon: isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
          title: context.tr('c_settings_appearance'),
          subtitle: context.tr(isDark ? 'dark_mode' : 'light_mode'),
          onTap: () => context
              .read<ThemeCubit>()
              .setThemeMode(isDark ? ThemeMode.light : ThemeMode.dark),
          trailing: Switch(
            value: isDark,
            activeTrackColor: CPalette.blue,
            activeThumbColor: Colors.white,
            inactiveTrackColor: const Color(0xFFD5DEEC),
            inactiveThumbColor: Colors.white,
            onChanged: (value) => context
                .read<ThemeCubit>()
                .setThemeMode(value ? ThemeMode.dark : ThemeMode.light),
          ),
        );
      },
    );
  }
}

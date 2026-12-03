import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/accent_palette.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/theme_cubit.dart';
import '../../../../../core/theme/theme_state.dart';
import 'settings_row.dart';

/// Accent color row: a wrap of gradient swatches (one per palette).
class AccentPaletteSection extends StatelessWidget {
  const AccentPaletteSection({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ThemeCubit, ThemeState>(
      builder: (context, themeState) {
        final currentPalette = themeState.accentPalette;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SettingsRow(
              icon: Icons.color_lens_rounded,
              title: context.tr('c_settings_accent'),
              subtitle: context.isArabic
                  ? currentPalette.nameAr
                  : currentPalette.nameEn,
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 10),
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final palette in AppPalettes.allPalettes)
                    _Swatch(
                      palette: palette,
                      selected: currentPalette.id == palette.id,
                      label: context.isArabic ? palette.nameAr : palette.nameEn,
                      onTap: () =>
                          context.read<ThemeCubit>().setAccentPalette(palette),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Swatch extends StatelessWidget {
  final AccentPalette palette;
  final bool selected;
  final String label;
  final VoidCallback onTap;

  const _Swatch({
    required this.palette,
    required this.selected,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ring = context.isDarkMode ? Colors.white : palette.primary;
    return Tooltip(
      message: label,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 38,
          height: 38,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? ring : Colors.transparent,
              width: 2,
            ),
          ),
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [palette.primary, palette.secondary],
              ),
            ),
            child: selected
                ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                : null,
          ),
        ),
      ),
    );
  }
}

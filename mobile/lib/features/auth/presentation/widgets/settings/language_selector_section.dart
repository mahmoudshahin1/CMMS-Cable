import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/localization/locale_cubit.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';
import 'settings_row.dart';

/// Language row: Arabic / English pill selector.
class LanguageSelectorSection extends StatelessWidget {
  const LanguageSelectorSection({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LocaleCubit, Locale>(
      builder: (context, locale) {
        final isArabic = locale.languageCode == 'ar';
        return SettingsRow(
          icon: Icons.language_rounded,
          title: context.tr('c_settings_language'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _LangPill(
                label: 'العربية',
                selected: isArabic,
                onTap: () =>
                    context.read<LocaleCubit>().setLocale(const Locale('ar')),
              ),
              const SizedBox(width: 6),
              _LangPill(
                label: 'English',
                selected: !isArabic,
                onTap: () =>
                    context.read<LocaleCubit>().setLocale(const Locale('en')),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _LangPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _LangPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    final bg = selected
        ? (dark ? CPalette.blue : CPalette.navy)
        : cFieldColor(context);
    final fg = selected
        ? Colors.white
        : (dark ? AppColors.textSecondary : CPalette.textMuted);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}

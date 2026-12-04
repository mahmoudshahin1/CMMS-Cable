import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/gallery_screen.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/onboarding/app_tour.dart';
import '../cubit/auth_cubit.dart';
import '../cubit/auth_state.dart';
import '../widgets/settings/language_selector_section.dart';
import '../widgets/settings/settings_logout_card.dart';
import '../widgets/settings/settings_row.dart';
import '../widgets/settings/system_info_card.dart';
import '../widgets/settings/theme_appearance_section.dart';
import '../widgets/settings/user_permissions_card.dart';
import '../widgets/settings/user_profile_card.dart';

/// Settings screen using a compact header (per design direction), profile card,
/// System / Light / Dark theme selector, language selector, permissions,
/// about card, and destructive sign-out button.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);

    return BlocListener<AuthCubit, AuthState>(
      listenWhen: (previous, current) => current is! Authenticated,
      listener: (context, state) {
        appNavigatorKey.currentState?.popUntil((route) => route.isFirst);
      },
      child: BlocBuilder<AuthCubit, AuthState>(
        builder: (context, authState) {
          final currentUser =
              authState is Authenticated ? authState.user : null;

          return Scaffold(
            backgroundColor: colors.bg,
            body: Column(
              children: [
                ScreenHeader.compact(
                  title: context.tr('c_settings_title'),
                  leading: IconButton(
                    icon: Icon(Icons.arrow_back_rounded, color: colors.ink),
                    tooltip:
                        MaterialLocalizations.of(context).backButtonTooltip,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(AppSpace.md),
                    children: [
                      if (currentUser != null) ...[
                        UserProfileCard(user: currentUser),
                        const SizedBox(height: AppSpace.md),
                      ],
                      const _PreferencesCard(),
                      const SizedBox(height: AppSpace.md),
                      if (currentUser != null) ...[
                        UserPermissionsCard(user: currentUser),
                        const SizedBox(height: AppSpace.md),
                      ],
                      const SystemInfoCard(),
                      const SizedBox(height: AppSpace.md),
                      const SettingsLogoutCard(),
                      const SizedBox(height: AppSpace.lg),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PreferencesCard extends StatelessWidget {
  const _PreferencesCard();

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthCubit>().state;
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ThemeAppearanceSection(),
          const SizedBox(height: AppSpace.md),
          const SettingsDivider(),
          const SizedBox(height: AppSpace.md),
          const LanguageSelectorSection(),
          if (authState is Authenticated) ...[
            const SizedBox(height: AppSpace.sm),
            const SettingsDivider(),
            SettingsRow(
              icon: Icons.tour_rounded,
              title: context.tr('tour_replay'),
              subtitle: context.tr('tour_replay_sub'),
              onTap: () => AppTour.show(context, authState.user.role),
            ),
          ],
          if (kDebugMode) ...[
            const SettingsDivider(),
            SettingsRow(
              icon: Icons.palette_outlined,
              title: 'Design Gallery (Debug)',
              subtitle: 'Tokens, typography & components',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const DesignGalleryScreen()),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

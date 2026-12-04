import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app.dart';
import '../../../../core/design/gallery_screen.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/onboarding/app_tour.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/widgets/c_brand_header.dart';
import '../../../../core/widgets/c_kit.dart';
import '../cubit/auth_cubit.dart';
import '../cubit/auth_state.dart';
import '../widgets/home/home_kit.dart';
import '../widgets/settings/language_selector_section.dart';
import '../widgets/settings/settings_logout_card.dart';
import '../widgets/settings/settings_row.dart';
import '../widgets/settings/system_info_card.dart';
import '../widgets/settings/theme_appearance_section.dart';
import '../widgets/settings/user_permissions_card.dart';
import '../widgets/settings/user_profile_card.dart';

/// Settings screen: gradient profile header, permissions card, a card with the
/// appearance / language / accent rows, a version card and a red sign-out card.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;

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
            backgroundColor:
                context.isDarkMode ? AppColors.darkNavy : CPalette.bg,
            body: ListView(
              padding: EdgeInsets.zero,
              children: [
                CBrandHeader(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    8,
                    topInset + 6,
                    18,
                    currentUser != null ? 58 : 36,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(
                              Icons.arrow_back_rounded,
                              color: Colors.white,
                            ),
                            tooltip: MaterialLocalizations.of(context)
                                .backButtonTooltip,
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                          Expanded(
                            child: Text(
                              context.tr('c_settings_title'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (currentUser != null)
                        Padding(
                          padding: const EdgeInsetsDirectional.only(
                            start: 10,
                            top: 12,
                          ),
                          child: UserProfileCard(user: currentUser),
                        ),
                    ],
                  ),
                ),
                COverlap(
                  amount: currentUser != null ? 30 : 0,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (currentUser != null) ...[
                          UserPermissionsCard(user: currentUser),
                          const SizedBox(height: 14),
                        ],
                        const _SettingsRowsCard(),
                        const SizedBox(height: 14),
                        const SystemInfoCard(),
                        const SizedBox(height: 14),
                        const SettingsLogoutCard(),
                        const SizedBox(height: 10),
                      ],
                    ),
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

/// Appearance / language / accent rows grouped in one white card.
class _SettingsRowsCard extends StatelessWidget {
  const _SettingsRowsCard();

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthCubit>().state;
    return CCard(
      radius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ThemeAppearanceSection(),
          const SettingsDivider(),
          const LanguageSelectorSection(),
          if (authState is Authenticated) ...[
            const SettingsDivider(),
            SettingsRow(
              icon: Icons.tour_rounded,
              title: context.tr('tour_replay'),
              subtitle: context.tr('tour_replay_sub'),
              onTap: () =>
                  AppTour.show(context, authState.user.role),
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

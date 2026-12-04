import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/locale_cubit.dart';
import '../../../../core/theme/theme_cubit.dart';
import '../cubit/auth_cubit.dart';
import '../widgets/login/login_form_card.dart';
import '../widgets/login/login_header_logo.dart';
import '../widgets/login/login_help_links.dart';
import '../widgets/login/login_top_bar.dart';

/// Industrial authentication screen for Cable Ops CMMS.
///
/// Uses a hero brand header (workflow entry point), a single [AppCard] form
/// with inline field validation + error banner, contact-admin sheet link, and
/// an offline/plant status footer strip.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _hasAttemptedSubmit = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _onSignIn() {
    if (!_hasAttemptedSubmit) {
      setState(() => _hasAttemptedSubmit = true);
    }
    final rawEmail = _emailController.text.trim();
    if (rawEmail.isEmpty) {
      _formKey.currentState?.validate();
      return;
    }
    if (!rawEmail.contains('@') && !rawEmail.contains(' ')) {
      _emailController.text = '$rawEmail@cable.com';
    }
    if (_formKey.currentState?.validate() ?? false) {
      final email = _emailController.text.trim();
      final password = _passwordController.text;
      context.read<AuthCubit>().signIn(email: email, password: password);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = context.isArabic;
    final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;
    const maxContentWidth = 480.0;

    return Scaffold(
      backgroundColor: colors.bg,
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  ScreenHeader.hero(
                    title: context.tr('c_login_headline'),
                    subtitle: context.tr('c_login_tagline'),
                    bottom: Padding(
                      padding: const EdgeInsets.only(top: AppSpace.xs),
                      child: Row(
                        children: [
                          LoginHeaderLogo(isDark: isDark),
                          const Spacer(),
                          LoginTopBar(
                            isDark: isDark,
                            isArabic: isArabic,
                            onToggleLanguage: () =>
                                context.read<LocaleCubit>().toggleLanguage(),
                            onToggleTheme: () =>
                                context.read<ThemeCubit>().toggleTheme(),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: maxContentWidth,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpace.md),
                        child: Column(
                          children: [
                            LoginFormCard(
                              isDark: isDark,
                              formKey: _formKey,
                              emailController: _emailController,
                              passwordController: _passwordController,
                              autovalidate: _hasAttemptedSubmit,
                              onSignIn: _onSignIn,
                            ),
                            const SizedBox(height: AppSpace.md),
                            const LoginHelpLinks(),
                            const SizedBox(height: AppSpace.md),
                            Text(
                              context.tr('login_footer'),
                              textAlign: TextAlign.center,
                              style: AppText.caption(context).copyWith(
                                color: colors.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (!keyboardOpen) const LoginInfoStrip(),
        ],
      ),
    );
  }
}

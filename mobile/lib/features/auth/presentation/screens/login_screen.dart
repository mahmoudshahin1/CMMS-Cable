import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/locale_cubit.dart';
import '../../../../core/theme/theme_cubit.dart';
import '../cubit/auth_cubit.dart';
import '../widgets/login/login_brand_header.dart';
import '../widgets/login/login_form_card.dart';
import '../widgets/login/login_help_links.dart';

/// Industrial authentication screen for Cable Ops CMMS.
///
/// Shares the Energya navy/brand identity with the web login: diagonal-cut
/// brand header + overlapping surface form sheet in portrait, and a 40%/60%
/// side-by-side split in landscape.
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
      final isNumericCode = RegExp(r'^\d+$').hasMatch(rawEmail);
      _emailController.text = isNumericCode
          ? '$rawEmail@energya.local'
          : '$rawEmail@cable.com';
    }
    if (_formKey.currentState?.validate() ?? false) {
      final email = _emailController.text.trim();
      final password = _passwordController.text;
      context.read<AuthCubit>().signIn(email: email, password: password);
    }
  }

  Widget _buildFormSheet(
    BuildContext context, {
    required CmmsColors colors,
    required bool isDark,
    required bool compact,
    required bool isLandscape,
  }) {
    final mq = MediaQuery.of(context);
    final bottomInset = mq.viewInsets.bottom > 0 ? 0.0 : mq.viewPadding.bottom;
    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!compact) ...[
          Text(
            context.tr('c_login_eyebrow'),
            textAlign: TextAlign.center,
            style: AppText.caption(context).copyWith(
              color: colors.accent,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(height: AppSpace.xxs),
        ],
        Text(
          context.tr('c_login_form_heading'),
          textAlign: TextAlign.center,
          style: (compact ? AppText.heading(context) : AppText.title(context))
              .copyWith(color: colors.ink),
        ),
        if (!compact) ...[
          const SizedBox(height: AppSpace.xxs),
          Text(
            context.tr('c_login_tagline'),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption(context).copyWith(color: colors.inkMuted),
          ),
        ],
        SizedBox(height: compact ? AppSpace.sm : AppSpace.md),
        LoginFormCard(
          isDark: isDark,
          formKey: _formKey,
          emailController: _emailController,
          passwordController: _passwordController,
          autovalidate: _hasAttemptedSubmit,
          onSignIn: _onSignIn,
        ),
        SizedBox(height: compact ? AppSpace.xs : AppSpace.md),
        const LoginHelpLinks(),
      ],
    );
    final footer = Text(
      context.tr('c_login_footer_brand'),
      textAlign: TextAlign.center,
      style: AppText.caption(context).copyWith(color: colors.inkMuted),
    );

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: isLandscape
            ? BorderRadius.zero
            : const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSpace.lg,
        compact ? AppSpace.md : (isLandscape ? AppSpace.lg : AppSpace.xl),
        AppSpace.lg,
        AppSpace.lg + (isLandscape ? 0 : bottomInset),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              form,
              if (!compact) ...[const SizedBox(height: AppSpace.md), footer],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = context.isArabic;
    final mq = MediaQuery.of(context);
    final size = mq.size;
    final isLandscape = size.width > size.height && size.width >= 600;
    final availableHeight = size.height - mq.viewInsets.bottom;
    final compact = availableHeight < 460;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: colors.surface,
        body: isLandscape
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: size.width * 0.40,
                    child: LoginBrandHeader(
                      isDark: isDark,
                      isArabic: isArabic,
                      isLandscape: true,
                      compact: false,
                      onToggleLanguage: () =>
                          context.read<LocaleCubit>().toggleLanguage(),
                      onToggleTheme: () =>
                          context.read<ThemeCubit>().toggleTheme(),
                    ),
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight,
                          ),
                          child: Center(
                            child: _buildFormSheet(
                              context,
                              colors: colors,
                              isDark: isDark,
                              compact: false,
                              isLandscape: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              )
            : CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  // Header on top, the form sheet takes ALL the remaining height
                  // (scrolls only when the keyboard / a small screen needs it).
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // The hero takes whatever height the form does not need.
                        Expanded(
                          child: LoginBrandHeader(
                            isDark: isDark,
                            isArabic: isArabic,
                            isLandscape: false,
                            compact: compact,
                            expand: true,
                            onToggleLanguage: () =>
                                context.read<LocaleCubit>().toggleLanguage(),
                            onToggleTheme: () =>
                                context.read<ThemeCubit>().toggleTheme(),
                          ),
                        ),
                        Transform.translate(
                          offset: Offset(0, compact ? -12 : -24),
                          child: _buildFormSheet(
                            context,
                            colors: colors,
                            isDark: isDark,
                            compact: compact,
                            isLandscape: false,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

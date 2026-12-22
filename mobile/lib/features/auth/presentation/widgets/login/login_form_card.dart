import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:orning_and_evening_remembrances/core/design/app_typography.dart';
import 'package:orning_and_evening_remembrances/core/design/cmms_colors.dart';
import 'package:orning_and_evening_remembrances/core/design/components/components.dart';
import 'package:orning_and_evening_remembrances/core/design/tokens.dart';
import 'package:orning_and_evening_remembrances/core/errors/login_error_text.dart';
import 'package:orning_and_evening_remembrances/core/localization/app_strings.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_state.dart';

/// Single [AppCard] holding the inline error banner, email & password fields
/// with inline validation, and primary sign-in button.
class LoginFormCard extends StatefulWidget {
  final bool isDark;
  final GlobalKey<FormState> formKey;
  final TextEditingController emailController;
  final TextEditingController passwordController;
  final bool autovalidate;
  final VoidCallback onSignIn;

  const LoginFormCard({
    super.key,
    required this.isDark,
    required this.formKey,
    required this.emailController,
    required this.passwordController,
    this.autovalidate = false,
    required this.onSignIn,
  });

  @override
  State<LoginFormCard> createState() => _LoginFormCardState();
}

class _LoginFormCardState extends State<LoginFormCard> {
  bool _obscurePassword = true;

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fieldTextStyle = AppText.body(context).copyWith(
      color: colors.ink,
      fontWeight: FontWeight.w500,
    );

    return Form(
      key: widget.formKey,
      autovalidateMode: widget.autovalidate
          ? AutovalidateMode.onUserInteraction
          : AutovalidateMode.disabled,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
            // Inline authentication error banner
            BlocBuilder<AuthCubit, AuthState>(
              builder: (context, state) {
                if (state is! AuthError) return const SizedBox.shrink();
                return Semantics(
                  liveRegion: true,
                  child: Container(
                    key: const Key('login_error_banner'),
                    margin: const EdgeInsets.only(bottom: AppSpace.md),
                    padding: const EdgeInsets.all(AppSpace.sm + 4),
                    decoration: BoxDecoration(
                      color: colors.danger.withValues(alpha: isDark ? 0.18 : 0.08),
                      borderRadius: AppRadius.mdAll,
                      border: Border.all(
                        color: colors.danger.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          color: colors.danger,
                          size: AppIconSize.md,
                        ),
                        const SizedBox(width: AppSpace.sm),
                        Expanded(
                          child: Text(
                            loginErrorText(state.message, context.isArabic),
                            style: AppText.label(context).copyWith(
                              color: colors.danger,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),

            // Email field
            TextFormField(
              key: const Key('login_email_field'),
              controller: widget.emailController,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.next,
              textDirection: TextDirection.ltr,
              style: fieldTextStyle,
              decoration: InputDecoration(
                labelText: context.tr('login_email_label'),
                prefixIcon: Icon(
                  Icons.person_outline_rounded,
                  color: colors.inkMuted,
                ),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return context.tr('login_email_required');
                }
                final trimmed = value.trim();
                if (trimmed.contains(' ') || (trimmed.contains('@') && !trimmed.contains('.'))) {
                  return context.tr('login_email_invalid');
                }
                return null;
              },
            ),
            const SizedBox(height: AppSpace.md),

            // Password field
            TextFormField(
              key: const Key('login_password_field'),
              controller: widget.passwordController,
              obscureText: _obscurePassword,
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: const [AutofillHints.password],
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => widget.onSignIn(),
              style: fieldTextStyle,
              decoration: InputDecoration(
                labelText: context.tr('login_password_label'),
                prefixIcon: Icon(
                  Icons.shield_outlined,
                  color: colors.inkMuted,
                ),
                suffixIcon: IconButton(
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    color: colors.inkMuted,
                    size: AppIconSize.md,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return context.tr('login_password_required');
                }
                if (value.length < 4) {
                  return context.tr('login_password_too_short');
                }
                return null;
              },
            ),
            const SizedBox(height: AppSpace.lg),

            // Primary sign-in CTA
            BlocBuilder<AuthCubit, AuthState>(
              builder: (context, state) {
                final isLoading = state is AuthLoading;
                return AppButton.primary(
                  key: const Key('login_submit_btn'),
                  label: context.tr('login_btn'),
                  icon: context.isArabic
                      ? Icons.arrow_back_rounded
                      : Icons.arrow_forward_rounded,
                  loading: isLoading,
                  expanded: true,
                  large: true,
                  onPressed: isLoading ? null : widget.onSignIn,
                );
              },
            ),
          ],
        ),
    );
  }
}

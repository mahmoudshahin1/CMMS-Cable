import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:orning_and_evening_remembrances/core/theme/app_colors.dart';
import 'package:orning_and_evening_remembrances/core/localization/app_strings.dart';
import 'package:orning_and_evening_remembrances/core/widgets/c_kit.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/cubit/auth_state.dart';
import 'login_form_fields.dart';

/// White form card (soft blue shadow) holding the email / password inputs and
/// the gradient sign-in button. Overlaps the gradient header above it.
class LoginFormCard extends StatefulWidget {
  final bool isDark;
  final GlobalKey<FormState> formKey;
  final TextEditingController emailController;
  final TextEditingController passwordController;
  final VoidCallback onSignIn;

  const LoginFormCard({
    super.key,
    required this.isDark,
    required this.formKey,
    required this.emailController,
    required this.passwordController,
    required this.onSignIn,
  });

  @override
  State<LoginFormCard> createState() => _LoginFormCardState();
}

class _LoginFormCardState extends State<LoginFormCard> {
  bool _obscurePassword = true;

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;
    final textStyle = TextStyle(
      color: cTitleColor(context),
      fontSize: 15,
      fontWeight: FontWeight.w600,
    );

    return CCard(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
      child: Form(
        key: widget.formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Error banner
            BlocBuilder<AuthCubit, AuthState>(
              builder: (context, state) {
                if (state is AuthError) {
                  return Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color:
                          AppColors.downMaintenanceRed.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          color: AppColors.downMaintenanceRed,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            state.message,
                            style: TextStyle(
                              color: isDark
                                  ? Colors.white
                                  : AppColors.downMaintenanceRed,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }
                return const SizedBox.shrink();
              },
            ),

            // Email field
            TextFormField(
              controller: widget.emailController,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              style: textStyle,
              decoration: LoginFormInputDecoration.build(
                context,
                label: context.tr('login_email_label'),
                prefixIcon: Icons.person_outline_rounded,
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return context.tr('login_email_required');
                }
                final trimmed = value.trim();
                if (!trimmed.contains('@') || !trimmed.contains('.')) {
                  return context.tr('login_email_invalid');
                }
                return null;
              },
            ),
            const SizedBox(height: 14),

            // Password field
            TextFormField(
              controller: widget.passwordController,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => widget.onSignIn(),
              style: textStyle,
              decoration: LoginFormInputDecoration.build(
                context,
                label: context.tr('login_password_label'),
                prefixIcon: Icons.shield_outlined,
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    color: cMutedColor(context),
                    size: 20,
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
            const SizedBox(height: 20),

            // Login button
            BlocBuilder<AuthCubit, AuthState>(
              builder: (context, state) {
                final isLoading = state is AuthLoading;
                return CGradientButton(
                  label: context.tr('login_btn'),
                  icon: context.isArabic
                      ? Icons.arrow_back_rounded
                      : Icons.arrow_forward_rounded,
                  loading: isLoading,
                  onPressed: isLoading ? null : widget.onSignIn,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

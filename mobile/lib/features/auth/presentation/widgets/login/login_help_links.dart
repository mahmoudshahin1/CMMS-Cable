import 'package:flutter/material.dart';

import 'package:orning_and_evening_remembrances/core/design/app_typography.dart';
import 'package:orning_and_evening_remembrances/core/design/cmms_colors.dart';
import 'package:orning_and_evening_remembrances/core/design/tokens.dart';
import 'package:orning_and_evening_remembrances/core/localization/app_strings.dart';
import 'package:orning_and_evening_remembrances/features/support/presentation/widgets/contact_admin_sheet.dart';

/// "Forgot password?" and "Contact system admin" links under the form card.
/// Keeps `Key('c_login_contact_admin')` and ≥ 48 dp touch targets.
class LoginHelpLinks extends StatelessWidget {
  const LoginHelpLinks({super.key});

  void _showForgotHelp(BuildContext context) {
    showContactAdminSheet(
      context,
      titleOverride: context.tr('c_login_help_title'),
      bodyOverride: context.tr('c_login_help_body'),
    );
  }

  void _showContactAdmin(BuildContext context) {
    showContactAdminSheet(context);
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpace.md,
      children: [
        Semantics(
          button: true,
          label: context.tr('c_login_forgot'),
          child: InkWell(
            borderRadius: AppRadius.smAll,
            onTap: () => _showForgotHelp(context),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    context.tr('c_login_forgot'),
                    style: AppText.label(context).copyWith(
                      color: colors.inkMuted,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Semantics(
          button: true,
          label: context.tr('c_login_contact_admin'),
          child: InkWell(
            key: const Key('c_login_contact_admin'),
            borderRadius: AppRadius.smAll,
            onTap: () => _showContactAdmin(context),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
                child: Center(
                  widthFactor: 1,
                  child: Text(
                    context.tr('c_login_contact_admin'),
                    style: AppText.label(context).copyWith(
                      color: colors.brand,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Bottom offline / plant server status strip of the login screen.
class LoginInfoStrip extends StatelessWidget {
  const LoginInfoStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: AppSpace.sm + 2,
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: colors.brand.withValues(alpha: isDark ? 0.20 : 0.10),
                  borderRadius: AppRadius.smAll,
                ),
                child: Icon(
                  Icons.bolt_rounded,
                  color: colors.brand,
                  size: AppIconSize.md,
                ),
              ),
              const SizedBox(width: AppSpace.sm + 2),
              Expanded(
                child: Text(
                  context.tr('c_login_info_strip'),
                  style: AppText.caption(context).copyWith(
                    color: colors.inkMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

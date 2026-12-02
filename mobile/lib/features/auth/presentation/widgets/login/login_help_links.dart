import 'package:flutter/material.dart';

import 'package:orning_and_evening_remembrances/core/localization/app_strings.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_colors.dart';
import 'package:orning_and_evening_remembrances/core/theme/c_palette.dart';
import 'package:orning_and_evening_remembrances/core/widgets/c_kit.dart';

/// "Forgot password?" and "Contact system admin" links under the form card.
/// Both open a small help sheet (accounts are managed by the administrator).
class LoginHelpLinks extends StatelessWidget {
  const LoginHelpLinks({super.key});

  void _showHelp(BuildContext context) {
    showCSheet<void>(
      context: context,
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            ctx.tr('c_login_help_title'),
            style: TextStyle(
              color: cTitleColor(ctx),
              fontSize: 17,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            ctx.tr('c_login_help_body'),
            style: TextStyle(
              color: cMutedColor(ctx),
              fontSize: 13.5,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 18),
          CGradientButton(
            label: ctx.tr('c_ok'),
            onPressed: () => Navigator.of(ctx).pop(),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strong = context.isDarkMode ? CPalette.sky : CPalette.blue;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 18,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _showHelp(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Text(
              context.tr('c_login_forgot'),
              style: TextStyle(
                color: cMutedColor(context),
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _showHelp(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Text(
              context.tr('c_login_contact_admin'),
              style: TextStyle(
                color: strong,
                fontSize: 13,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Bottom information strip of the login screen.
class LoginInfoStrip extends StatelessWidget {
  const LoginInfoStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final dark = context.isDarkMode;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      decoration: BoxDecoration(
        color: dark ? AppColors.slateCard : const Color(0xFFF1F5FB),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: Text(
                context.tr('c_login_info_strip'),
                style: TextStyle(
                  color: cMutedColor(context),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: CPalette.sky.withValues(alpha: dark ? 0.18 : 0.20),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(
                Icons.bolt_rounded,
                color: dark ? CPalette.sky : CPalette.blue,
                size: 22,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

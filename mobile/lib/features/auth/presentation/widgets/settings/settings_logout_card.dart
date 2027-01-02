import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../app.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/di/service_locator.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/sync/outbox/outbox_sync_engine.dart';
import '../../cubit/auth_cubit.dart';

/// Destructive red outline sign-out button with confirmation dialog.
class SettingsLogoutCard extends StatelessWidget {
  const SettingsLogoutCard({super.key});

  Future<void> _confirmAndSignOut(BuildContext context) async {
    final colors = CmmsColors.of(context);
    final unsent = getIt.isRegistered<OutboxSyncEngine>() ? await getIt<OutboxSyncEngine>().unsentCount() : 0;
    if (!context.mounted) return;
    final kept = context.isArabic
        ? 'ليك شغل لسه متبعتش ($unsent). هنحاول نبعته دلوقتي، واللي يفضل هيتبعت لما تسجّل دخول تاني من نفس الموبايل.'
        : 'Some of your work is not sent yet ($unsent). It is tried now; what is left goes when you sign in again on this phone.';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('c_logout')),
        content: Text(unsent == 0 ? ctx.tr('c_logout_confirm') : '${ctx.tr('c_logout_confirm')}\n\n$kept'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.tr('c_cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              ctx.tr('c_logout'),
              style: TextStyle(color: colors.danger),
            ),
          ),
        ],
      ),
    );
    if (confirm == true && context.mounted) {
      final authCubit = context.read<AuthCubit>();
      appNavigatorKey.currentState?.popUntil((route) => route.isFirst);
      await authCubit.signOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppButton.danger(
      key: const Key('settings_logout_btn'),
      label: context.tr('c_logout'),
      icon: Icons.logout_rounded,
      expanded: true,
      large: true,
      onPressed: () => _confirmAndSignOut(context),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../app.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../cubit/auth_cubit.dart';

/// Red "sign out" card with a confirmation dialog.
class SettingsLogoutCard extends StatelessWidget {
  const SettingsLogoutCard({super.key});

  Future<void> _confirmAndSignOut(BuildContext context) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('c_logout')),
        content: Text(ctx.tr('c_logout_confirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.tr('c_cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              ctx.tr('c_logout'),
              style: const TextStyle(color: CPalette.critical),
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
    return CCard(
      radius: 22,
      padding: const EdgeInsets.symmetric(vertical: 18),
      onTap: () => _confirmAndSignOut(context),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.logout_rounded, color: CPalette.critical, size: 20),
          const SizedBox(width: 8),
          Text(
            context.tr('c_logout'),
            style: const TextStyle(
              color: CPalette.critical,
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

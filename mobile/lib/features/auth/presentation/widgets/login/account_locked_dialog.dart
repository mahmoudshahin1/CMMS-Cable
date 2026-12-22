import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../support/presentation/widgets/contact_admin_sheet.dart';
import '../../cubit/auth_state.dart';

/// Says the account was locked and leads to the system admin, with the message
/// already written for [loginId].
Future<void> showAccountLockedDialog(BuildContext context, AuthLocked lock, {required String loginId}) async {
  final isAr = context.isArabic;
  final contact = await showDialog<bool>(
    context: context,
    builder: (dialog) {
      final colors = CmmsColors.of(dialog);
      return Dialog(
        key: const Key('account_locked_dialog'),
        backgroundColor: colors.surface,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.lgAll),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: colors.danger.withValues(alpha: 0.12),
                    borderRadius: AppRadius.mdAll,
                  ),
                  child: Icon(Icons.lock_person_rounded, color: colors.danger, size: 30),
                ),
              ),
              const SizedBox(height: AppSpace.md),
              Text(isAr ? 'الحساب اتقفل' : 'Account locked', textAlign: TextAlign.center, style: AppText.title(dialog)),
              const SizedBox(height: AppSpace.xs),
              Text(
                isAr
                    ? 'اتكتبت كلمة السر غلط ${lock.tries} مرات ورا بعض، فالحساب اتقفل عشان يتحمى. ابعت لمدير النظام يفتحهولك، أو استنى ${lock.minutes} دقيقة ويفتح لوحده.'
                    : 'The password was wrong ${lock.tries} times in a row, so the account was locked to protect it. Ask the system admin to open it, or wait ${lock.minutes} minutes and it opens by itself.',
                textAlign: TextAlign.center,
                style: AppText.body(dialog, color: colors.inkMuted),
              ),
              const SizedBox(height: AppSpace.lg),
              AppButton.primary(
                key: const Key('locked_contact_admin'),
                label: dialog.tr('c_login_contact_admin'),
                icon: Icons.support_agent_rounded,
                large: true,
                expanded: true,
                onPressed: () => Navigator.of(dialog).pop(true),
              ),
              const SizedBox(height: AppSpace.xxs),
              AppButton.text(label: isAr ? 'هستنى' : 'I will wait', onPressed: () => Navigator.of(dialog).pop(false)),
            ],
          ),
        ),
      );
    },
  );
  if (contact != true || !context.mounted) return;
  await showContactAdminSheet(
    context,
    note: isAr
        ? 'حسابي اتقفل بعد محاولات دخول غلط، ومحتاج أفتحه.\nكود الموظف أو الإيميل: $loginId\nالاسم:'
        : 'My account was locked after wrong sign-in attempts and I need it opened.\nEmployee code or email: $loginId\nName:',
  );
}

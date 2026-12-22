import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/errors/friendly_error.dart';
import '../../../../core/localization/app_strings.dart';
import '../cubit/auth_cubit.dart';

/// Mandatory first-login password change gate shown whenever
/// `user.mustChangePassword` is true.
class ForceChangePasswordScreen extends StatefulWidget {
  const ForceChangePasswordScreen({super.key});

  @override
  State<ForceChangePasswordScreen> createState() =>
      _ForceChangePasswordScreenState();
}

class _ForceChangePasswordScreenState extends State<ForceChangePasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<AuthCubit>().changeInitialPassword(_newCtrl.text);
    } catch (e) {
      if (mounted) {
        setState(() => _error = _plainError(e, context.isArabic));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _plainError(Object error, bool isAr) {
    final code = error is AuthException ? '${error.code}' : '';
    return switch (code) {
      'same_password' => isAr
          ? 'دي نفس كلمة السر القديمة. اختار واحدة جديدة.'
          : 'This is the old password. Choose a new one.',
      'weak_password' => isAr
          ? 'كلمة السر دي سهلة. اختار واحدة أصعب.'
          : 'This password is too easy. Choose a stronger one.',
      _ => friendlyError(error, isAr),
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;

    return Scaffold(
      backgroundColor: colors.bg,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: AppCard(
                padding: const EdgeInsets.all(AppSpace.lg),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(
                        Icons.lock_reset_rounded,
                        size: 44,
                        color: colors.brand,
                      ),
                      const SizedBox(height: AppSpace.md),
                      Text(
                        isAr
                            ? 'تغيير كلمة المرور الإلزامي'
                            : 'Password Change Required',
                        style: AppText.title(context),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpace.sm),
                      Text(
                        isAr
                            ? 'هذا أول دخول لحسابك. يجب تعيين كلمة مرور جديدة (8 أحرف على الأقل) للمتابعة.'
                            : 'This is your first sign-in. Set a new password (min 8 characters) to continue.',
                        style: AppText.body(
                          context,
                        ).copyWith(color: colors.inkMuted),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpace.lg),
                      TextFormField(
                        key: const Key('force_pw_new'),
                        controller: _newCtrl,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: isAr
                              ? 'كلمة المرور الجديدة'
                              : 'New password',
                        ),
                        validator: (v) {
                          if (v == null || v.length < 8) {
                            return isAr
                                ? 'يجب أن تكون 8 أحرف على الأقل'
                                : 'Minimum 8 characters';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: AppSpace.md),
                      TextFormField(
                        key: const Key('force_pw_confirm'),
                        controller: _confirmCtrl,
                        obscureText: true,
                        decoration: InputDecoration(
                          labelText: isAr
                              ? 'تأكيد كلمة المرور'
                              : 'Confirm password',
                        ),
                        validator: (v) {
                          if (v != _newCtrl.text) {
                            return isAr
                                ? 'كلمتا المرور غير متطابقتين'
                                : 'Passwords do not match';
                          }
                          return null;
                        },
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: AppSpace.md),
                        Text(
                          _error!,
                          style: AppText.body(
                            context,
                          ).copyWith(color: colors.danger),
                        ),
                      ],
                      const SizedBox(height: AppSpace.lg),
                      AppButton.primary(
                        key: const Key('force_pw_submit'),
                        label: isAr
                            ? 'حفظ كلمة المرور والمتابعة'
                            : 'Save Password & Continue',
                        loading: _saving,
                        expanded: true,
                        onPressed: _saving ? null : _submit,
                      ),
                      const SizedBox(height: AppSpace.sm),
                      AppButton.outline(
                        label: isAr ? 'تسجيل الخروج' : 'Sign Out',
                        expanded: true,
                        onPressed: _saving
                            ? null
                            : () => context.read<AuthCubit>().signOut(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

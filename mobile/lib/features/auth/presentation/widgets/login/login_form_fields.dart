import 'package:flutter/material.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_colors.dart';
import 'package:orning_and_evening_remembrances/core/widgets/c_kit.dart';

/// Styled input field label for authentication forms.
class LoginFormLabel extends StatelessWidget {
  final String text;
  final bool isDark;

  const LoginFormLabel({
    super.key,
    required this.text,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: cMutedColor(context),
      ),
    );
  }
}

/// Concept C soft-filled input decoration for the login text form fields.
class LoginFormInputDecoration {
  static InputDecoration build(
    BuildContext context, {
    required String label,
    required IconData prefixIcon,
    Widget? suffixIcon,
  }) {
    final base = cInputDecoration(
      context,
      label: label,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
    );
    OutlineInputBorder errorBorder(double width) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(
            color: AppColors.downMaintenanceRed,
            width: width,
          ),
        );
    return base.copyWith(
      labelStyle: TextStyle(color: cMutedColor(context), fontSize: 14),
      errorBorder: errorBorder(1.2),
      focusedErrorBorder: errorBorder(1.6),
      errorStyle: const TextStyle(
        fontSize: 12,
        color: AppColors.downMaintenanceRed,
      ),
    );
  }
}

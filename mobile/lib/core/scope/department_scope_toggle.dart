import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../features/auth/presentation/cubit/auth_cubit.dart';
import '../../features/auth/presentation/cubit/auth_state.dart';
import '../design/app_typography.dart';
import '../design/cmms_colors.dart';
import '../design/tokens.dart';
import '../localization/app_strings.dart';
import 'department_scope_cubit.dart';

/// Compact toggle pill shown to production supervisors/engineers to show or
/// hide other departments across Home, Work Orders, Factory, and Analytics.
class DepartmentScopeToggle extends StatelessWidget {
  final EdgeInsetsGeometry padding;

  const DepartmentScopeToggle({
    super.key,
    this.padding = const EdgeInsets.only(bottom: AppSpace.sm),
  });

  @override
  Widget build(BuildContext context) {
    final authState = context.watch<AuthCubit>().state;
    final user = authState is Authenticated ? authState.user : null;
    final showOther = context.watch<DepartmentScopeCubit>().state;
    final cubit = context.read<DepartmentScopeCubit>();

    if (!cubit.hasToggle(user)) {
      return const SizedBox.shrink();
    }

    final colors = CmmsColors.of(context);
    final label = context.isArabic
        ? 'عرض الأقسام الأخرى'
        : 'Show other departments';

    return Padding(
      padding: padding,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilterChip(
          key: const Key('dept_scope_toggle'),
          selected: showOther,
          showCheckmark: false,
          avatar: Icon(
            showOther
                ? Icons.visibility_rounded
                : Icons.visibility_off_outlined,
            size: 16,
            color: showOther ? colors.onBrand : colors.inkMuted,
          ),
          label: Text(
            label,
            style: AppText.label(context).copyWith(
              color: showOther ? colors.onBrand : colors.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
          backgroundColor: colors.surface,
          selectedColor: colors.brand,
          side: BorderSide(
            color: showOther ? colors.brand : colors.border,
          ),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.pillAll),
          onSelected: (v) => cubit.setShowOtherDepartments(v),
        ),
      ),
    );
  }
}

/// Amber badge indicating an item belongs to another department when the
/// "Show other departments" toggle is ON.
class OtherDeptBadge extends StatelessWidget {
  const OtherDeptBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.xs + 2,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: colors.warning.withValues(alpha: 0.16),
        borderRadius: AppRadius.pillAll,
      ),
      child: Text(
        context.isArabic ? 'قسم آخر' : 'Other dept',
        style: AppText.caption(context).copyWith(
          color: colors.warning,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

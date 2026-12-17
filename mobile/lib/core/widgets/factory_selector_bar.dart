import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../features/assets/presentation/cubit/machine_cubit.dart';
import '../../features/auth/presentation/cubit/auth_cubit.dart';
import '../design/app_typography.dart';
import '../design/cmms_colors.dart';
import '../design/tokens.dart';
import '../factories/factory_catalog.dart';
import '../localization/app_strings.dart';
import '../scope/factory_scope_cubit.dart';

/// Compact factory switcher (`All Factories` / `Power` / `Telecom`) shown to
/// cross-factory users (Admin, Maintenance, Plant Manager). Single-factory
/// users are locked to their assigned factory and see a compact read-only pill.
class FactorySelectorBar extends StatelessWidget {
  final EdgeInsetsGeometry padding;

  const FactorySelectorBar({
    super.key,
    this.padding = const EdgeInsets.fromLTRB(
      AppSpace.md,
      AppSpace.sm,
      AppSpace.md,
      0,
    ),
  });

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthCubit>().currentUser;
    if (user == null) return const SizedBox.shrink();

    final scopeCubit = FactoryScopeCubit.maybeOf(context);
    if (scopeCubit == null) return const SizedBox.shrink();

    final isArabic = context.isArabic;
    final colors = CmmsColors.of(context);
    final listenable = FactoryCatalog.listenable();

    Widget buildBody() {
      final selected = scopeCubit.state;
      final factories = FactoryCatalog.getAll()
          .where((f) => user.canAccessFactory(f.code))
          .toList();

      if (!user.isCrossFactory) {
        final onlyFactory = factories.isNotEmpty
            ? factories.first.localizedName(isArabic)
            : FactoryCatalog.labelFor(
                user.accessibleFactoryCodes.first,
                isArabic: isArabic,
              );
        return Padding(
          padding: padding,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: colors.brand.withValues(alpha: 0.08),
                borderRadius: AppRadius.pillAll,
                border: Border.all(color: colors.brand.withValues(alpha: 0.25)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.factory_outlined, size: 14, color: colors.brand),
                  const SizedBox(width: 6),
                  Text(
                    onlyFactory,
                    style: AppText.caption(context).copyWith(
                      color: colors.brand,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      void onSelect(String code) {
        scopeCubit.selectFactory(code);
        context.read<MachineCubit>().filterByFactory(
              code == FactoryScopeCubit.allFactories ? null : code,
            );
      }

      return Padding(
        padding: padding,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _pill(
                context,
                label: isArabic ? 'كل المصانع' : 'All Factories',
                selected: selected == FactoryScopeCubit.allFactories,
                onTap: () => onSelect(FactoryScopeCubit.allFactories),
              ),
              for (final f in factories)
                _pill(
                  context,
                  label: f.localizedName(isArabic),
                  selected: selected == f.code,
                  onTap: () => onSelect(f.code),
                ),
            ],
          ),
        ),
      );
    }

    if (listenable != null) {
      return ValueListenableBuilder(
        valueListenable: listenable,
        builder: (context, _, __) => buildBody(),
      );
    }
    return buildBody();
  }

  Widget _pill(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final colors = CmmsColors.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: AppSpace.xs + 2),
      child: ChoiceChip(
        avatar: Icon(
          Icons.factory_outlined,
          size: 14,
          color: selected ? colors.onBrand : colors.brand,
        ),
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => onTap(),
        selectedColor: colors.brand,
        backgroundColor: colors.surface,
        side: BorderSide(color: selected ? colors.brand : colors.border),
        labelStyle: AppText.caption(context).copyWith(
          color: selected ? colors.onBrand : colors.ink,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

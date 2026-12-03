import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../cubit/auth_cubit.dart';
import '../cubit/auth_state.dart';
import '../../data/mock_users.dart';
import '../../domain/models/user_model.dart';
import '../../domain/enums/user_role.dart';
import '../screens/settings_screen.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../work_orders/domain/enums/work_order_status.dart';
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/cubit/work_order_state.dart';
import 'persona/persona_user_card.dart';
import 'persona/persona_group_header.dart';

/// Concept C role-switch bottom sheet (demo): soft role rows, tinted icon
/// tiles and a status pill row. Shown through [showCSheet].
class SwitchPersonaBottomSheet extends StatelessWidget {
  const SwitchPersonaBottomSheet({super.key});

  static void show(BuildContext context) {
    showCSheet<void>(
      context: context,
      builder: (_) => const SwitchPersonaBottomSheet(),
    );
  }

  void _onSelectUser(BuildContext context, UserModel user) {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final role = user.role;
    final message = context
        .trRead('switched_to_user')
        .replaceAll('{name}', user.name)
        .replaceAll(
          '{detail}',
          user.department != null ? user.department!.name : role.badgeTitle,
        );
    final cardBg = cCardColor(context);

    // ignore: invalid_use_of_visible_for_testing_member
    context.read<AuthCubit>().switchUser(user);
    nav.pop();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        backgroundColor: cardBg,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = context.isDarkMode ? CPalette.sky : CPalette.blue;
    final maxHeight = MediaQuery.of(context).size.height * 0.75;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr('c_persona_title'),
          style: TextStyle(
            color: cTitleColor(context),
            fontSize: 18,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          context.tr('c_persona_sub'),
          style: TextStyle(color: cMutedColor(context), fontSize: 12.5),
        ),
        const SizedBox(height: 14),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: BlocBuilder<AuthCubit, AuthState>(
              builder: (context, state) {
                final currentUserId =
                    state is Authenticated ? state.user.id : '';

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PersonaGroupHeader(
                      icon: Icons.factory_rounded,
                      title: context.tr('dept_users_header'),
                      color: accent,
                    ),
                    ...MockUsers.departmentUsers.map(
                      (user) => PersonaUserCard(
                        user: user,
                        isSelected: user.id == currentUserId,
                        onTap: () => _onSelectUser(context, user),
                      ),
                    ),
                    const SizedBox(height: 4),
                    PersonaGroupHeader(
                      icon: Icons.admin_panel_settings_rounded,
                      title: context.tr('plant_wide_header'),
                      color: accent,
                    ),
                    ...MockUsers.plantWideUsers.map(
                      (user) => PersonaUserCard(
                        user: user,
                        isSelected: user.id == currentUserId,
                        onTap: () => _onSelectUser(context, user),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 6),
        const _PendingOrdersPill(),
        const SizedBox(height: 12),
        CSoftButton(
          label: context.tr('open_settings_btn'),
          icon: Icons.settings_suggest_rounded,
          onPressed: () {
            Navigator.of(context).pop();
            Navigator.of(context).push(
              MaterialPageRoute(builder: (context) => const SettingsScreen()),
            );
          },
        ),
      ],
    );
  }
}

/// Amber pill with the live count of work orders still waiting (open). Hidden
/// when the work order cubit is unavailable or nothing is waiting.
class _PendingOrdersPill extends StatelessWidget {
  const _PendingOrdersPill();

  @override
  Widget build(BuildContext context) {
    WorkOrderState? state;
    try {
      state = context.watch<WorkOrderCubit>().state;
    } catch (_) {
      state = null;
    }
    if (state is! WorkOrderLoaded) return const SizedBox.shrink();
    final pending = state.allWorkOrders
        .where((w) => w.status == WorkOrderStatus.open)
        .length;
    if (pending == 0) return const SizedBox.shrink();

    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: CStatusPill(
        label: context.trArgs('c_persona_pending', {'n': '$pending'}),
        color: AppColors.idleAmber,
      ),
    );
  }
}

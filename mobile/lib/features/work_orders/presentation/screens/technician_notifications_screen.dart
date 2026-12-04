import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../assets/domain/enums/machine_status.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../auth/presentation/cubit/auth_state.dart';
import '../../../auth/presentation/screens/settings_screen.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/models/work_order_model.dart';
import '../cubit/work_order_cubit.dart';
import '../cubit/work_order_state.dart';
import '../widgets/global_open_forms_strip.dart';
import '../widgets/work_order_list_card.dart';
import '../widgets/wo_visuals.dart';
import 'work_order_detail_screen.dart';

/// Technician inbox (Notifications tab).
///
/// Compact header (a list screen, per UX plan section 9.2). Three sections in
/// priority order: new assignments (one "accept & start" action each), repairs
/// in progress, and the last three finished. Loading, error and empty are
/// separate states — an error is never shown as "no tasks".
class TechnicianNotificationsScreen extends StatelessWidget {
  const TechnicianNotificationsScreen({super.key});

  static const _activeStatuses = {
    WorkOrderStatus.inProgress,
    WorkOrderStatus.pendingParts,
  };
  static const _finishedStatuses = {
    WorkOrderStatus.completed,
    WorkOrderStatus.verified,
    WorkOrderStatus.verifiedClosed,
  };

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthCubit, AuthState>(
      builder: (context, authState) {
        if (authState is! Authenticated) {
          return Scaffold(
            body: Center(child: Text(context.tr('please_login'))),
          );
        }
        final user = authState.user;

        return Scaffold(
          body: Column(
            children: [
              ScreenHeader.compact(
                title: context.tr('notif_inbox_title'),
                actions: [
                  const GlobalOpenFormsStrip(
                    compact: true,
                    onDarkHeader: false,
                  ),
                  IconButton(
                    key: const Key('tech_notifications_settings_btn'),
                    tooltip: context.tr('settings_title'),
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    icon: const Icon(Icons.settings_rounded),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const SettingsScreen()),
                    ),
                  ),
                ],
              ),
              Expanded(
                child: BlocBuilder<WorkOrderCubit, WorkOrderState>(
                  builder: (context, state) => _body(context, state, user),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _body(BuildContext context, WorkOrderState state, UserModel user) {
    final List<WorkOrderModel> all;
    if (state is WorkOrderLoaded) {
      all = state.allWorkOrders;
    } else if (state is WorkOrderError) {
      if (state.previousWorkOrders.isEmpty) {
        return ErrorView(
          key: const Key('tech_notifications_error'),
          title: context.tr('notif_load_error'),
          message: state.message,
          onRetry: () => context.read<WorkOrderCubit>().loadWorkOrders(),
        );
      }
      all = state.previousWorkOrders;
    } else {
      return const LoadingView(key: Key('tech_notifications_loading'));
    }

    final mine = all.where((wo) => wo.assignedToTechnicianId == user.id);
    final newOnes =
        mine.where((wo) => wo.status == WorkOrderStatus.assigned).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final active = mine
        .where((wo) => _activeStatuses.contains(wo.status))
        .toList();
    final finished =
        mine.where((wo) => _finishedStatuses.contains(wo.status)).toList()
          ..sort(
            (a, b) => (b.completedAt ?? b.createdAt).compareTo(
              a.completedAt ?? a.createdAt,
            ),
          );

    Future<void> refresh() => context.read<WorkOrderCubit>().loadWorkOrders();

    if (newOnes.isEmpty && active.isEmpty && finished.isEmpty) {
      return RefreshIndicator(
        onRefresh: refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: AppSpace.xl),
            EmptyView(
              key: const Key('tech_notifications_empty'),
              icon: Icons.notifications_none_rounded,
              title: context.tr('notif_empty_title'),
              subtitle: context.tr('notif_empty_sub'),
            ),
          ],
        ),
      );
    }

    Widget row(WorkOrderModel wo) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: WorkOrderListCard(
        workOrder: wo,
        machine: woFindMachine(context, wo.machineId),
      ),
    );

    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSpace.md,
          AppSpace.md,
          AppSpace.md,
          AppSpace.xl,
        ),
        children: [
          if (newOnes.isNotEmpty) ...[
            SectionHeader(
              title: context.tr('notif_new_title'),
              count: newOnes.length,
            ),
            const SizedBox(height: AppSpace.sm),
            for (final wo in newOnes) ...[
              row(wo),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: AppSpace.md),
                  child: AppButton.tonal(
                    key: Key('tech_notif_accept_${wo.id}'),
                    label: context.tr('notif_accept_start'),
                    icon: Icons.play_arrow_rounded,
                    onPressed: () => _acceptAndStart(context, wo, user),
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpace.sm),
          ],
          if (active.isNotEmpty) ...[
            SectionHeader(
              title: context.tr('notif_active_title'),
              count: active.length,
            ),
            const SizedBox(height: AppSpace.sm),
            ...active.map(row),
            const SizedBox(height: AppSpace.md),
          ],
          if (finished.isNotEmpty) ...[
            SectionHeader(
              title: context.tr('notif_done_title'),
              count: finished.length,
            ),
            const SizedBox(height: AppSpace.sm),
            ...finished.take(3).map(row),
          ],
        ],
      ),
    );
  }

  /// Same behaviour as before the redesign: start the repair, mark the machine
  /// under repair, open the work order.
  void _acceptAndStart(
    BuildContext context,
    WorkOrderModel wo,
    UserModel user,
  ) {
    final navigator = Navigator.of(context);
    context.read<WorkOrderCubit>().startRepair(wo.id, caller: user);
    context.read<MachineCubit>().updateMachineStatus(
      wo.machineId,
      MachineStatus.underRepair,
    );
    navigator.push(
      MaterialPageRoute(builder: (_) => WorkOrderDetailScreen(workOrder: wo)),
    );
  }
}

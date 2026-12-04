import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/status_styles.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/sync/outbox/outbox_command.dart';
import '../../../../core/sync/outbox/outbox_local_data_source.dart';
import '../../../../core/sync/outbox/outbox_sync_engine.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../auth/presentation/cubit/auth_state.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/models/work_order_model.dart';
import '../cubit/work_order_cubit.dart';
import '../cubit/work_order_state.dart';
import '../screens/work_order_detail_screen.dart';
import 'open_form_chip.dart';
import 'wo_visuals.dart';

/// Slim role-scoped pill ("جارية (N)" / "Active (N)") shown on tab roots when
/// at least one active work order is in the current user's scope.
///
/// Scoping matches `WorkOrdersListScreen`:
/// - Maintenance technician: own assigned/in-progress orders
/// - Operator / department-scoped supervisor: own department's orders
/// - Maintenance supervisor / plant manager: plant-wide orders
class GlobalOpenFormsStrip extends StatefulWidget {
  final OutboxLocalDataSource? outboxLocal;
  final OutboxSyncEngine? syncEngine;
  final bool compact;
  final bool onDarkHeader;

  const GlobalOpenFormsStrip({
    super.key,
    this.outboxLocal,
    this.syncEngine,
    this.compact = false,
    this.onDarkHeader = false,
  });

  @override
  State<GlobalOpenFormsStrip> createState() => _GlobalOpenFormsStripState();
}

class _GlobalOpenFormsStripState extends State<GlobalOpenFormsStrip> {
  Map<String, FormSyncStatus> _formSyncMap = {};
  StreamSubscription<int>? _outboxSub;

  OutboxLocalDataSource? get _outbox =>
      widget.outboxLocal ??
      (getIt.isRegistered<OutboxLocalDataSource>()
          ? getIt<OutboxLocalDataSource>()
          : null);

  OutboxSyncEngine? get _syncEngine =>
      widget.syncEngine ??
      (getIt.isRegistered<OutboxSyncEngine>()
          ? getIt<OutboxSyncEngine>()
          : null);

  @override
  void initState() {
    super.initState();
    _outboxSub = _syncEngine?.pendingCountStream.listen((_) {
      if (mounted) _refreshSyncStatuses();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshSyncStatuses());
  }

  @override
  void dispose() {
    _outboxSub?.cancel();
    super.dispose();
  }

  Future<void> _refreshSyncStatuses() async {
    final outbox = _outbox;
    if (outbox == null || !mounted) return;

    final state = context.read<WorkOrderCubit>().state;
    if (state is! WorkOrderLoaded) return;

    final openOrders = state.allWorkOrders.where(_isActiveStatus).toList();
    final Map<String, FormSyncStatus> nextMap = {};

    for (final wo in openOrders) {
      try {
        final commands = await outbox.getCommandsForAggregate(wo.id);
        if (commands.isEmpty) {
          nextMap[wo.id] = FormSyncStatus.syncedGreen;
        } else if (commands.any(
          (c) =>
              c.status == OutboxCommandStatus.deadLetter ||
              c.status == OutboxCommandStatus.failed ||
              c.status == OutboxCommandStatus.failedConflict ||
              c.status == OutboxCommandStatus.failedRejected,
        )) {
          nextMap[wo.id] = FormSyncStatus.errorRed;
        } else if (commands.any(
          (c) => c.status == OutboxCommandStatus.inFlight,
        )) {
          nextMap[wo.id] = FormSyncStatus.inFlightBlue;
        } else {
          nextMap[wo.id] = FormSyncStatus.dirtyAmber;
        }
      } catch (_) {
        nextMap[wo.id] = FormSyncStatus.syncedGreen;
      }
    }

    if (mounted) setState(() => _formSyncMap = nextMap);
  }

  static bool _isActiveStatus(WorkOrderModel wo) {
    return wo.status == WorkOrderStatus.open ||
        wo.status == WorkOrderStatus.assigned ||
        wo.status == WorkOrderStatus.inProgress;
  }

  static List<WorkOrderModel> scopeActiveOrders({
    required List<WorkOrderModel> allOrders,
    required UserModel? user,
    required Map<String, MachineModel> machineMap,
  }) {
    final active = allOrders.where(_isActiveStatus).toList();
    if (user == null) return active;

    final isTech = user.role == UserRole.maintenanceTech;
    if (isTech) {
      return active.where((wo) => wo.assignedToTechnicianId == user.id).toList();
    }

    final isOperator = user.role == UserRole.operator;
    final hasDeptScope =
        isOperator || user.role == UserRole.productionSupervisor;
    final userDept = user.department;

    if (hasDeptScope && userDept != null) {
      return active
          .where((wo) => machineMap[wo.machineId]?.department == userDept)
          .toList();
    }
    if (isOperator) {
      return const [];
    }
    return active;
  }

  FormSyncStatus _worstSyncStatus(List<WorkOrderModel> orders) {
    var worst = FormSyncStatus.syncedGreen;
    for (final wo in orders) {
      final st = _formSyncMap[wo.id] ?? FormSyncStatus.syncedGreen;
      if (st == FormSyncStatus.errorRed) return FormSyncStatus.errorRed;
      if (st == FormSyncStatus.dirtyAmber) {
        worst = FormSyncStatus.dirtyAmber;
      } else if (st == FormSyncStatus.inFlightBlue &&
          worst == FormSyncStatus.syncedGreen) {
        worst = FormSyncStatus.inFlightBlue;
      }
    }
    return worst;
  }

  Color _dotColor(CmmsColors colors, FormSyncStatus status) {
    switch (status) {
      case FormSyncStatus.errorRed:
        return colors.danger;
      case FormSyncStatus.dirtyAmber:
        return colors.warning;
      case FormSyncStatus.inFlightBlue:
        return colors.info;
      case FormSyncStatus.syncedGreen:
        return colors.success;
    }
  }

  void _openActiveSheet(
    BuildContext context,
    List<WorkOrderModel> activeOrders,
    Map<String, MachineModel> machineMap,
  ) {
    final isAr = context.isArabic;
    final title = isAr
        ? 'النماذج الجارية (${activeOrders.length})'
        : 'Active work orders (${activeOrders.length})';

    showAppSheet<void>(
      context,
      title: title,
      body: (sheetCtx) {
        final colors = CmmsColors.of(sheetCtx);
        final brightness = Theme.of(sheetCtx).brightness;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < activeOrders.length; i++) ...[
              if (i > 0) const SizedBox(height: AppSpace.sm),
              Builder(
                builder: (_) {
                  final wo = activeOrders[i];
                  final machine = machineMap[wo.machineId];
                  final machineCode = machine?.code ?? wo.machineId;
                  final syncStatus =
                      _formSyncMap[wo.id] ?? FormSyncStatus.syncedGreen;
                  final prioStyle = PriorityStyle.of(
                    wo.priority,
                    brightness: brightness,
                  );

                  return RecordRow(
                    code: '${woNumber(wo.id)} · $machineCode',
                    title: wo.title,
                    accentColor: prioStyle.fg,
                    leading: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _dotColor(colors, syncStatus),
                        ),
                      ),
                    ),
                    badges: [
                      StatusChip.workOrder(sheetCtx, wo.status, compact: true),
                      PriorityChip(priority: wo.priority, compact: true),
                    ],
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => WorkOrderDetailScreen(workOrder: wo),
                        ),
                      );
                    },
                  );
                },
              ),
            ],
          ],
        );
      },
    );
  }

  UserModel? _readUser(BuildContext context) {
    try {
      final authState = context.watch<AuthCubit>().state;
      return authState is Authenticated ? authState.user : null;
    } catch (_) {
      return null;
    }
  }

  Map<String, MachineModel> _readMachineMap(BuildContext context) {
    try {
      final mState = context.watch<MachineCubit>().state;
      if (mState is MachineLoaded) {
        return {for (final m in mState.allMachines) m.id: m};
      }
    } catch (_) {
      // MachineCubit not provided in isolated widget tests.
    }
    return const {};
  }

  @override
  Widget build(BuildContext context) {
    final user = _readUser(context);
    final machineMap = _readMachineMap(context);

    return BlocConsumer<WorkOrderCubit, WorkOrderState>(
      listener: (context, state) {
        if (state is WorkOrderLoaded) _refreshSyncStatuses();
      },
      builder: (context, state) {
        if (state is! WorkOrderLoaded) return const SizedBox.shrink();

        final activeOrders = scopeActiveOrders(
          allOrders: state.allWorkOrders,
          user: user,
          machineMap: machineMap,
        );
        if (activeOrders.isEmpty) return const SizedBox.shrink();

        final colors = CmmsColors.of(context);
        final isAr = context.isArabic;
        final pillLabel = isAr
            ? 'جارية (${activeOrders.length})'
            : 'Active (${activeOrders.length})';
        final dotColor = _dotColor(colors, _worstSyncStatus(activeOrders));
        final onDark = widget.onDarkHeader;

        final pill = Semantics(
          button: true,
          label: pillLabel,
          child: Material(
            key: const Key('open_forms_pill'),
            color: onDark
                ? Colors.white.withValues(alpha: 0.16)
                : colors.surface,
            borderRadius: AppRadius.pillAll,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () =>
                  _openActiveSheet(context, activeOrders, machineMap),
              borderRadius: AppRadius.pillAll,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: widget.compact ? 36 : 40,
                ),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: widget.compact ? AppSpace.sm + 2 : AppSpace.sm + 4,
                    vertical: AppSpace.xs + 1,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: AppRadius.pillAll,
                    border: Border.all(
                      color: onDark
                          ? Colors.white.withValues(alpha: 0.28)
                          : colors.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: dotColor,
                        ),
                      ),
                      const SizedBox(width: AppSpace.xs + 2),
                      Text(
                        pillLabel,
                        style: AppText.caption(context).copyWith(
                          color: onDark ? Colors.white : colors.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: AppIconSize.sm,
                        color: onDark
                            ? Colors.white.withValues(alpha: 0.85)
                            : colors.inkMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        if (widget.compact) return pill;

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: AppSpace.xs,
          ),
          decoration: BoxDecoration(
            color: colors.bg,
            border: Border(bottom: BorderSide(color: colors.border)),
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: pill,
          ),
        );
      },
    );
  }
}

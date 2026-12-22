import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/status_styles.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/scope/person_scope.dart';
import '../../../assets/domain/enums/machine_status.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../assets/presentation/screens/qr_machine_scanner_screen.dart';
import '../../../work_orders/domain/enums/work_order_status.dart';
import '../../../work_orders/domain/logic/my_work_filter.dart';
import '../../../work_orders/domain/logic/work_order_code.dart';
import '../../../work_orders/domain/models/work_order_model.dart';
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/cubit/work_order_state.dart';
import '../../../work_orders/presentation/screens/work_order_detail_screen.dart';
import '../../../work_orders/presentation/screens/work_orders_list_screen.dart';
import '../../domain/models/user_model.dart';
import '../../../assets/presentation/screens/machine_list_screen.dart';
import '../cubit/auth_cubit.dart';
import '../cubit/auth_state.dart';
import '../widgets/home/home_kit.dart';
import '../widgets/home/home_sections.dart';
import '../../../work_orders/presentation/widgets/wo_visuals.dart';

/// Home dashboard for maintenance technicians.
///
/// Layout hierarchy:
/// 1. Hero greeting header with inline open-forms pill, QR scan, support, settings.
/// 2. Hero "Next work order" card with machine code, WO#, status, priority edge,
///    live downtime timer, and a single state-aware primary action.
/// 3. Three compact tappable stat tiles, each opening exactly what it counts.
/// 4. "My queue" (next 3 assigned/active work orders as compact [RecordRow]s).
class TechnicianHomeScreen extends StatelessWidget {
  const TechnicianHomeScreen({super.key});

  Future<void> _refresh(BuildContext context) async {
    await Future.wait([
      context.read<MachineCubit>().loadMachines(silent: true),
      context.read<WorkOrderCubit>().loadWorkOrders(silent: true),
    ]);
  }

  static bool _isDown(MachineModel m) =>
      m.status == MachineStatus.downtimeProcess ||
      m.status == MachineStatus.downtimeMaintenance ||
      m.status == MachineStatus.underRepair;

  void _openMyWork(BuildContext context) => homeOpen(
        context,
        const WorkOrdersListScreen(assignedOnly: true, statuses: repairWaitingStatuses),
      );

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final brightness = Theme.of(context).brightness;
    final authState = context.watch<AuthCubit>().state;
    final user = authState is Authenticated ? authState.user : null;

    final woState = context.watch<WorkOrderCubit>().state;
    final machineState = context.watch<MachineCubit>().state;

    final scope = PersonScope.of(context, user);
    final allMachines = machineState is MachineLoaded
        ? machineState.allMachines
        : const <MachineModel>[];
    final machineById = <String, MachineModel>{
      for (final m in allMachines) m.id: m,
    };
    final scopedMachines = allMachines.where((m) => scope.seesMachine(m, ownOnly: true)).toList();
    final downMachinesCount = scopedMachines
        .where(_isDown)
        .length;

    final known = switch (woState) {
      WorkOrderLoaded(:final allWorkOrders) => allWorkOrders,
      WorkOrderError(:final previousWorkOrders) when previousWorkOrders.isNotEmpty => previousWorkOrders,
      _ => null,
    };
    final loaded = known != null;
    final mine = known != null && user != null
        ? scope.orders(
            known.where((w) => repairWaitingStatuses.contains(w.status)),
            machineById,
            assignedOnly: true,
          )
        : <WorkOrderModel>[];
    final assigned = mine.where((w) => w.status == WorkOrderStatus.assigned).length;
    final nextWorkOrder = pickNextWorkOrder(mine);
    final queueOrders = mine.where((w) => w.id != nextWorkOrder?.id).take(3).toList();

    String num(int n) => loaded ? '$n' : '—';
    String mNum(int n) => machineState is MachineLoaded ? '$n' : '—';

    return HomeScaffold(
      header: HomeHeader(
        user: user,
        extraActions: [
          Semantics(
            button: true,
            label: context.tr('home_shortcut_qr'),
            child: IconButton(
              key: const Key('tech_header_qr_btn'),
              tooltip: context.tr('home_shortcut_qr'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const QrMachineScannerScreen(),
                ),
              ),
              icon: const Icon(
                Icons.qr_code_scanner_rounded,
                color: Colors.white,
                size: AppIconSize.md,
              ),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            ),
          ),
        ],
      ),
      onRefresh: () => _refresh(context),
      children: [
        // 1. Hero "Next work order" card
        if (!loaded && woState is! WorkOrderError)
          const LoadingView(itemCount: 1)
        else if (!loaded)
          ErrorView(
            key: const Key('tech_home_error'),
            message: context.isArabic ? 'شغلك مظهرش. جرّب تاني.' : 'Your work did not load. Try again.',
            onRetry: () => context.read<WorkOrderCubit>().loadWorkOrders(),
          )
        else if (nextWorkOrder != null)
          _NextWorkOrderHeroCard(
            key: const Key('tech_next_wo_card'),
            workOrder: nextWorkOrder,
            machine: machineById[nextWorkOrder.machineId],
            user: user,
          )
        else
          AppCard(
            padding: EdgeInsets.zero,
            child: EmptyView(
              compact: true,
              icon: Icons.task_alt_rounded,
              title: context.tr('home_no_tasks'),
              subtitle: context.tr('home_no_tasks_hint'),
            ),
          ),
        const SizedBox(height: AppSpace.sm),

        // 2. Three compact tappable stat tiles (equal height)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: StatTile(
                  key: const Key('tech_stat_work_orders'),
                  value: num(mine.length),
                  label: context.tr('home_stat_work_orders'),
                  icon: Icons.assignment_outlined,
                  tone: colors.brand,
                  onTap: () => _openMyWork(context),
                ),
              ),
              const SizedBox(width: AppSpace.xs),
              Expanded(
                child: StatTile(
                  key: const Key('tech_stat_requests'),
                  value: num(assigned),
                  label: context.tr('home_stat_requests'),
                  icon: Icons.notifications_active_outlined,
                  tone: colors.accent,
                  onTap: () => homeOpen(
                    context,
                    const WorkOrdersListScreen(
                      assignedOnly: true,
                      initialTab: MyWorkTab.requests,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.xs),
              Expanded(
                child: StatTile(
                  key: const Key('tech_stat_down_machines'),
                  value: mNum(downMachinesCount),
                  label: context.tr('home_stat_down_machines'),
                  icon: Icons.warning_amber_rounded,
                  tone: colors.danger,
                  onTap: () {
                    final ids = scopedMachines.map((m) => m.id).toSet();
                    homeOpen(
                      context,
                      MachineListScreen(
                        title: context.tr('home_stat_down_machines'),
                        where: (m) => ids.contains(m.id) && _isDown(m),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),

        // 3. "My queue" — next 3 WOs as compact RecordRows
        if (queueOrders.isNotEmpty) ...[
          const SizedBox(height: AppSpace.sm),
          SectionHeader(
            title: context.isArabic ? 'قائمتي' : 'My queue',
            count: mine.length,
            actionLabel: context.isArabic ? 'عرض الكل' : 'View all',
            onAction: () => _openMyWork(context),
          ),
          const SizedBox(height: AppSpace.xs),
          for (var i = 0; i < queueOrders.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpace.xs),
            Builder(
              builder: (_) {
                final wo = queueOrders[i];
                final m = machineById[wo.machineId];
                final prioStyle = PriorityStyle.of(
                  wo.priority,
                  brightness: brightness,
                );
                return RecordRow(
                  code: woNumber(wo, m?.code),
                  icon: isoForWorkOrder(wo),
                  title: wo.title,
                  subtitle: m?.name.isNotEmpty == true ? m!.name : null,
                  accentColor: prioStyle.fg,
                  badges: [
                    StatusChip.workOrder(context, wo.status, compact: true),
                    PriorityChip(priority: wo.priority, compact: true),
                  ],
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => WorkOrderDetailScreen(workOrder: wo),
                    ),
                  ),
                );
              },
            ),
          ],
        ],
        const HomeUpcomingRow(internalStops: false),
      ],
    );
  }
}

class _NextWorkOrderHeroCard extends StatefulWidget {
  final WorkOrderModel workOrder;
  final MachineModel? machine;
  final UserModel? user;

  const _NextWorkOrderHeroCard({
    super.key,
    required this.workOrder,
    required this.machine,
    required this.user,
  });

  @override
  State<_NextWorkOrderHeroCard> createState() => _NextWorkOrderHeroCardState();
}

class _NextWorkOrderHeroCardState extends State<_NextWorkOrderHeroCard> {
  Timer? _timer;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _openDetails(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WorkOrderDetailScreen(workOrder: widget.workOrder),
      ),
    );
  }

  Future<void> _acceptAndStart(BuildContext context) async {
    final u = widget.user;
    if (u == null || _starting) return;
    final order = widget.workOrder;
    final navigator = Navigator.of(context);
    final machines = context.read<MachineCubit>();
    setState(() => _starting = true);
    final started = await context.read<WorkOrderCubit>().startRepair(order.id, caller: u);
    if (mounted) setState(() => _starting = false);
    if (!started) return;
    machines.updateMachineStatus(order.machineId, MachineStatus.underRepair);
    navigator.push(MaterialPageRoute(builder: (_) => WorkOrderDetailScreen(workOrder: order)));
  }

  String _elapsedLabel(BuildContext context) {
    final since = widget.workOrder.startedAt ?? widget.workOrder.createdAt;
    var d = DateTime.now().difference(since);
    if (d.isNegative) d = Duration.zero;
    final hours = d.inHours;
    final mins = d.inMinutes % 60;
    if (hours > 0) {
      return context.isArabic ? '$hours س $mins د' : '${hours}h ${mins}m';
    }
    return context.isArabic ? '${d.inMinutes} د' : '${d.inMinutes}m';
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final brightness = Theme.of(context).brightness;
    final wo = widget.workOrder;
    final prioStyle = PriorityStyle.of(wo.priority, brightness: brightness);
    final canStart = wo.status == WorkOrderStatus.assigned;
    final mName = widget.machine?.name ?? '';

    final primaryLabel = canStart
        ? (context.isArabic ? 'قبول وبدء' : 'Accept & start')
        : (context.isArabic ? 'متابعة الإصلاح' : 'Continue repair');

    return AppCard(
      variant: AppCardVariant.accentEdge,
      accentColor: prioStyle.fg,
      padding: const EdgeInsets.all(AppSpace.sm),
      onTap: () => _openDetails(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('home_next_wo_title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.label(context).copyWith(
                    color: prioStyle.fg,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.xs),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.sm,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: colors.surfaceAlt,
                  borderRadius: AppRadius.pillAll,
                  border: Border.all(color: colors.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.timer_outlined,
                      size: 13,
                      color: colors.inkMuted,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _elapsedLabel(context),
                      style: AppText.caption(context).copyWith(
                        color: colors.ink,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.xs + 2),
          Text(
            '${woNumber(wo, widget.machine?.code)}${mName.isNotEmpty ? ' · $mName' : ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption(context).copyWith(
              color: colors.inkMuted,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            wo.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.title(context).copyWith(color: colors.ink),
          ),
          const SizedBox(height: AppSpace.sm),
          Wrap(
            spacing: AppSpace.xs + 2,
            runSpacing: AppSpace.xs,
            children: [
              StatusChip.workOrder(context, wo.status, compact: true),
              PriorityChip(priority: wo.priority, compact: true),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          AppButton.primary(
            key: const Key('tech_next_wo_primary_btn'),
            label: primaryLabel,
            icon: canStart ? Icons.play_arrow_rounded : Icons.build_rounded,
            expanded: true,
            large: true,
            loading: _starting,
            onPressed: canStart
                ? () => _acceptAndStart(context)
                : () => _openDetails(context),
          ),
        ],
      ),
    );
  }
}

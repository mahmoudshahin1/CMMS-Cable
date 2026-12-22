import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../assets/domain/enums/machine_status.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../facility_requests/data/facility_repository.dart';
import '../../../facility_requests/presentation/screens/facility_request_screen.dart';
import '../../../machine_reports/presentation/screens/internal_stop_screen.dart';
import '../../../work_orders/domain/enums/work_order_status.dart';
import '../../../work_orders/domain/enums/work_order_type.dart';
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/cubit/work_order_state.dart';
import '../../../work_orders/presentation/screens/simple_breakdown_screen.dart';
import '../../domain/models/user_model.dart';
import '../cubit/auth_cubit.dart';
import '../cubit/auth_state.dart';
import '../widgets/home/home_kit.dart';

enum _MachineFilter { all, stopped, running }

/// Home for production supervisors: only THEIR machines, one small row each.
/// Green = running, red = stopped. One tap opens the breakdown report.
class ProductionSupervisorHomeScreen extends StatefulWidget {
  const ProductionSupervisorHomeScreen({super.key});

  /// Machines the supervisor is assigned to; falls back to all machines of
  /// their department(s) when no explicit assignment exists.
  static List<MachineModel> myMachines(UserModel? user, List<MachineModel> all) {
    if (user == null) return const [];
    final assigned = user.effectiveAssignedMachineIds
        .where((id) => id.isNotEmpty)
        .toSet();
    return all.where((m) {
      if (!user.canActOnMachine(m)) return false;
      if (assigned.isNotEmpty) return assigned.contains(m.id);
      return user.ownsDepartment(m.department);
    }).toList()
      ..sort((a, b) => a.code.compareTo(b.code));
  }

  @override
  State<ProductionSupervisorHomeScreen> createState() =>
      _ProductionSupervisorHomeScreenState();
}

class _ProductionSupervisorHomeScreenState
    extends State<ProductionSupervisorHomeScreen> {
  _MachineFilter _filter = _MachineFilter.all;

  Future<void> _refresh() async {
    await Future.wait([
      context.read<MachineCubit>().loadMachines(silent: true),
      context.read<WorkOrderCubit>().loadWorkOrders(silent: true),
    ]);
  }

  void _open(Widget screen) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final authState = context.watch<AuthCubit>().state;
    final user = authState is Authenticated ? authState.user : null;
    final machineState = context.watch<MachineCubit>().state;
    final woState = context.watch<WorkOrderCubit>().state;

    final machines = machineState is MachineLoaded
        ? ProductionSupervisorHomeScreen.myMachines(
            user, machineState.allMachines)
        : <MachineModel>[];
    final reported = woState is WorkOrderLoaded
        ? woState.allWorkOrders
            .where((w) =>
                w.type == WorkOrderType.breakdown && w.status.isActive)
            .map((w) => w.machineId)
            .toSet()
        : const <String>{};

    bool isRunning(MachineModel m) => m.status == MachineStatus.running;
    final running = machines.where(isRunning).length;
    final shown = switch (_filter) {
      _MachineFilter.all => machines,
      _MachineFilter.running => machines.where(isRunning).toList(),
      _MachineFilter.stopped =>
        machines.where((m) => !isRunning(m)).toList(),
    };

    return HomeScaffold(
      header: HomeHeader(user: user),
      onRefresh: _refresh,
      children: [
        HomeShortcutRow(items: [
          HomeShortcut(
            key: const Key('supervisor_internal_stop_btn'),
            icon: Icons.timer_outlined,
            label: isAr ? 'توقف داخلي' : 'Internal stop',
            tone: colors.warning,
            onTap: () => _open(const InternalStopScreen()),
          ),
          HomeShortcut(
            key: const Key('home_forklift_btn'),
            icon: Icons.local_shipping_rounded,
            label: isAr ? 'فورك ليفت' : 'Forklift',
            onTap: () =>
                _open(const FacilityRequestScreen(kind: FacilityKind.forklift)),
          ),
          HomeShortcut(
            key: const Key('home_ac_btn'),
            icon: Icons.ac_unit_rounded,
            label: isAr ? 'تكييف' : 'AC',
            tone: colors.info,
            onTap: () =>
                _open(const FacilityRequestScreen(kind: FacilityKind.ac)),
          ),
        ]),
        const SizedBox(height: AppSpace.sm),
        SectionHeader(title: isAr ? 'ماكيناتي' : 'My machines'),
        Text(
          isAr
              ? 'دوس على الماكينة علشان تبلّغ عن عطل'
              : 'Tap a machine to report a breakdown',
          style: AppText.caption(context, color: colors.inkMuted),
        ),
        const SizedBox(height: AppSpace.xs),
        if (machines.length > 1) ...[
          SegmentedTabs<_MachineFilter>(
            selected: _filter,
            scrollable: false,
            onChanged: (f) => setState(() => _filter = f),
            items: [
              SegmentedTabItem(
                value: _MachineFilter.all,
                label: isAr ? 'الكل' : 'All',
                count: machines.length,
              ),
              SegmentedTabItem(
                value: _MachineFilter.stopped,
                label: isAr ? 'واقفة' : 'Stopped',
                count: machines.length - running,
              ),
              SegmentedTabItem(
                value: _MachineFilter.running,
                label: isAr ? 'شغالة' : 'Running',
                count: running,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.xs),
        ],
        if (machineState is! MachineLoaded)
          const LoadingView(itemCount: 3)
        else if (machines.isEmpty)
          AppCard(
            child: EmptyView(
              compact: true,
              icon: Icons.precision_manufacturing_outlined,
              title: isAr ? 'مفيش ماكينات متسجلة عليك' : 'No machines assigned',
            ),
          )
        else if (shown.isEmpty)
          AppCard(
            child: EmptyView(
              compact: true,
              icon: Icons.check_circle_outline_rounded,
              title: isAr ? 'مفيش ماكينات هنا' : 'No machines here',
            ),
          )
        else
          for (final m in shown)
            Padding(
              key: ValueKey('row_${m.id}'),
              padding: const EdgeInsets.only(bottom: AppSpace.xs),
              child: SupervisorMachineRow(
                machine: m,
                hasOpenReport: reported.contains(m.id),
                onTap: () => _open(SimpleBreakdownScreen(machine: m)),
              ),
            ),
      ],
    );
  }
}

/// One machine of the supervisor: status icon, name, code and, when there is
/// one, a "reported" mark so nobody reports the same breakdown twice.
class SupervisorMachineRow extends StatelessWidget {
  final MachineModel machine;
  final bool hasOpenReport;
  final VoidCallback onTap;

  const SupervisorMachineRow({
    super.key,
    required this.machine,
    required this.hasOpenReport,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final running = machine.status == MachineStatus.running;
    final tone = running ? colors.success : colors.danger;
    return RecordRow(
      key: Key('my_machine_${machine.code}'),
      code: machine.code,
      title: machine.name.isNotEmpty ? machine.name : machine.code,
      titleMaxLines: 1,
      accentColor: tone,
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: tone.withValues(alpha: 0.12),
          shape: BoxShape.circle,
        ),
        child: Icon(
          running ? Icons.play_arrow_rounded : Icons.stop_rounded,
          color: tone,
          size: 22,
        ),
      ),
      badges: [
        if (hasOpenReport)
          StatusChip(
            label: isAr ? 'متبلّغ عنها' : 'Reported',
            fg: colors.warning,
            bg: colors.warning.withValues(alpha: 0.12),
            icon: Icons.campaign_outlined,
            compact: true,
          ),
      ],
      trailing: Text(
        running ? (isAr ? 'شغالة' : 'Running') : (isAr ? 'واقفة' : 'Stopped'),
        style: AppText.heading(context, color: tone).copyWith(fontSize: 15),
      ),
      onTap: onTap,
    );
  }
}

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
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/screens/simple_breakdown_screen.dart';
import '../cubit/auth_cubit.dart';
import '../cubit/auth_state.dart';
import '../widgets/home/home_kit.dart';

/// Home for production supervisors: only THEIR machines, as big cards.
/// Green = running, red = stopped. One tap opens the breakdown report.
class ProductionSupervisorHomeScreen extends StatelessWidget {
  const ProductionSupervisorHomeScreen({super.key});

  Future<void> _refresh(BuildContext context) async {
    await Future.wait([
      context.read<MachineCubit>().loadMachines(silent: true),
      context.read<WorkOrderCubit>().loadWorkOrders(silent: true),
    ]);
  }

  /// Machines the supervisor is assigned to; falls back to all machines of
  /// their department(s) when no explicit assignment exists.
  static List<MachineModel> myMachines(dynamic user, List<MachineModel> all) {
    if (user == null) return const [];
    final assigned = (user.effectiveAssignedMachineIds as List<String>)
        .where((id) => id.isNotEmpty)
        .toSet();
    final list = all.where((m) {
      if (!user.canActOnMachine(m)) return false;
      if (assigned.isNotEmpty) return assigned.contains(m.id);
      return user.ownsDepartment(m.department);
    }).toList()
      ..sort((a, b) => a.code.compareTo(b.code));
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final authState = context.watch<AuthCubit>().state;
    final user = authState is Authenticated ? authState.user : null;
    final machineState = context.watch<MachineCubit>().state;
    final machines = machineState is MachineLoaded
        ? myMachines(user, machineState.allMachines)
        : <MachineModel>[];

    return HomeScaffold(
      header: HomeHeader(user: user),
      onRefresh: () => _refresh(context),
      children: [
        Text(
          isAr ? 'ماكيناتي' : 'My machines',
          style: AppText.display(context),
        ),
        const SizedBox(height: AppSpace.xs),
        Text(
          isAr
              ? 'دوس على الماكينة علشان تبلّغ عن عطل'
              : 'Tap a machine to report a breakdown',
          style: AppText.body(context, color: colors.inkMuted),
        ),
        const SizedBox(height: AppSpace.md),
        AppButton.tonal(
          key: const Key('supervisor_internal_stop_btn'),
          label: isAr ? 'تسجيل توقف داخلي (من غير صيانة)' : 'Log internal stop (no maintenance)',
          icon: Icons.timer_outlined,
          expanded: true,
          onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const InternalStopScreen())),
        ),
        const SizedBox(height: AppSpace.sm),
        Row(children: [
          Expanded(
            child: AppButton.tonal(
              key: const Key('home_forklift_btn'),
              label: isAr ? 'فورك ليفت' : 'Forklift',
              icon: Icons.local_shipping_rounded,
              expanded: true,
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const FacilityRequestScreen(kind: FacilityKind.forklift))),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: AppButton.tonal(
              key: const Key('home_ac_btn'),
              label: isAr ? 'تكييف' : 'AC',
              icon: Icons.ac_unit_rounded,
              expanded: true,
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const FacilityRequestScreen(kind: FacilityKind.ac))),
            ),
          ),
        ]),
        const SizedBox(height: AppSpace.md),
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
        else
          for (final m in machines) ...[
            _MachineBigCard(machine: m),
            const SizedBox(height: AppSpace.sm),
          ],
      ],
    );
  }
}

class _MachineBigCard extends StatelessWidget {
  final MachineModel machine;
  const _MachineBigCard({required this.machine});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final running = machine.status == MachineStatus.running;
    final tone = running ? colors.success : colors.danger;
    return InkWell(
      key: Key('my_machine_${machine.code}'),
      borderRadius: BorderRadius.circular(18),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => SimpleBreakdownScreen(machine: machine))),
      child: Container(
        padding: const EdgeInsets.all(AppSpace.md),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: tone, width: 2),
        ),
        child: Row(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                  color: tone.withValues(alpha: 0.15), shape: BoxShape.circle),
              child: Icon(
                  running ? Icons.check_rounded : Icons.warning_amber_rounded,
                  color: tone,
                  size: 32),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(machine.name.isNotEmpty ? machine.name : machine.code,
                      style: AppText.heading(context),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(machine.code,
                      style: AppText.caption(context, color: colors.inkMuted)),
                ],
              ),
            ),
            Column(
              children: [
                Text(
                  running
                      ? (isAr ? 'شغالة' : 'Running')
                      : (isAr ? 'واقفة' : 'Stopped'),
                  style: AppText.title(context, color: tone),
                ),
                const SizedBox(height: 4),
                Icon(Icons.report_problem_rounded, color: colors.inkMuted),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

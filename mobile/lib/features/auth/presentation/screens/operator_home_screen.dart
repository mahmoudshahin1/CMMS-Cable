import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/status_styles.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/departments/department_catalog.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/scope/person_scope.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../assets/presentation/screens/machine_detail_screen.dart';
import '../../../assets/presentation/screens/qr_machine_scanner_screen.dart';
import '../../../work_orders/domain/enums/work_order_status.dart';
import '../../../work_orders/domain/logic/my_work_filter.dart';
import '../../../work_orders/domain/logic/order_rights.dart';
import '../../../work_orders/domain/models/work_order_model.dart';
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/cubit/work_order_state.dart';
import '../../../work_orders/presentation/screens/create_repair_request_screen.dart';
import '../../../work_orders/presentation/screens/work_orders_list_screen.dart';
import '../../../assets/presentation/screens/machine_list_screen.dart';
import '../cubit/auth_cubit.dart';
import '../cubit/auth_state.dart';
import '../widgets/home/home_kit.dart';
import '../widgets/home/home_sections.dart';

/// Home dashboard for line operators.
///
/// Layout hierarchy:
/// 1. Hero greeting header with inline department-scoped open-forms pill.
/// 2. Two prominent top actions: "Report breakdown" (danger) + "Scan QR" (tonal).
/// 3. Three tappable stat tiles, each opening exactly what it counts.
/// 4. Department machines as compact [RecordRow]s (tap → MachineDetailScreen),
///    up to 6 rows plus "Show all machines".
class OperatorHomeScreen extends StatelessWidget {
  static const int _maxRows = 6;

  const OperatorHomeScreen({super.key});

  Future<void> _refresh(BuildContext context) async {
    await Future.wait([
      context.read<MachineCubit>().loadMachines(silent: true),
      context.read<WorkOrderCubit>().loadWorkOrders(silent: true),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final brightness = Theme.of(context).brightness;
    final authState = context.watch<AuthCubit>().state;
    final user = authState is Authenticated ? authState.user : null;
    final departments = user?.allDepartmentCodes ?? const <String>[];
    final scope = PersonScope.of(context, user);

    final machineState = context.watch<MachineCubit>().state;
    final woState = context.watch<WorkOrderCubit>().state;

    final machinesLoaded = machineState is MachineLoaded;
    final List<MachineModel> machines = machineState is MachineLoaded
        ? machineState.allMachines
            .where(scope.seesMachine)
            .toList()
        : const [];
    final machineIds = machines.map((m) => m.id).toSet();

    final openOrders = woState is WorkOrderLoaded
        ? scope.orders(woState.allWorkOrders.where((w) => w.status.isActive), {for (final m in machines) m.id: m})
        : const <WorkOrderModel>[];
    final machinesWithReport = openOrders.map((w) => w.machineId).toSet();

    final dataReady = machinesLoaded && woState is WorkOrderLoaded;
    String num(int n) => dataReady ? '$n' : '—';

    final running = machines.where(isMachineRunning).length;

    final shown = machines.take(_maxRows).toList();
    final hasMore = machines.length > shown.length;
    void showAll() => homeOpen(
          context,
          MachineListScreen(
            title: context.isArabic ? 'الماكينات' : 'Machines',
            where: (m) => machineIds.contains(m.id),
          ),
        );

    return HomeScaffold(
      header: HomeHeader(user: user),
      onRefresh: () => _refresh(context),
      children: [
        // 1. Two big actions at top: Report breakdown + Scan QR
        Row(
          children: [
            if (canCreateOrders(user)) ...[
            Expanded(
              flex: 3,
              child: AppButton.danger(
                key: const Key('operator_home_report_btn'),
                label: context.isArabic ? 'تبليغ عطل' : 'Report breakdown',
                icon: Icons.warning_amber_rounded,
                large: true,
                expanded: true,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const CreateRepairRequestScreen(),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpace.xs),
            ],
            Expanded(
              flex: 2,
              child: AppButton.tonal(
                key: const Key('operator_home_qr_btn'),
                label: context.tr('home_shortcut_qr'),
                icon: Icons.qr_code_scanner_rounded,
                large: true,
                expanded: true,
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const QrMachineScannerScreen(),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.sm),

        // 2. Three tappable stat tiles (equal height)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: StatTile(
                  value: num(openOrders.length),
                  label: context.tr('home_stat_open_reports'),
                  icon: Icons.report_problem_outlined,
                  tone: colors.danger,
                  onTap: () => homeOpen(context, WorkOrdersListScreen(statuses: notClosedStatuses)),
                ),
              ),
              const SizedBox(width: AppSpace.xs),
              Expanded(
                child: StatTile(
                  value: num(running),
                  label: context.tr('home_stat_running'),
                  icon: Icons.play_circle_outline_rounded,
                  tone: colors.success,
                  onTap: () => homeOpen(
                    context,
                    MachineListScreen(
                      title: context.tr('home_stat_running'),
                      where: (m) =>
                          machineIds.contains(m.id) &&
                          isMachineRunning(m),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.xs),
              Expanded(
                child: StatTile(
                  value: num(machines.where((m) => !isMachineRunning(m)).length),
                  label: context.isArabic ? 'واقفة' : 'Stopped',
                  icon: Icons.warning_amber_rounded,
                  tone: colors.warning,
                  onTap: () => homeOpen(
                    context,
                    MachineListScreen(
                      title: context.isArabic ? 'ماكينات واقفة' : 'Stopped machines',
                      where: (m) =>
                          machineIds.contains(m.id) && !isMachineRunning(m),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.sm),

        // 3. Department machines as compact status RecordRows
        SectionHeader(
          title: departments.isEmpty
              ? context.tr('home_shortcut_factory')
              : context.trArgs('home_my_lines', {
                  'dept': departments
                      .map((c) => DepartmentCatalog.labelFor(c, isArabic: context.isArabic))
                      .join(context.isArabic ? '، ' : ', '),
                }),
          count: machines.length,
          actionLabel: hasMore
              ? (context.isArabic ? 'عرض الكل' : 'View all')
              : null,
          onAction: hasMore ? showAll : null,
        ),
        const SizedBox(height: AppSpace.xs),
        if (!machinesLoaded)
          const LoadingView(itemCount: 3)
        else if (machines.isEmpty)
          AppCard(
            child: EmptyView(
              icon: Icons.precision_manufacturing_outlined,
              title: context.tr('home_no_machines'),
            ),
          )
        else ...[
          for (var i = 0; i < shown.length; i++) ...[
            if (i > 0) const SizedBox(height: AppSpace.xs),
            Builder(
              builder: (_) {
                final m = shown[i];
                final style = MachineStatusStyle.of(
                  m.status,
                  brightness: brightness,
                );
                final hasReport = machinesWithReport.contains(m.id);
                return RecordRow(
                  code: m.code,
                  icon: isoForDepartment(m.effectiveDepartmentCode),
                  title: m.name.isNotEmpty ? m.name : m.code,
                  accentColor: style.fg,
                  badges: [
                    StatusChip.fromStyle(
                      style,
                      label: homeMachineStatusLabel(
                        context,
                        m.status,
                        hasOpenReport: hasReport,
                      ),
                      compact: true,
                    ),
                  ],
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => MachineDetailScreen(machineCode: m.code),
                    ),
                  ),
                );
              },
            ),
          ],
          if (hasMore) ...[
            const SizedBox(height: AppSpace.sm + 4),
            AppButton.outline(
              key: const Key('operator_home_show_all_machines_btn'),
              label: context.isArabic
                  ? 'عرض كل الماكينات (${machines.length})'
                  : 'Show all machines (${machines.length})',
              icon: Icons.factory_outlined,
              expanded: true,
              onPressed: showAll,
            ),
          ],
        ],
        const HomeUpcomingRow(internalStops: true),
      ],
    );
  }
}

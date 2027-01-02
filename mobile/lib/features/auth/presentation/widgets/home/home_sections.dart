import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/config/app_config.dart';
import '../../../../../core/departments/department_catalog.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/status_styles.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../assets/domain/models/machine_model.dart';
import '../../../../assets/presentation/screens/machine_list_screen.dart';
import '../../../../assets/presentation/widgets/plant_map.dart';
import '../../../../attendance/presentation/screens/attendance_screen.dart';
import '../../../../flows/flow_repository.dart';
import '../../../../flows/my_answers_screen.dart';
import '../../../../machine_reports/presentation/screens/internal_stop_screen.dart';
import '../../../../machine_reports/presentation/screens/stop_report_screen.dart';
import '../../../../preventive/presentation/screens/preventive_screen.dart';
import '../../../../shift/shift_screen.dart';
import '../../../../stock/presentation/screens/stock_screen.dart';
import '../../../../requests/presentation/screens/requests_screen.dart';
import '../../../../work_orders/domain/enums/work_order_status.dart';
import '../../../../work_orders/domain/logic/my_work_filter.dart';
import '../../../../work_orders/domain/logic/order_rights.dart';
import '../../../../work_orders/domain/logic/work_order_code.dart';
import '../../../../work_orders/domain/models/work_order_model.dart';
import '../../../../work_orders/presentation/screens/create_repair_request_screen.dart';
import '../../../../work_orders/domain/logic/repair_rights.dart';
import '../../../../work_orders/presentation/screens/work_order_detail_screen.dart';
import '../../../../work_orders/presentation/start_repair.dart';
import '../../../../work_orders/presentation/screens/work_orders_list_screen.dart';
import '../../../../work_orders/presentation/widgets/assign_technician_dialog.dart';
import '../../../../work_orders/presentation/widgets/wo_visuals.dart';
import '../../cubit/auth_cubit.dart';
import 'home_kit.dart';

void homeOpen(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

/// The same four numbers for every lead: new, being worked on, waiting to be
/// closed, late. Each opens exactly the breakdowns it counts.
class WorkStageTiles extends StatelessWidget {
  /// The breakdowns of the user's machines; null while loading.
  final List<WorkOrderModel>? breakdowns;

  /// The home counts the person's own departments only, so the lists do too.
  final bool ownDepartmentsOnly;
  const WorkStageTiles({super.key, required this.breakdowns, this.ownDepartmentsOnly = false});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final now = DateTime.now();
    final stages = [
      (MyWorkTab.requests, colors.danger),
      (MyWorkTab.active, colors.warning),
      (MyWorkTab.review, colors.success),
      (MyWorkTab.overdue, colors.danger),
    ];
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (tab, tone) in stages) ...[
          if (tab != MyWorkTab.requests) const SizedBox(width: AppSpace.xs),
          Expanded(
            child: StatTile(
              key: Key('stage_${tab.name}'),
              value: breakdowns == null
                  ? '—'
                  : '${filterMyWork(breakdowns!, tab: tab, query: '', now: now, isSupervisor: true).length}',
              label: workStageLabel(context, tab),
              tone: tone,
              onTap: () => homeOpen(
                context,
                WorkOrdersListScreen(initialTab: tab, breakdownsOnly: true, ownDepartmentsOnly: ownDepartmentsOnly),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}

/// The two things a lead opens the app for: report a breakdown, get the report.
class LeadActions extends StatelessWidget {
  const LeadActions({super.key});

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final config = AppConfig.instance;
    return ListenableBuilder(listenable: config, builder: (context, _) {
    final report = canCreateOrders(context.watch<AuthCubit>().currentUser);
    final read = config.can('page_report', orElse: true);
    if (!report && !read) return const SizedBox.shrink();
    return Row(children: [
      if (report) Expanded(
        child: AppButton.danger(
          key: const Key('home_report_breakdown_btn'),
          label: isAr ? 'بلاغ عطل' : 'Report breakdown',
          icon: Icons.warning_amber_rounded,
          large: true,
          expanded: true,
          fitLabel: true,
          onPressed: () => homeOpen(context, const CreateRepairRequestScreen()),
        ),
      ),
      if (report && read) const SizedBox(width: AppSpace.xs),
      if (read) Expanded(
        child: AppButton.tonal(
          key: const Key('home_stop_report_btn'),
          label: isAr ? 'التقرير' : 'Report',
          icon: Icons.bar_chart_rounded,
          large: true,
          expanded: true,
          fitLabel: true,
          onPressed: () => homeOpen(context, const StopReportScreen()),
        ),
      ),
    ]);
    });
  }
}

/// Running and stopped machines; each number opens its machines.
class MachineCountTiles extends StatelessWidget {
  /// Null while loading.
  final List<MachineModel>? machines;
  const MachineCountTiles({super.key, required this.machines});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final ids = {...?machines?.map((m) => m.id)};
    final running = machines?.where(isMachineRunning).length;
    Widget tile(String key, int? count, String label, IconData icon, Color tone, bool wantRunning) => Expanded(
          child: StatTile(
            key: Key(key),
            value: count?.toString() ?? '—',
            label: label,
            icon: icon,
            tone: tone,
            onTap: () => homeOpen(
              context,
              MachineListScreen(title: label, where: (m) => ids.contains(m.id) && isMachineRunning(m) == wantRunning),
            ),
          ),
        );
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        tile('home_running_tile', running, isAr ? 'ماكينات شغالة' : 'Running machines', Icons.check_circle_rounded,
            colors.success, true),
        const SizedBox(width: AppSpace.xs),
        tile('home_stopped_tile', running == null ? null : machines!.length - running,
            isAr ? 'ماكينات واقفة' : 'Stopped machines', Icons.warning_amber_rounded, colors.danger, false),
      ]),
    );
  }
}

/// The machines of each department as solid blocks, two departments to a line.
class DepartmentMap extends StatelessWidget {
  final List<MachineModel> machines;

  /// Department codes that come first.
  final List<String> order;
  const DepartmentMap({super.key, required this.machines, this.order = const []});

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<MachineModel>>{};
    for (final m in machines) {
      groups.putIfAbsent(m.effectiveDepartmentCode, () => []).add(m);
    }
    final codes = [
      ...order.where(groups.containsKey),
      ...groups.keys.where((c) => !order.contains(c)),
    ];
    final ids = {for (final m in machines) m.id};
    Widget block(String code) {
      final name = DepartmentCatalog.labelFor(code, isArabic: context.isArabic);
      return DepartmentBlocks(
        key: Key('dept_card_$code'),
        name: name,
        machines: groups[code]!,
        onTap: () => homeOpen(
          context,
          MachineListScreen(title: name, where: (m) => m.effectiveDepartmentCode == code && ids.contains(m.id)),
        ),
      );
    }

    return Column(children: [
      for (var i = 0; i < codes.length; i += 2)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpace.xs),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: block(codes[i])),
              if (i + 1 < codes.length) ...[
                const SizedBox(width: AppSpace.xs),
                Expanded(child: block(codes[i + 1])),
              ],
            ]),
          ),
        ),
    ]);
  }
}

/// A short list of reports that need this user now. Hidden when there are none.
class HomeWorkOrderList extends StatelessWidget {
  static const int _maxRows = 4;

  final String title;
  final List<WorkOrderModel> orders;
  final Map<String, MachineModel> machineById;
  final MyWorkTab tab;
  final Set<WorkOrderStatus>? statuses;
  final bool ownDepartmentsOnly;
  const HomeWorkOrderList({
    super.key,
    required this.title,
    required this.orders,
    required this.machineById,
    required this.tab,
    this.statuses,
    this.ownDepartmentsOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    if (orders.isEmpty) return const SizedBox.shrink();
    final brightness = Theme.of(context).brightness;
    final user = context.watch<AuthCubit>().currentUser;
    final mayAssign = user != null && canAssignOrders(user);
    final sorted = [...orders]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionHeader(
          title: title,
          count: orders.length,
          actionLabel: orders.length > _maxRows ? (context.isArabic ? 'عرض الكل' : 'View all') : null,
          onAction: orders.length > _maxRows
              ? () => homeOpen(
                    context,
                    WorkOrdersListScreen(
                      initialTab: tab,
                      breakdownsOnly: true,
                      statuses: statuses,
                      ownDepartmentsOnly: ownDepartmentsOnly,
                    ),
                  )
              : null,
        ),
        for (final wo in sorted.take(_maxRows))
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xs),
            child: RecordRow(
              key: Key('home_wo_${wo.id}'),
              code: woNumber(wo, machineById[wo.machineId]?.code),
              icon: isoForWorkOrder(wo),
              title: wo.title,
              titleMaxLines: 1,
              accentColor: PriorityStyle.of(wo.priority, brightness: brightness).fg,
              badges: [StatusChip.workOrder(context, wo.status, compact: true)],
              trailing: tab != MyWorkTab.requests || !mayAssign
                  ? null
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      if (canExecuteRepairs(user) && !isOtherTrade(wo, user))
                        AppButton.tonal(
                          key: Key('home_start_${wo.id}'),
                          label: context.isArabic ? 'ابدأ' : 'Start',
                          onPressed: () async {
                            final navigator = Navigator.of(context);
                            if (await startRepairNow(context, wo, user)) {
                              navigator.push(MaterialPageRoute<void>(builder: (_) => WorkOrderDetailScreen(workOrder: wo)));
                            }
                          },
                        ),
                      if (AppConfig.instance.technicianAssign)
                      IconButton(
                        key: Key('home_assign_${wo.id}'),
                        tooltip: context.isArabic ? 'وزّع على فني' : 'Give to a technician',
                        icon: const Icon(Icons.person_add_alt_1_rounded),
                        onPressed: () => AssignTechnicianDialog.show(context, wo),
                      ),
                    ]),
              onTap: () => homeOpen(context, WorkOrderDetailScreen(workOrder: wo)),
            ),
          ),
      ]),
    );
  }
}

/// The other things this person may do, as the admin allows: internal stops,
/// requests (workshops, forklifts...) and attendance.
class HomeUpcomingRow extends StatelessWidget {
  /// The built-in rule for internal stops, used until the admin's settings arrive.
  final bool internalStops;

  /// For a home without the big report button.
  final bool stopReport;
  const HomeUpcomingRow({super.key, required this.internalStops, this.stopReport = false});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final config = AppConfig.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([config, MyAnswers.instance]),
      builder: (context, _) {
        final stops = config.internalStops;
        final answers = MyAnswers.instance.count;
        final items = [
          // An admin may answer for others too; the number is only their own.
          if (MyAnswers.instance.items.isNotEmpty)
            HomeShortcut(
              key: const Key('home_my_answers_btn'),
              icon: Icons.verified_rounded,
              label: isAr ? 'مستني ردي' : 'Waiting for me',
              badge: answers,
              tone: colors.accent,
              onTap: () => homeOpen(context, const MyAnswersScreen()),
            ),
          if (stops != 'off' && config.can('stop_log', orElse: internalStops))
            HomeShortcut(
              key: const Key('home_internal_stop_btn'),
              icon: Icons.timer_outlined,
              label: isAr ? 'توقف داخلي' : 'Internal stop',
              tag: stops == 'trial' ? (isAr ? 'تجريبي' : 'Trial') : null,
              tone: colors.warning,
              onTap: () => homeOpen(context, const InternalStopScreen()),
            ),
          if (stopReport && config.can('page_report', orElse: true))
            HomeShortcut(
              key: const Key('home_stop_report_btn'),
              icon: Icons.bar_chart_rounded,
              label: isAr ? 'التقرير' : 'Report',
              onTap: () => homeOpen(context, const StopReportScreen()),
            ),
          if (config.can('order_assign', orElse: false) || config.can('order_execute', orElse: false) || stopReport)
            HomeShortcut(
              key: const Key('home_shift_btn'),
              icon: Icons.groups_2_rounded,
              label: isAr ? 'الوردية' : 'The shift',
              onTap: () => homeOpen(context, const ShiftScreen()),
            ),
          if (config.can('page_pm', orElse: false))
            HomeShortcut(
              key: const Key('home_preventive_btn'),
              icon: Icons.event_rounded,
              label: isAr ? 'الوقائية' : 'Preventive',
              onTap: () => homeOpen(context, const PreventiveScreen()),
            ),
          if (config.can('page_parts', orElse: false))
            HomeShortcut(
              key: const Key('home_store_btn'),
              icon: Icons.inventory_2_rounded,
              label: isAr ? 'المخزن' : 'Store',
              onTap: () => homeOpen(context, const StockScreen()),
            ),
          if (config.requestsOpen && config.can('page_requests', orElse: false))
            HomeShortcut(
              key: const Key('home_requests_btn'),
              icon: Icons.hardware_rounded,
              label: isAr ? 'الطلبات' : 'Requests',
              onTap: () => homeOpen(context, const RequestsScreen()),
            ),
          if (config.showAttendance)
            HomeShortcut(
              key: const Key('home_attendance_btn'),
              icon: Icons.groups_rounded,
              label: isAr ? 'الحضور' : 'Attendance',
              tag: config.attendanceOnTrial ? (isAr ? 'مبدئي' : 'Draft') : null,
              onTap: () => homeOpen(context, const AttendanceScreen()),
            ),
        ];
        if (items.isEmpty) return const SizedBox.shrink();
        return Padding(padding: const EdgeInsets.only(top: AppSpace.xs), child: HomeShortcutRow(items: items));
      },
    );
  }
}

import 'package:flutter/material.dart';

import '../../../../../core/config/feature_flags.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/status_styles.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../assets/domain/models/machine_model.dart';
import '../../../../assets/presentation/screens/machine_list_screen.dart';
import '../../../../facility_requests/data/facility_repository.dart';
import '../../../../facility_requests/presentation/screens/facility_request_screen.dart';
import '../../../../machine_reports/presentation/screens/internal_stop_screen.dart';
import '../../../../machine_reports/presentation/screens/stop_report_screen.dart';
import '../../../../work_orders/domain/logic/my_work_filter.dart';
import '../../../../work_orders/domain/logic/work_order_code.dart';
import '../../../../work_orders/domain/models/work_order_model.dart';
import '../../../../work_orders/presentation/screens/create_repair_request_screen.dart';
import '../../../../work_orders/presentation/screens/work_order_detail_screen.dart';
import '../../../../work_orders/presentation/screens/work_orders_list_screen.dart';
import 'home_kit.dart';

void homeOpen(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));

/// The same four numbers for every lead: new, being worked on, waiting to be
/// closed, late. Each opens exactly the breakdowns it counts.
class WorkStageTiles extends StatelessWidget {
  /// The breakdowns of the user's machines; null while loading.
  final List<WorkOrderModel>? breakdowns;
  const WorkStageTiles({super.key, required this.breakdowns});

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
              onTap: () => homeOpen(context, WorkOrdersListScreen(initialTab: tab, breakdownsOnly: true)),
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
    return Row(children: [
      Expanded(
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
      const SizedBox(width: AppSpace.xs),
      Expanded(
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

/// A short list of reports that need this user now. Hidden when there are none.
class HomeWorkOrderList extends StatelessWidget {
  static const int _maxRows = 4;

  final String title;
  final List<WorkOrderModel> orders;
  final Map<String, MachineModel> machineById;
  final MyWorkTab tab;
  const HomeWorkOrderList({
    super.key,
    required this.title,
    required this.orders,
    required this.machineById,
    required this.tab,
  });

  @override
  Widget build(BuildContext context) {
    if (orders.isEmpty) return const SizedBox.shrink();
    final brightness = Theme.of(context).brightness;
    final sorted = [...orders]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionHeader(
          title: title,
          count: orders.length,
          actionLabel: orders.length > _maxRows ? (context.isArabic ? 'عرض الكل' : 'View all') : null,
          onAction: orders.length > _maxRows
              ? () => homeOpen(context, WorkOrdersListScreen(initialTab: tab, breakdownsOnly: true))
              : null,
        ),
        for (final wo in sorted.take(_maxRows))
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xs),
            child: RecordRow(
              key: Key('home_wo_${wo.id}'),
              code: woNumber(wo, machineById[wo.machineId]?.code),
              title: wo.title,
              titleMaxLines: 1,
              accentColor: PriorityStyle.of(wo.priority, brightness: brightness).fg,
              badges: [StatusChip.workOrder(context, wo.status, compact: true)],
              onTap: () => homeOpen(context, WorkOrderDetailScreen(workOrder: wo)),
            ),
          ),
      ]),
    );
  }
}

/// What is not final yet, kept together at the bottom of the page: internal
/// stops on trial (production only), forklift and AC coming soon.
class HomeUpcomingRow extends StatelessWidget {
  final bool internalStops;
  const HomeUpcomingRow({super.key, required this.internalStops});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    const open = FeatureFlags.facilityRequests;
    final soon = open ? null : (isAr ? 'قريباً' : 'Soon');
    return HomeShortcutRow(items: [
      if (internalStops)
        HomeShortcut(
          key: const Key('home_internal_stop_btn'),
          icon: Icons.timer_outlined,
          label: isAr ? 'توقف داخلي' : 'Internal stop',
          tag: isAr ? 'تجريبي' : 'Trial',
          tone: colors.warning,
          onTap: () => homeOpen(context, const InternalStopScreen()),
        ),
      HomeShortcut(
        key: const Key('home_forklift_btn'),
        icon: Icons.local_shipping_rounded,
        label: isAr ? 'فورك ليفت' : 'Forklift',
        tag: soon,
        onTap: open ? () => homeOpen(context, const FacilityRequestScreen(kind: FacilityKind.forklift)) : null,
      ),
      HomeShortcut(
        key: const Key('home_ac_btn'),
        icon: Icons.ac_unit_rounded,
        label: isAr ? 'تكييف' : 'AC',
        tag: soon,
        onTap: open ? () => homeOpen(context, const FacilityRequestScreen(kind: FacilityKind.ac)) : null,
      ),
    ]);
  }
}

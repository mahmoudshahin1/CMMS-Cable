import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../assets/domain/enums/department_type.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../assets/presentation/screens/qr_machine_scanner_screen.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../auth/presentation/screens/settings_screen.dart';
import '../../../auth/presentation/widgets/role_guard.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/logic/my_work_filter.dart';
import '../../domain/models/work_order_model.dart';
import '../cubit/work_order_cubit.dart';
import '../cubit/work_order_state.dart';
import '../widgets/work_order_empty_state.dart';
import '../widgets/work_order_filter_bar.dart';
import '../widgets/work_order_list_card.dart';
import '../widgets/work_order_scope_banner.dart';
import 'create_repair_request_screen.dart';
import '../widgets/wo_visuals.dart';

/// Screen displaying filtered, scoped industrial Work Orders.
class WorkOrdersListScreen extends StatefulWidget {
  final bool assignedOnly;
  final String? initialMachineCode;

  const WorkOrdersListScreen({
    super.key,
    this.assignedOnly = false,
    this.initialMachineCode,
  });

  @override
  State<WorkOrdersListScreen> createState() => _WorkOrdersListScreenState();
}

class _WorkOrdersListScreenState extends State<WorkOrdersListScreen> {
  WorkOrderStatus? _statusFilter;
  MyWorkTab _selectedTab = MyWorkTab.all;
  String? _machineCodeFilter;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  late bool _onlyMyTasks;
  Map<String, ({int photos, int comments})> _engagement = const {};

  @override
  void initState() {
    super.initState();
    _onlyMyTasks = widget.assignedOnly;
    _machineCodeFilter = widget.initialMachineCode;
    context.read<WorkOrderCubit>().loadWorkOrders();
    _loadEngagement();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _scanMachineForFilter() async {
    final code = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => const QrMachineScannerScreen(pickCodeOnly: true),
      ),
    );
    if (!mounted || code == null || code.trim().isEmpty) return;
    setState(() {
      _machineCodeFilter = code.trim();
    });
  }

  void _openStatusFilterSheet() {
    showCSheet<void>(
      context: context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            ctx.tr('my_work_filter_sheet_title'),
            style: TextStyle(
              color: cTitleColor(ctx),
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 12),
          WorkOrderFilterBar(
            selectedStatus: _statusFilter,
            onStatusChanged: (status) {
              setState(() => _statusFilter = status);
              Navigator.of(ctx).pop();
            },
          ),
        ],
      ),
    );
  }

  Future<void> _loadEngagement() async {
    try {
      final rows = await Supabase.instance.client
          .from('v_work_order_engagement')
          .select('work_order_id, photo_count, comment_count');
      if (!mounted) return;
      final map = <String, ({int photos, int comments})>{};
      for (final r in (rows as List)) {
        final m = Map<String, dynamic>.from(r as Map);
        final id = m['work_order_id'] as String?;
        if (id != null) {
          map[id] = (
            photos: (m['photo_count'] as num?)?.toInt() ?? 0,
            comments: (m['comment_count'] as num?)?.toInt() ?? 0,
          );
        }
      }
      setState(() => _engagement = map);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: BlocBuilder<WorkOrderCubit, WorkOrderState>(
        builder: (context, state) {
          final currentUser = context.watch<AuthCubit>().currentUser;
          final isTech = currentUser?.role == UserRole.maintenanceTech;
          final isPlantManager = currentUser?.role == UserRole.plantManager;
          final isOperator = currentUser?.role == UserRole.operator;
          final userDept = currentUser?.department;
          final hasDeptScope =
              isOperator || (userDept != null && !isPlantManager);

          // Machine map for department lookups
          final machineState = context.watch<MachineCubit>().state;
          final Map<String, MachineModel> machineMap = {};
          if (machineState is MachineLoaded) {
            for (final m in machineState.allMachines) {
              machineMap[m.id] = m;
            }
          }

          List<WorkOrderModel> allOrders = [];
          if (state is WorkOrderLoaded) {
            allOrders = state.allWorkOrders;
          }

          // Strict Scoping: Tech / Dept / Plant Wide
          final List<WorkOrderModel> scopedOrders = (isTech || _onlyMyTasks)
              ? allOrders
                    .where((wo) => wo.assignedToTechnicianId == currentUser?.id)
                    .toList()
              : (hasDeptScope && userDept != null
                    ? allOrders
                          .where(
                            (wo) =>
                                machineMap[wo.machineId]?.department ==
                                userDept,
                          )
                          .toList()
                    : (isOperator ? <WorkOrderModel>[] : allOrders));

          final pendingAssignments = isTech
              ? scopedOrders
                    .where((wo) => wo.status == WorkOrderStatus.assigned)
                    .toList()
              : <WorkOrderModel>[];

          final isSupervisor =
              currentUser?.role == UserRole.maintenanceSupervisor ||
              currentUser?.role == UserRole.productionSupervisor ||
              currentUser?.role == UserRole.plantManager;
          final machineLookup = <String, ({String code, String name})>{
            for (final entry in machineMap.entries)
              entry.key: (code: entry.value.code, name: entry.value.name),
          };
          final now = DateTime.now();

          List<WorkOrderModel> filteredList = [];
          if (state is WorkOrderLoaded) {
            filteredList = filterMyWork(
              scopedOrders,
              tab: _selectedTab,
              query: _searchQuery,
              now: now,
              isSupervisor: isSupervisor,
              machinesById: machineLookup,
            );

            if (_machineCodeFilter != null && _machineCodeFilter!.isNotEmpty) {
              final target = _machineCodeFilter!.toLowerCase();
              filteredList = filteredList.where((wo) {
                final m = machineMap[wo.machineId];
                return wo.machineId.toLowerCase() == target ||
                    (m?.code.toLowerCase() == target);
              }).toList();
            }

            if (_statusFilter != null) {
              filteredList = filteredList
                  .where((wo) => wo.status == _statusFilter)
                  .toList();
            }

            filteredList.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          }

          int countOf(bool Function(WorkOrderStatus s) test) =>
              scopedOrders.where((wo) => test(wo.status)).length;
          final statNew = countOf((s) => s == WorkOrderStatus.open);
          final statAssigned = countOf((s) => s == WorkOrderStatus.assigned);
          final statRepair = countOf((s) => s == WorkOrderStatus.inProgress);
          final statDone = countOf(
            (s) =>
                s == WorkOrderStatus.completed ||
                s == WorkOrderStatus.verified ||
                s == WorkOrderStatus.verifiedClosed,
          );

          return Column(
            children: [
              WoHeader(
                title: context.tr('wo_screen_title'),
                actions: [
                  RoleGuard(
                    allowedRoles: const [
                      UserRole.operator,
                      UserRole.maintenanceSupervisor,
                    ],
                    child: WoHeaderAction(
                      icon: Icons.add_rounded,
                      tooltip: context.tr('new_breakdown_tooltip'),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const CreateRepairRequestScreen(),
                          ),
                        );
                      },
                    ),
                  ),
                  _buildMenu(context),
                ],
                bottom: CGlassStatRow(
                  stats: [
                    (value: '$statNew', label: context.tr('cwo_stat_new')),
                    (
                      value: '$statAssigned',
                      label: context.tr('cwo_st_assigned'),
                    ),
                    (
                      value: '$statRepair',
                      label: context.tr('cwo_st_inProgress'),
                    ),
                    (value: '$statDone', label: context.tr('cwo_stat_done')),
                  ],
                ),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async =>
                      context.read<WorkOrderCubit>().loadWorkOrders(),
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverPersistentHeader(
                        pinned: true,
                        delegate: _PinnedSearchAndTabsDelegate(
                          backgroundColor: Theme.of(
                            context,
                          ).scaffoldBackgroundColor,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: SizedBox(
                                        height: 46,
                                        child: TextField(
                                          key: const Key(
                                            'my_work_search_field',
                                          ),
                                          controller: _searchController,
                                          onChanged: (v) => setState(
                                            () => _searchQuery = v,
                                          ),
                                          style: TextStyle(
                                            color: cTitleColor(context),
                                            fontSize: 13.5,
                                          ),
                                          decoration:
                                              cInputDecoration(
                                                context,
                                                hint: context.tr(
                                                  'my_work_search_hint',
                                                ),
                                                prefixIcon:
                                                    Icons.search_rounded,
                                              ).copyWith(
                                                contentPadding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 10,
                                                    ),
                                                suffixIcon:
                                                    _searchQuery.isNotEmpty
                                                    ? IconButton(
                                                        icon: const Icon(
                                                          Icons.close_rounded,
                                                          size: 18,
                                                        ),
                                                        onPressed: () =>
                                                            setState(() {
                                                              _searchController
                                                                  .clear();
                                                              _searchQuery = '';
                                                            }),
                                                      )
                                                    : null,
                                              ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    SizedBox(
                                      width: 46,
                                      height: 46,
                                      child: Material(
                                        color: CPalette.blue.withValues(
                                          alpha: 0.14,
                                        ),
                                        borderRadius: BorderRadius.circular(14),
                                        child: IconButton(
                                          key: const Key('my_work_qr_btn'),
                                          tooltip: context.tr(
                                            'my_work_qr_tooltip',
                                          ),
                                          icon: const Icon(
                                            Icons.qr_code_scanner_rounded,
                                            color: CPalette.sky,
                                          ),
                                          onPressed: _scanMachineForFilter,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    SizedBox(
                                      width: 46,
                                      height: 46,
                                      child: Material(
                                        color: _statusFilter != null
                                            ? CPalette.blue
                                            : CPalette.sky.withValues(
                                                alpha: 0.14,
                                              ),
                                        borderRadius: BorderRadius.circular(14),
                                        child: IconButton(
                                          key: const Key(
                                            'my_work_status_filter_btn',
                                          ),
                                          tooltip: context.tr(
                                            'my_work_filter_tooltip',
                                          ),
                                          icon: Icon(
                                            Icons.tune_rounded,
                                            color: _statusFilter != null
                                                ? Colors.white
                                                : CPalette.sky,
                                          ),
                                          onPressed: _openStatusFilterSheet,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                SizedBox(
                                  height: 38,
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                      children: [
                                        for (final entry in [
                                          (
                                            tab: MyWorkTab.all,
                                            key: 'my_work_tab_all',
                                            label: context.tr(
                                              'my_work_tab_all',
                                            ),
                                            color: CPalette.blue,
                                          ),
                                          (
                                            tab: MyWorkTab.requests,
                                            key: 'my_work_tab_requests',
                                            label: context.tr(
                                              'my_work_tab_requests',
                                            ),
                                            color: CPalette.high,
                                          ),
                                          (
                                            tab: MyWorkTab.active,
                                            key: 'my_work_tab_active',
                                            label: context.tr(
                                              'my_work_tab_active',
                                            ),
                                            color: CPalette.fixing,
                                          ),
                                          (
                                            tab: MyWorkTab.overdue,
                                            key: 'my_work_tab_overdue',
                                            label: context.tr(
                                              'my_work_tab_overdue',
                                            ),
                                            color: CPalette.critical,
                                          ),
                                        ])
                                          Padding(
                                            padding:
                                                const EdgeInsetsDirectional.only(
                                                  end: 8,
                                                ),
                                            child: CChip(
                                              key: Key(entry.key),
                                              label: entry.label,
                                              selected:
                                                  _selectedTab == entry.tab,
                                              selectedColor: entry.color,
                                              onTap: () => setState(
                                                () => _selectedTab = entry.tab,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (_machineCodeFilter != null &&
                          _machineCodeFilter!.isNotEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: InputChip(
                                key: const Key('my_work_machine_filter_chip'),
                                label: Text(
                                  context.trArgs('my_work_machine_chip', {
                                    'code': _machineCodeFilter!,
                                  }),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.5,
                                  ),
                                ),
                                backgroundColor: CPalette.blue,
                                deleteIconColor: Colors.white,
                                onDeleted: () =>
                                    setState(() => _machineCodeFilter = null),
                              ),
                            ),
                          ),
                        ),
                      SliverToBoxAdapter(
                        child: WorkOrderScopeBanner(
                          currentUser: currentUser,
                          scopedCount: scopedOrders.length,
                          allCount: allOrders.length,
                          pendingAssignmentsCount: pendingAssignments.length,
                        ),
                      ),
                      if (state is WorkOrderLoading)
                        const SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (state is WorkOrderError)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(
                            child: Text(
                              'Error: ${state.message}',
                              style: const TextStyle(
                                color: AppColors.downMaintenanceRed,
                              ),
                            ),
                          ),
                        )
                      else if (state is WorkOrderLoaded) ...[
                        if (filteredList.isEmpty)
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: WorkOrderEmptyState(
                              isTech: isTech,
                              hasDeptScope: hasDeptScope,
                              departmentName: userDept?.displayName,
                            ),
                          )
                        else
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                            sliver: SliverList(
                              delegate: SliverChildBuilderDelegate(
                                (context, index) {
                                  final wo = filteredList[index];
                                  final eng = _engagement[wo.id];
                                  return WorkOrderListCard(
                                    workOrder: wo,
                                    machine: machineMap[wo.machineId],
                                    photoCount: eng?.photos ?? 0,
                                    commentCount: eng?.comments ?? 0,
                                  );
                                },
                                childCount: filteredList.length,
                              ),
                            ),
                          ),
                      ] else
                        const SliverFillRemaining(
                          hasScrollBody: false,
                          child: Center(child: Text('Initialize Work Orders')),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildMenu(BuildContext context) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
      tooltip: context.tr('more_btn'),
      onSelected: (value) {
        if (value == 'refresh') {
          context.read<WorkOrderCubit>().loadWorkOrders();
        } else if (value == 'settings') {
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'refresh',
          child: Row(
            children: [
              const Icon(Icons.refresh_rounded, size: 20),
              const SizedBox(width: 8),
              Text(context.tr('refresh_btn')),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'settings',
          child: Row(
            children: [
              const Icon(Icons.settings_rounded, size: 20),
              const SizedBox(width: 8),
              Text(context.tr('settings_title')),
            ],
          ),
        ),
      ],
    );
  }
}

class _PinnedSearchAndTabsDelegate extends SliverPersistentHeaderDelegate {
  static const double _height = 114;

  final Color backgroundColor;
  final Widget child;

  const _PinnedSearchAndTabsDelegate({
    required this.backgroundColor,
    required this.child,
  });

  @override
  double get minExtent => _height;

  @override
  double get maxExtent => _height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Material(
      color: backgroundColor,
      elevation: overlapsContent ? 2 : 0,
      child: child,
    );
  }

  @override
  bool shouldRebuild(covariant _PinnedSearchAndTabsDelegate oldDelegate) => true;
}

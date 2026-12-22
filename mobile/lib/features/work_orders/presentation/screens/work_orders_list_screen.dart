import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../auth/presentation/widgets/role_guard.dart';
import '../../../../core/scope/factory_scope_cubit.dart';
import '../../../../core/widgets/factory_selector_bar.dart';
import '../../../../core/departments/department_catalog.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/scope/department_scope_cubit.dart';
import '../../../../core/scope/department_scope_toggle.dart';
import '../../../assets/domain/enums/department_type.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../assets/presentation/screens/qr_machine_scanner_screen.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../auth/presentation/cubit/auth_state.dart';
import '../../../auth/presentation/screens/settings_screen.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/enums/work_order_type.dart';
import '../../domain/logic/my_work_filter.dart';
import '../../domain/models/work_order_model.dart';
import '../cubit/work_order_cubit.dart';
import '../cubit/work_order_state.dart';
import '../widgets/global_open_forms_strip.dart';
import '../widgets/work_order_filter_bar.dart';
import '../widgets/work_order_list_card.dart';
import '../widgets/work_order_scope_banner.dart';
import 'create_repair_request_screen.dart';

/// The plain word for each stage, the same on the home pages, this list and the web.
String workStageLabel(BuildContext context, MyWorkTab tab) {
  final isAr = context.isArabic;
  return switch (tab) {
    MyWorkTab.all => isAr ? 'الكل' : 'All',
    MyWorkTab.requests => isAr ? 'جديدة' : 'New',
    MyWorkTab.active => isAr ? 'شغالين عليها' : 'In work',
    MyWorkTab.review => isAr ? 'مستنية تتقفل' : 'To close',
    MyWorkTab.overdue => isAr ? 'متأخرة' : 'Late',
  };
}

/// Work Orders list screen.
///
/// Uses [ScreenHeader.compact] (list screen per Section 9.2), a content-sized
/// search + QR + filter row, 4-tab [SegmentedTabs], [showAppSheet] for status &
/// department filters, and compact [WorkOrderListCard] rows.
class WorkOrdersListScreen extends StatefulWidget {
  final bool assignedOnly;
  final String? initialMachineCode;
  final MyWorkTab initialTab;

  /// Opened from a number that counts breakdowns: leave maintenance plans out.
  final bool breakdownsOnly;

  const WorkOrdersListScreen({
    super.key,
    this.assignedOnly = false,
    this.initialMachineCode,
    this.initialTab = MyWorkTab.all,
    this.breakdownsOnly = false,
  });

  @override
  State<WorkOrdersListScreen> createState() => _WorkOrdersListScreenState();
}

class _WorkOrdersListScreenState extends State<WorkOrdersListScreen> {
  final TextEditingController _searchController = TextEditingController();
  late MyWorkTab _selectedTab = widget.initialTab;
  late bool _breakdownsOnly = widget.breakdownsOnly;

  /// 'mechanical' or 'electrical'; a breakdown that is both shows under each.
  String? _specialtyFilter;
  WorkOrderStatus? _statusFilter;
  String? _departmentCodeFilter;
  String? _machineCodeFilter;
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

  void _openFilterSheet({required bool allowDepartmentFilter}) {
    WorkOrderStatus? tempStatus = _statusFilter;
    String? tempDeptCode = _departmentCodeFilter;
    String? tempSpecialty = _specialtyFilter;
    bool tempBreakdowns = _breakdownsOnly;

    showAppSheet<void>(
      context,
      title: context.tr('my_work_filter_sheet_title'),
      body: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final colors = CmmsColors.of(ctx);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                ctx.isArabic ? 'النوع' : 'Type',
                style: AppText.label(ctx).copyWith(color: colors.inkMuted),
              ),
              const SizedBox(height: AppSpace.xs),
              Wrap(spacing: AppSpace.xs, children: [
                for (final (key, label, breakdowns, specialty) in [
                  ('all', ctx.isArabic ? 'الكل' : 'All', false, null),
                  ('breakdown', ctx.isArabic ? 'كل الأعطال' : 'All breakdowns', true, null),
                  ('mechanical', ctx.isArabic ? 'ميكانيكا' : 'Mechanical', true, 'mechanical'),
                  ('electrical', ctx.isArabic ? 'كهرباء' : 'Electrical', true, 'electrical'),
                ])
                  ChoiceChip(
                    key: Key('wo_type_filter_$key'),
                    label: Text(label),
                    showCheckmark: false,
                    selected: tempBreakdowns == breakdowns && tempSpecialty == specialty,
                    onSelected: (_) => setSheetState(() {
                      tempBreakdowns = breakdowns;
                      tempSpecialty = specialty;
                    }),
                  ),
              ]),
              const SizedBox(height: AppSpace.sm),
              Text(
                ctx.isArabic ? 'الحالة' : 'Status',
                style: AppText.label(ctx).copyWith(color: colors.inkMuted),
              ),
              const SizedBox(height: AppSpace.sm),
              WorkOrderFilterBar(
                selectedStatus: tempStatus,
                onStatusChanged: (status) =>
                    setSheetState(() => tempStatus = status),
              ),
              if (allowDepartmentFilter) ...[
                const SizedBox(height: AppSpace.md),
                Text(
                  ctx.isArabic ? 'القسم' : 'Department',
                  style: AppText.label(ctx).copyWith(color: colors.inkMuted),
                ),
                const SizedBox(height: AppSpace.sm),
                Wrap(
                  spacing: AppSpace.xs + 2,
                  runSpacing: AppSpace.xs + 2,
                  children: [
                    ChoiceChip(
                      label: Text(ctx.tr('all_depts_filter')),
                      selected: tempDeptCode == null,
                      showCheckmark: false,
                      onSelected: (_) => setSheetState(() => tempDeptCode = null),
                    ),
                    for (final dept in DepartmentCatalog.getAll())
                      ChoiceChip(
                        label: Text(dept.localizedName(ctx.isArabic)),
                        selected: tempDeptCode?.toLowerCase() ==
                            dept.code.toLowerCase(),
                        showCheckmark: false,
                        onSelected: (_) =>
                            setSheetState(() => tempDeptCode = dept.code),
                      ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
      actions: [
        AppButton.outline(
          label: context.isArabic ? 'مسح' : 'Clear',
          onPressed: () {
            setState(() {
              _statusFilter = null;
              _departmentCodeFilter = null;
              _specialtyFilter = null;
              _breakdownsOnly = false;
            });
            Navigator.of(context).pop();
          },
        ),
        AppButton.primary(
          label: context.isArabic ? 'تطبيق' : 'Apply',
          onPressed: () {
            setState(() {
              _statusFilter = tempStatus;
              _departmentCodeFilter = tempDeptCode;
              _specialtyFilter = tempSpecialty;
              _breakdownsOnly = tempBreakdowns;
            });
            Navigator.of(context).pop();
          },
        ),
      ],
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
    } catch (_) {
      // Offline or unauthenticated test environment — counts stay hidden.
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final scope = DepartmentScopeCubit.maybeOf(context);
    final factoryScope = FactoryScopeCubit.maybeOf(context);
    final activeFactory = factoryScope?.state;
    final authState = context.watch<AuthCubit>().state;
    final currentUser = authState is Authenticated ? authState.user : null;
    final isTech = currentUser?.role == UserRole.maintenanceTech;
    final hasDeptScope = DepartmentScopeCubit.evalLockedToOwnDept(
      currentUser,
      showOther: scope?.state ?? false,
    );
    final userDept = currentUser?.department;
    final hasActiveFilters =
        _statusFilter != null || _departmentCodeFilter != null || _breakdownsOnly;

    return Scaffold(
      backgroundColor: colors.bg,
      body: BlocBuilder<WorkOrderCubit, WorkOrderState>(
        builder: (context, state) {
          final allOrders = state is WorkOrderLoaded
              ? state.allWorkOrders
              : <WorkOrderModel>[];

          final machineState = context.watch<MachineCubit>().state;
          final machineMap = <String, MachineModel>{};
          if (machineState is MachineLoaded) {
            for (final m in machineState.allMachines) {
              machineMap[m.id] = m;
            }
          }

          // Strict Scoping: Factory + Tech / Dept / Machine
          bool matchesActiveFactory(WorkOrderModel wo) {
            final m = machineMap[wo.machineId];
            if (m == null) return true;
            if (currentUser != null &&
                !currentUser.canAccessFactory(m.effectiveFactoryCode)) {
              return false;
            }
            if (activeFactory == null ||
                activeFactory == FactoryScopeCubit.allFactories) {
              return true;
            }
            return m.effectiveFactoryCode == activeFactory;
          }

          final List<WorkOrderModel> scopedOrders = ((isTech || _onlyMyTasks)
              ? allOrders
                  .where((wo) => wo.assignedToTechnicianId == currentUser?.id)
                  .toList()
              : (hasDeptScope && currentUser != null
                  ? allOrders.where((wo) {
                      final m = machineMap[wo.machineId];
                      if (m == null) return false;
                      return currentUser.canActOnMachine(m);
                    }).toList()
                  : allOrders))
              .where(matchesActiveFactory)
              .toList();

          final pendingAssignments = isTech
              ? scopedOrders
                  .where((wo) => wo.status == WorkOrderStatus.assigned)
                  .toList()
              : <WorkOrderModel>[];

          final isSupervisor =
              (currentUser?.role.isMaintenanceLead ?? false) ||
              (currentUser?.role.isProductionLead ?? false) ||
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

            if (_breakdownsOnly) {
              filteredList = filteredList
                  .where((wo) =>
                      wo.type == WorkOrderType.breakdown &&
                      (_specialtyFilter == null ||
                          wo.failureCategories.contains(_specialtyFilter)))
                  .toList();
            }

            if (_statusFilter != null) {
              filteredList = filteredList
                  .where((wo) => wo.status == _statusFilter)
                  .toList();
            }

            if (_departmentCodeFilter != null) {
              final targetDept = _departmentCodeFilter!.toLowerCase();
              filteredList = filteredList
                  .where(
                    (wo) =>
                        machineMap[wo.machineId]
                            ?.effectiveDepartmentCode
                            .toLowerCase() ==
                        targetDept,
                  )
                  .toList();
            }

            filteredList.sort((a, b) => b.createdAt.compareTo(a.createdAt));
          }

          return Column(
            children: [
              ScreenHeader.compact(
                title: context.tr('wo_screen_title'),
                actions: [
                  const GlobalOpenFormsStrip(
                    compact: true,
                    onDarkHeader: false,
                  ),
                  RoleGuard(
                    allowedRoles: const [
                      UserRole.operator,
                      // Production supervisors report from their machine
                      // list on Home (one tap on the machine).
                      UserRole.productionEngineer,
                      UserRole.maintenanceSupervisor,
                      UserRole.maintenanceEngineer,
                      UserRole.plantManager,
                    ],
                    child: IconButton(
                      icon: Icon(Icons.add_rounded, color: colors.brand),
                      tooltip: context.tr('new_breakdown_tooltip'),
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: () {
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
              ),
              const FactorySelectorBar(),
              // Content-sized search + QR + filter + 4-tab SegmentedTabs
              Container(
                color: colors.surface,
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.sm,
                  AppSpace.xs,
                  AppSpace.sm,
                  AppSpace.xs,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: AppSearchField(
                            key: const Key('my_work_search_field'),
                            controller: _searchController,
                            hintText: context.tr('my_work_search_hint'),
                            onChanged: (v) => setState(() => _searchQuery = v),
                          ),
                        ),
                        const SizedBox(width: AppSpace.xs + 2),
                        Material(
                          color: colors.surfaceAlt,
                          borderRadius: AppRadius.mdAll,
                          clipBehavior: Clip.antiAlias,
                          child: IconButton(
                            key: const Key('my_work_qr_btn'),
                            tooltip: context.tr('my_work_qr_tooltip'),
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            icon: Icon(
                              Icons.qr_code_scanner_rounded,
                              color: colors.brand,
                            ),
                            onPressed: _scanMachineForFilter,
                          ),
                        ),
                        const SizedBox(width: AppSpace.xs + 2),
                        Material(
                          color: hasActiveFilters
                              ? colors.brand
                              : colors.surfaceAlt,
                          borderRadius: AppRadius.mdAll,
                          clipBehavior: Clip.antiAlias,
                          child: IconButton(
                            key: const Key('my_work_status_filter_btn'),
                            tooltip: context.tr('my_work_filter_tooltip'),
                            constraints: const BoxConstraints(
                              minWidth: 48,
                              minHeight: 48,
                            ),
                            icon: Icon(
                              Icons.tune_rounded,
                              color: hasActiveFilters
                                  ? colors.onBrand
                                  : colors.brand,
                            ),
                            onPressed: () => _openFilterSheet(
                              allowDepartmentFilter: !hasDeptScope && !isTech,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpace.xs),
                    SegmentedTabs<MyWorkTab>(
                      selected: _selectedTab,
                      scrollable: true,
                      onChanged: (tab) => setState(() => _selectedTab = tab),
                      items: [
                        SegmentedTabItem(
                          key: const Key('my_work_tab_all'),
                          value: MyWorkTab.all,
                          label: context.tr('my_work_tab_all'),
                        ),
                        SegmentedTabItem(
                          key: const Key('my_work_tab_requests'),
                          value: MyWorkTab.requests,
                          label: isSupervisor
                              ? workStageLabel(context, MyWorkTab.requests)
                              : context.tr('my_work_tab_requests'),
                        ),
                        SegmentedTabItem(
                          key: const Key('my_work_tab_active'),
                          value: MyWorkTab.active,
                          label: workStageLabel(context, MyWorkTab.active),
                        ),
                        SegmentedTabItem(
                          key: const Key('my_work_tab_review'),
                          value: MyWorkTab.review,
                          label: workStageLabel(context, MyWorkTab.review),
                        ),
                        SegmentedTabItem(
                          key: const Key('my_work_tab_overdue'),
                          value: MyWorkTab.overdue,
                          label: workStageLabel(context, MyWorkTab.overdue),
                        ),
                      ],
                    ),
                    if (_breakdownsOnly) ...[
                      const SizedBox(height: AppSpace.xs),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: InputChip(
                          key: const Key('my_work_type_chip'),
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            switch (_specialtyFilter) {
                              'mechanical' => context.isArabic ? 'أعطال ميكانيكا' : 'Mechanical breakdowns',
                              'electrical' => context.isArabic ? 'أعطال كهرباء' : 'Electrical breakdowns',
                              _ => context.isArabic ? 'أعطال بس' : 'Breakdowns only',
                            },
                            style: AppText.caption(context, color: colors.brand),
                          ),
                          backgroundColor: colors.brand.withValues(alpha: 0.1),
                          deleteIconColor: colors.brand,
                          side: BorderSide.none,
                          onDeleted: () => setState(() {
                            _breakdownsOnly = false;
                            _specialtyFilter = null;
                          }),
                        ),
                      ),
                    ],
                    if (_machineCodeFilter != null &&
                        _machineCodeFilter!.isNotEmpty) ...[
                      const SizedBox(height: AppSpace.xs + 2),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: InputChip(
                          key: const Key('my_work_machine_filter_chip'),
                          label: Text(
                            context.trArgs('my_work_machine_chip', {
                              'code': _machineCodeFilter!,
                            }),
                            style: AppText.caption(context).copyWith(
                              color: colors.onBrand,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          backgroundColor: colors.brand,
                          deleteIconColor: colors.onBrand,
                          onDeleted: () =>
                              setState(() => _machineCodeFilter = null),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Divider(height: 1, color: colors.border),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async {
                    await context.read<WorkOrderCubit>().loadWorkOrders();
                    await _loadEngagement();
                  },
                  child: _buildBody(
                    context,
                    state: state,
                    currentUser: currentUser,
                    scopedOrders: scopedOrders,
                    allOrders: allOrders,
                    pendingAssignments: pendingAssignments,
                    filteredList: filteredList,
                    machineMap: machineMap,
                    isTech: isTech,
                    hasDeptScope: hasDeptScope,
                    userDept: userDept,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required WorkOrderState state,
    required dynamic currentUser,
    required List<WorkOrderModel> scopedOrders,
    required List<WorkOrderModel> allOrders,
    required List<WorkOrderModel> pendingAssignments,
    required List<WorkOrderModel> filteredList,
    required Map<String, MachineModel> machineMap,
    required bool isTech,
    required bool hasDeptScope,
    required DepartmentType? userDept,
  }) {
    if (state is WorkOrderLoading) {
      return const LoadingView(itemCount: 5);
    }

    if (state is WorkOrderError) {
      return ErrorView(
        message: state.message,
        onRetry: () => context.read<WorkOrderCubit>().loadWorkOrders(),
      );
    }

    if (state is! WorkOrderLoaded) {
      return const LoadingView(itemCount: 4);
    }

    if (filteredList.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(AppSpace.sm),
        children: [
          const DepartmentScopeToggle(),
          WorkOrderScopeBanner(
            currentUser: currentUser,
            scopedCount: scopedOrders.length,
            allCount: allOrders.length,
            pendingAssignmentsCount: pendingAssignments.length,
          ),
          const SizedBox(height: AppSpace.lg),
          EmptyView(
            icon: Icons.assignment_turned_in_outlined,
            title: context.isArabic
                ? 'لا توجد أوامر صيانة مطابقة'
                : 'No matching work orders',
            subtitle: context.isArabic
                ? 'جرّب تغيير التبويب أو مسح الفلاتر'
                : 'Try switching tabs or clearing filters',
          ),
        ],
      );
    }

    return AppEntrance(
      child: CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.sm,
              AppSpace.xs,
              AppSpace.sm,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const DepartmentScopeToggle(),
                WorkOrderScopeBanner(
                  currentUser: currentUser,
                  scopedCount: scopedOrders.length,
                  allCount: allOrders.length,
                  pendingAssignmentsCount: pendingAssignments.length,
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.sm,
            0,
            AppSpace.sm,
            AppSpace.lg,
          ),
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
      ],
    ),
    );
  }

  Widget _buildMenu(BuildContext context) {
    final colors = CmmsColors.of(context);
    return PopupMenuButton<String>(
      icon: Icon(Icons.more_vert_rounded, color: colors.ink),
      tooltip: context.tr('more_btn'),
      onSelected: (value) {
        if (value == 'refresh') {
          context.read<WorkOrderCubit>().loadWorkOrders();
        } else if (value == 'settings') {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const SettingsScreen()),
          );
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'refresh',
          child: Row(
            children: [
              const Icon(Icons.refresh_rounded, size: 20),
              const SizedBox(width: AppSpace.sm),
              Text(context.tr('refresh_btn')),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'settings',
          child: Row(
            children: [
              const Icon(Icons.settings_rounded, size: 20),
              const SizedBox(width: AppSpace.sm),
              Text(context.tr('settings_title')),
            ],
          ),
        ),
      ],
    );
  }
}

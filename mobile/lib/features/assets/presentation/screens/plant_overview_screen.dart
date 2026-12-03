import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubit/machine_cubit.dart';
import '../widgets/overview/plant_department_filter_bar.dart';
import '../widgets/overview/plant_department_scope_banner.dart';
import '../widgets/overview/plant_machine_sliver_grid.dart';
import '../widgets/overview/plant_overview_header_bar.dart';
import 'machine_detail_screen.dart';
import '../../../work_orders/presentation/screens/create_repair_request_screen.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/sync/manager/sync_manager.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/presentation/widgets/role_guard.dart';
import '../../../../core/widgets/c_kit.dart';

/// Main plant operations dashboard displaying machines, status KPIs, and quick breakdown reporting.
class PlantOverviewScreen extends StatelessWidget {
  const PlantOverviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                await getIt<SyncManager>().syncAll(forceFullPull: true);
                if (context.mounted) {
                  await context
                      .read<MachineCubit>()
                      .loadMachines(forceRemote: true, silent: true);
                }
              },
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  const SliverToBoxAdapter(child: PlantOverviewHeaderBar()),
                  const SliverToBoxAdapter(child: PlantDepartmentScopeBanner()),
                  const SliverToBoxAdapter(child: SizedBox(height: 14)),
                  const SliverToBoxAdapter(child: PlantDepartmentFilterBar()),
                  const SliverToBoxAdapter(child: SizedBox(height: 8)),
                  PlantMachineSliverGrid(
                    onReportDowntime: (machine) {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              MachineDetailScreen(machineCode: machine.code),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          RoleGuard(
            allowedRoles: const [
              UserRole.operator,
              UserRole.maintenanceSupervisor,
            ],
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: CGradientButton(
                  label: context.tr('pf_quick_report'),
                  icon: Icons.warning_amber_rounded,
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const CreateRepairRequestScreen(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

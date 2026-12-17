import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/scope/department_scope_toggle.dart';
import '../../../../core/widgets/factory_selector_bar.dart';
import '../../../../core/sync/manager/sync_manager.dart';
import '../../../work_orders/presentation/screens/create_repair_request_screen.dart';
import '../cubit/machine_cubit.dart';
import '../widgets/overview/plant_department_filter_bar.dart';
import '../widgets/overview/plant_department_scope_banner.dart';
import '../widgets/overview/plant_machine_sliver_grid.dart';
import '../widgets/overview/plant_overview_header_bar.dart';

/// Main plant operations dashboard displaying machines, status KPIs, and
/// permission-gated breakdown reporting.
class PlantOverviewScreen extends StatelessWidget {
  const PlantOverviewScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return Scaffold(
      backgroundColor: colors.bg,
      body: RefreshIndicator(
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
            const SliverToBoxAdapter(child: FactorySelectorBar()),
            const SliverToBoxAdapter(child: PlantDepartmentScopeBanner()),
            const SliverToBoxAdapter(
              child: DepartmentScopeToggle(
                padding: EdgeInsets.fromLTRB(AppSpace.md, AppSpace.sm, AppSpace.md, 0),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: AppSpace.sm)),
            const SliverToBoxAdapter(child: PlantDepartmentFilterBar()),
            const SliverToBoxAdapter(child: SizedBox(height: AppSpace.xs)),
            PlantMachineSliverGrid(
              onReportDowntime: (machine) {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        CreateRepairRequestScreen(initialMachine: machine),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

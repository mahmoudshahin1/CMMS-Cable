import 'package:flutter/material.dart';

import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../auth/domain/enums/user_role.dart';
import '../../../../auth/presentation/widgets/role_guard.dart';
import '../../../../work_orders/presentation/screens/create_repair_request_screen.dart';
import '../../screens/qr_machine_scanner_screen.dart';
import 'plant_factory_kpi_bar.dart';

/// Compact plant-floor header: title, QR / repair-request actions, and the
/// compact status-count summary strip.
class PlantOverviewHeaderBar extends StatelessWidget {
  const PlantOverviewHeaderBar({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return ScreenHeader.compact(
      title: context.tr('pf_title'),
      actions: [
        RoleGuard(
          allowedRoles: const [
            UserRole.operator,
            UserRole.productionSupervisor,
            UserRole.productionEngineer,
            UserRole.maintenanceSupervisor,
            UserRole.maintenanceEngineer,
            UserRole.plantManager,
          ],
          child: IconButton(
            tooltip: context.tr('repair_request_btn'),
            icon: Icon(Icons.add_task_rounded, color: colors.brand),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const CreateRepairRequestScreen(),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: context.tr('qr_scanner_title'),
          icon: Icon(Icons.qr_code_scanner_rounded, color: colors.ink),
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const QrMachineScannerScreen(),
            ),
          ),
        ),
      ],
      bottom: const PlantFactoryKpiBar(),
    );
  }
}

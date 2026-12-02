import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_brand_header.dart';
import '../../../../auth/domain/enums/user_role.dart';
import '../../../../auth/presentation/widgets/role_guard.dart';
import '../../../../work_orders/presentation/screens/create_repair_request_screen.dart';
import '../../screens/qr_machine_scanner_screen.dart';
import 'plant_factory_kpi_bar.dart';

/// Concept C plant-floor header: title, QR / repair-request actions and the
/// glass status-count tiles on the sky -> blue gradient.
class PlantOverviewHeaderBar extends StatelessWidget {
  const PlantOverviewHeaderBar({super.key});

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top;
    return CBrandHeader(
      padding: EdgeInsets.fromLTRB(18, topInset + 14, 18, 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('pf_title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              RoleGuard(
                allowedRoles: const [
                  UserRole.operator,
                  UserRole.maintenanceSupervisor,
                ],
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: _HeaderAction(
                    icon: Icons.add_task_rounded,
                    tooltip: context.tr('repair_request_btn'),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const CreateRepairRequestScreen(),
                      ),
                    ),
                  ),
                ),
              ),
              _HeaderAction(
                icon: Icons.qr_code_scanner_rounded,
                tooltip: context.tr('qr_scanner_title'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const QrMachineScannerScreen(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const PlantFactoryKpiBar(),
        ],
      ),
    );
  }
}

class _HeaderAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _HeaderAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.18),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, color: Colors.white, size: 22),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../../work_orders/domain/logic/order_rights.dart';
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
        if (canCreateOrders(context.watch<AuthCubit>().currentUser))
          IconButton(
            tooltip: context.tr('repair_request_btn'),
            icon: Icon(Icons.add_task_rounded, color: colors.brand),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const CreateRepairRequestScreen(),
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

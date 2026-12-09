import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../auth/domain/enums/user_role.dart';
import '../../../../auth/domain/models/user_model.dart';
import '../../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../../auth/presentation/cubit/auth_state.dart';
import '../../../../work_orders/presentation/screens/create_repair_request_screen.dart';
import '../../../../work_orders/presentation/screens/work_orders_list_screen.dart';
import '../../../domain/models/machine_model.dart';
import '../downtime_report_sheet.dart';
import '../production_update_sheet.dart';

/// Shared permission rule for reporting a breakdown / logging downtime on
/// [machine]: operators (for their own department only) and maintenance
/// supervisors. Reused across QR scanner, Factory Overview, and Machine Detail.
bool canReportMachineBreakdown(UserModel? user, MachineModel machine) {
  final isReporter = user != null &&
      (user.role.isProductionSide || user.role.isMaintenanceLead);
  final isOtherDept = user != null &&
      user.role.isProductionSide &&
      user.allDepartments.isNotEmpty &&
      !user.ownsDepartment(machine.department);
  return isReporter && !isOtherDept;
}

/// Action buttons for a scanned machine, shared by the scanner screen's
/// post-scan area and any machine action sheet.
class ScannedMachineActions extends StatelessWidget {
  final MachineModel machine;

  /// Pop the enclosing bottom sheet before navigating (used inside sheets).
  final bool closeSheetFirst;

  /// Only the two primary buttons (scanner screen).
  final bool compact;

  const ScannedMachineActions({
    super.key,
    required this.machine,
    this.closeSheetFirst = false,
    this.compact = false,
  });

  void _push(BuildContext context, WidgetBuilder builder) {
    final navigator = Navigator.of(context);
    if (closeSheetFirst) navigator.pop();
    navigator.push(MaterialPageRoute(builder: builder));
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return BlocBuilder<AuthCubit, AuthState>(
      builder: (context, state) {
        final user = state is Authenticated ? state.user : null;
        final isOtherDept = user != null &&
            user.role.isProductionSide &&
            user.allDepartments.isNotEmpty &&
            !user.ownsDepartment(machine.department);
        final canReport = canReportMachineBreakdown(user, machine);

        final maintenanceLog = AppButton.tonal(
          label: context.tr('qs_maint_log'),
          expanded: true,
          fitLabel: true,
          onPressed: () => _push(context, (_) => const WorkOrdersListScreen()),
        );

        final primary = ScannerButtonRow(
          children: [
            if (canReport)
              AppButton.primary(
                label: context.tr('qs_report_breakdown'),
                icon: Icons.warning_amber_rounded,
                expanded: true,
                fitLabel: true,
                onPressed: () => _push(
                  context,
                  (_) => CreateRepairRequestScreen(initialMachine: machine),
                ),
              ),
            maintenanceLog,
          ],
        );

        final canProduce = !compact && canRecordProduction(context, machine);
        final secondary = <Widget>[
          if (!compact && canReport)
            AppButton.tonal(
              label: context.tr('sm_log_downtime'),
              icon: Icons.timer_outlined,
              expanded: true,
              fitLabel: true,
              onPressed: () {
                final navigator = Navigator.of(context);
                if (closeSheetFirst) navigator.pop();
                DowntimeReportSheet.show(navigator.context, machine);
              },
            ),
          if (canProduce)
            AppButton.tonal(
              label: context.tr('sm_update_production'),
              icon: Icons.speed_rounded,
              expanded: true,
              fitLabel: true,
              onPressed: () => ProductionUpdateSheet.show(context, machine),
            ),
        ];

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isOtherDept) ...[
              Container(
                padding: const EdgeInsets.all(AppSpace.sm + 4),
                decoration: BoxDecoration(
                  color: colors.danger.withValues(alpha: 0.10),
                  borderRadius: AppRadius.mdAll,
                ),
                child: Row(
                  children: [
                    Icon(Icons.lock_rounded, color: colors.danger, size: 20),
                    const SizedBox(width: AppSpace.sm + 2),
                    Expanded(
                      child: Text(
                        context.tr('operator_machine_permission_denied'),
                        style: AppText.caption(context).copyWith(
                          color: colors.danger,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.sm + 2),
            ],
            primary,
            if (secondary.isNotEmpty) ...[
              const SizedBox(height: AppSpace.sm + 2),
              ScannerButtonRow(children: secondary),
            ],
          ],
        );
      },
    );
  }
}

/// Lays buttons side by side, or stacked when the width is too narrow for
/// their labels (small phones).
class ScannerButtonRow extends StatelessWidget {
  final List<Widget> children;

  const ScannerButtonRow({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = children.length > 1 && constraints.maxWidth < 340;
        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const SizedBox(height: AppSpace.sm + 2),
                children[i],
              ],
            ],
          );
        }
        return Row(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(width: AppSpace.sm + 2),
              Expanded(child: children[i]),
            ],
          ],
        );
      },
    );
  }
}

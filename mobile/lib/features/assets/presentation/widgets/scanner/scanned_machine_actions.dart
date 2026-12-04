import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';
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
  final isReporter = user?.role == UserRole.operator ||
      user?.role == UserRole.maintenanceSupervisor;
  final isOtherDept = user?.role == UserRole.operator &&
      user?.department != null &&
      machine.department != user!.department;
  return isReporter && !isOtherDept;
}

/// Action buttons for a scanned machine, shared by the scanned-machine sheet
/// and the scanner screen's bottom row.
///
/// * gradient "report breakdown" (operators / maintenance supervisors; an
///   operator is limited to machines of their own department),
/// * soft "maintenance log" (work orders list, visible to everyone),
/// * when [compact] is false: "log downtime" and "update production" as soft
///   secondary actions where the role allows.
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
    return BlocBuilder<AuthCubit, AuthState>(
      builder: (context, state) {
        final user = state is Authenticated ? state.user : null;
        final isOtherDept = user?.role == UserRole.operator &&
            user?.department != null &&
            machine.department != user!.department;
        final canReport = canReportMachineBreakdown(user, machine);

        final maintenanceLog = CSoftButton(
          label: context.tr('qs_maint_log'),
          onPressed: () => _push(context, (_) => const WorkOrdersListScreen()),
        );

        final primary = ScannerButtonRow(
          children: [
            if (canReport)
              CGradientButton(
                label: context.tr('qs_report_breakdown'),
                icon: Icons.warning_amber_rounded,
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
            CSoftButton(
              label: context.tr('sm_log_downtime'),
              icon: Icons.timer_outlined,
              height: 44,
              onPressed: () {
                final navigator = Navigator.of(context);
                if (closeSheetFirst) navigator.pop();
                DowntimeReportSheet.show(navigator.context, machine);
              },
            ),
          if (canProduce)
            CSoftButton(
              label: context.tr('sm_update_production'),
              icon: Icons.speed_rounded,
              height: 44,
              onPressed: () => ProductionUpdateSheet.show(context, machine),
            ),
        ];

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isOtherDept) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: CPalette.critical.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.lock_rounded,
                        color: CPalette.critical, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        context.tr('operator_machine_permission_denied'),
                        style: const TextStyle(
                          color: CPalette.critical,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            primary,
            if (secondary.isNotEmpty) ...[
              const SizedBox(height: 10),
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
                if (i > 0) const SizedBox(height: 10),
                children[i],
              ],
            ],
          );
        }
        return Row(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: children[i]),
            ],
          ],
        );
      },
    );
  }
}

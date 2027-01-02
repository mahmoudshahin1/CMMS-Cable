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
import '../../../../work_orders/domain/logic/order_rights.dart';
import '../../../../work_orders/presentation/screens/create_repair_request_screen.dart';
import '../../../../work_orders/presentation/screens/work_orders_list_screen.dart';
import '../../../domain/models/machine_model.dart';

/// Whoever the admin lets report, on a machine of theirs. Used by the scanner,
/// the plant floor and the machine page.
bool canReportMachineBreakdown(UserModel? user, MachineModel machine) =>
    canCreateOrders(user) && user!.canActOnMachine(machine);

/// Action buttons for a scanned machine, shared by the scanner screen's
/// post-scan area and any machine action sheet.
class ScannedMachineActions extends StatelessWidget {
  final MachineModel machine;

  /// Pop the enclosing bottom sheet before navigating (used inside sheets).
  final bool closeSheetFirst;

  const ScannedMachineActions({
    super.key,
    required this.machine,
    this.closeSheetFirst = false,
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
            !user.canActOnMachine(machine);
        final canReport = canReportMachineBreakdown(user, machine);

        final maintenanceLog = AppButton.tonal(
          label: context.tr('qs_maint_log'),
          expanded: true,
          fitLabel: true,
          onPressed: () => _push(context, (_) => WorkOrdersListScreen(initialMachineCode: machine.code)),
        );

        final primary = ScannerButtonRow(
          children: [
            if (canReport)
              AppButton.primary(
                label: canLogInternalStop(user, machine)
                    ? (context.isArabic ? 'بلّغ عن عطل أو توقف' : 'Report a fault or a stop')
                    : context.tr('qs_report_breakdown'),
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

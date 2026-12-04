import 'package:flutter/material.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../assets/domain/enums/department_type.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../domain/enums/work_order_type.dart';
import '../../domain/models/work_order_model.dart';
import 'wo_visuals.dart';

/// Compact summary header for the Work Order Detail screen.
///
/// Displays back navigation, WO number, machine code/name, title, status &
/// priority chips, and optional compact timer chips (no tall hero band).
class WorkOrderPriorityHeaderCard extends StatelessWidget {
  final WorkOrderModel workOrder;
  final MachineModel? machine;
  final List<Widget> timerChips;

  const WorkOrderPriorityHeaderCard({
    super.key,
    required this.workOrder,
    this.machine,
    this.timerChips = const [],
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final canPop = Navigator.of(context).canPop();
    final isArabic = context.isArabic;

    // Two lines so Latin codes and Arabic names never interleave in one
    // bidi run: identity (WO · machine) first, context (department · type)
    // second.
    final idLine = machine != null
        ? '${woNumber(workOrder.id)} · ${machine!.code} · ${machine!.name}'
        : '${woNumber(workOrder.id)} · ${context.trArgs('cwo_machine_fallback', {'id': workOrder.machineId})}';
    final contextLine = [
      if (machine != null) machine!.department.localizedName(isArabic),
      workOrder.type.localizedName(isArabic),
    ].join(' · ');

    return ScreenHeader.compact(
      title: workOrder.title,
      subtitle: '$idLine\n$contextLine',
      leading: canPop
          ? IconButton(
              icon: Icon(Icons.arrow_back_rounded, color: colors.ink),
              tooltip: MaterialLocalizations.of(context).backButtonTooltip,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: () => Navigator.of(context).maybePop(),
            )
          : null,
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: AppSpace.xs + 2,
            runSpacing: AppSpace.xs + 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusChip.workOrder(context, workOrder.status, compact: true),
              PriorityChip(priority: workOrder.priority, compact: true),
              ...timerChips,
            ],
          ),
          if (workOrder.description.trim().isNotEmpty) ...[
            const SizedBox(height: AppSpace.sm),
            Text(
              workOrder.description,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption(context).copyWith(color: colors.inkMuted),
            ),
          ],
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/c_brand_header.dart';
import '../../../assets/domain/enums/department_type.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../domain/enums/work_order_type.dart';
import '../../domain/models/work_order_model.dart';
import 'wo_visuals.dart';

/// Concept C detail header: sky->blue gradient block with back arrow, WO
/// number, priority pill, big title, machine / department line, request type
/// and the fault description.
class WorkOrderPriorityHeaderCard extends StatelessWidget {
  final WorkOrderModel workOrder;
  final MachineModel? machine;

  /// Extra bottom padding so the following card can overlap the header.
  final double bottomPadding;

  const WorkOrderPriorityHeaderCard({
    super.key,
    required this.workOrder,
    this.machine,
    this.bottomPadding = 44,
  });

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final canPop = Navigator.of(context).canPop();
    final isArabic = context.isArabic;

    final machineLine = machine != null
        ? '${machine!.name} · ${machine!.code} · '
              '${machine!.department.localizedName(isArabic)}'
        : context.trArgs('cwo_machine_fallback', {'id': workOrder.machineId});

    return CBrandHeader(
      padding: EdgeInsetsDirectional.fromSTEB(18, 10 + top, 18, bottomPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (canPop) ...[
                WoHeaderAction(
                  icon: Icons.arrow_back_rounded,
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onTap: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  woNumber(workOrder.id),
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.start,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  context.trArgs('cwo_priority_pill', {
                    'p': woPriorityLabel(context, workOrder.priority),
                  }),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            workOrder.title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              height: 1.25,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$machineLine · ${workOrder.type.localizedName(isArabic)}',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (workOrder.description.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              workOrder.description,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.75),
                fontSize: 12.5,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/c_kit.dart';

/// Empty state shown when no work orders match the current filters.
class WorkOrderEmptyState extends StatelessWidget {
  final bool isTech;
  final bool hasDeptScope;
  final String? departmentName;

  const WorkOrderEmptyState({
    super.key,
    required this.isTech,
    required this.hasDeptScope,
    this.departmentName,
  });

  @override
  Widget build(BuildContext context) {
    final title = isTech
        ? context.tr('no_wo_tech')
        : (hasDeptScope
              ? context.trArgs('no_wo_dept', {'dept': departmentName ?? ''})
              : context.tr('no_work_orders'));

    final subtitle = isTech
        ? context.tr('no_wo_tech_sub')
        : context.tr('no_work_orders_sub');

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            CIconTile(
              icon: Icons.build_circle_outlined,
              color: CmmsColors.of(context).brand,
              size: 72,
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: cTitleColor(context),
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: cMutedColor(context), fontSize: 12.5),
            ),
          ],
        ),
      ),
    );
  }
}

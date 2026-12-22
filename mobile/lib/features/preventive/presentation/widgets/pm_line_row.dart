import 'package:flutter/material.dart';

import '../../../../core/departments/department_catalog.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/localization/app_strings.dart';
import '../../domain/preventive_models.dart';

Color pmColor(BuildContext context, PmMarkKind kind) {
  final c = CmmsColors.of(context);
  return switch (kind) {
    PmMarkKind.late => c.danger,
    PmMarkKind.order => const Color(0xFF0B2A5B),
    PmMarkKind.due => const Color(0xFF1D63C4),
    PmMarkKind.expected => Color.lerp(c.surface, const Color(0xFF1D63C4), 0.28)!,
    PmMarkKind.done => c.success,
  };
}

String pmKindLabel(PmMarkKind kind, bool isAr) => switch (kind) {
      PmMarkKind.late => isAr ? 'متأخرة' : 'Late',
      PmMarkKind.order => isAr ? 'أمرها اتعمل' : 'Order made',
      PmMarkKind.due => isAr ? 'ميعادها الجاي' : 'Next date',
      PmMarkKind.expected => isAr ? 'متوقعة' : 'Expected',
      PmMarkKind.done => isAr ? 'اتعملت' : 'Done',
    };

String pmDueText(int days, bool isAr) => switch (days) {
      0 => isAr ? 'النهارده' : 'today',
      1 => isAr ? 'بكرة' : 'tomorrow',
      < 0 => isAr ? 'متأخرة ${-days} يوم' : '${-days} days late',
      _ => isAr ? 'بعد $days يوم' : 'in $days days',
    };

/// One machine under one plan.
class PmLineRow extends StatelessWidget {
  final PmBoard board;
  final PmLine line;
  final VoidCallback onTap;
  const PmLineRow({super.key, required this.board, required this.line, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final colors = CmmsColors.of(context);
    final plan = board.plans[line.planId];
    final days = board.daysLeft(line);
    final dated = plan?.hasDates ?? true;
    final late = dated && days < 0;
    return RecordRow(
      key: Key('pm_${line.planId}_${line.machineId}'),
      icon: isoForDepartment(line.department),
      accentColor: late ? colors.danger : null,
      code: line.code,
      title: plan?.name(isAr) ?? '',
      titleMaxLines: 1,
      subtitle: [
        DepartmentCatalog.labelFor(line.department, isArabic: isAr),
        if (line.runHours != null && plan?.runHours != null)
          isAr
              ? '${line.runHours!.round()} من ${plan!.runHours!.round()} ساعة تشغيل'
              : '${line.runHours!.round()} of ${plan!.runHours!.round()} running hours',
        if (line.technician != null) line.technician!,
      ].join(' · '),
      badges: [
        if (line.orderId != null)
          StatusChip(
            label: isAr ? 'أمرها اتعمل' : 'Order made',
            fg: colors.brand,
            bg: colors.brand.withValues(alpha: 0.12),
            icon: Icons.assignment_turned_in_outlined,
            compact: true,
          ),
        if ((plan?.missingParts.isNotEmpty ?? false) && days <= 30)
          StatusChip(
            label: isAr ? 'ناقص قطع' : 'Parts missing',
            fg: colors.danger,
            bg: colors.danger.withValues(alpha: 0.12),
            icon: Icons.inventory_2_outlined,
            compact: true,
          ),
      ],
      trailing: dated
          ? Text(pmDueText(days, isAr), style: AppText.label(context, color: late ? colors.danger : colors.ink).copyWith(fontWeight: FontWeight.w800))
          : null,
      onTap: onTap,
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../../core/chronology/event_chronology.dart';
import '../../../../../core/chronology/plant_shift.dart';
import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/utils/bidi_text.dart';
import '../../../../assets/domain/enums/department_type.dart';
import '../../../../assets/domain/models/machine_model.dart';

/// Machine selector fields (rendered inside the "الماكينة" section card):
/// department scope note, machine dropdown, and live shift chip.
class CreateRequestMachineSelector extends StatelessWidget {
  final List<MachineModel> selectableMachines;
  final String? selectedMachineId;
  final ValueChanged<String?> onMachineChanged;
  final DepartmentType? userDept;
  final bool hasDeptScope;

  const CreateRequestMachineSelector({
    super.key,
    required this.selectableMachines,
    required this.selectedMachineId,
    required this.onMachineChanged,
    required this.userDept,
    required this.hasDeptScope,
  });

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasDeptScope && userDept != null)
          Container(
            margin: const EdgeInsets.only(bottom: AppSpace.sm + 2),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.sm + 4,
              vertical: AppSpace.sm,
            ),
            decoration: BoxDecoration(
              color: colors.info.withValues(alpha: 0.12),
              borderRadius: AppRadius.mdAll,
            ),
            child: Row(
              children: [
                Icon(Icons.shield_outlined, color: colors.info, size: 16),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Text(
                    context.trArgs('dept_machines_restricted', {
                      'dept': userDept!.localizedName(context.isArabic),
                    }),
                    style: AppText.caption(context).copyWith(
                      color: colors.info,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Container(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 10, 4),
          decoration: BoxDecoration(
            color: colors.surfaceAlt,
            borderRadius: AppRadius.mdAll,
            border: Border.all(color: colors.border),
          ),
          child: Row(
            children: [
              Icon(Icons.factory_rounded, size: 22, color: colors.brand),
              const SizedBox(width: AppSpace.sm + 2),
              Expanded(
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    dropdownColor: colors.surface,
                    borderRadius: AppRadius.mdAll,
                    iconEnabledColor: colors.inkMuted,
                    hint: Text(
                      context.tr('select_machine_hint'),
                      style: AppText.body(context).copyWith(
                        color: colors.inkMuted,
                        fontSize: 13.5,
                      ),
                    ),
                    value: selectedMachineId,
                    selectedItemBuilder: (context) => selectableMachines
                        .map((m) => _machineLabel(context, m, selected: true))
                        .toList(),
                    items: selectableMachines.map((m) {
                      return DropdownMenuItem<String>(
                        value: m.id,
                        child: _machineLabel(context, m),
                      );
                    }).toList(),
                    onChanged: onMachineChanged,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpace.sm + 4),
        const Align(
          alignment: AlignmentDirectional.centerStart,
          child: CreateRequestShiftChip(),
        ),
      ],
    );
  }

  Widget _machineLabel(
    BuildContext context,
    MachineModel m, {
    bool selected = false,
  }) {
    final colors = CmmsColors.of(context);
    final label = selected
        ? '${m.name} · ${m.code}'
        : '${m.name} · ${m.code} (${m.department.localizedName(context.isArabic)})';
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textDirection: textDirectionFor(label),
        style: AppText.label(context).copyWith(
          color: colors.ink,
          fontSize: 14,
        ),
      ),
    );
  }
}

/// Soft chip with the current plant shift and plant clock.
class CreateRequestShiftChip extends StatefulWidget {
  const CreateRequestShiftChip({super.key});

  @override
  State<CreateRequestShiftChip> createState() => _CreateRequestShiftChipState();
}

class _CreateRequestShiftChipState extends State<CreateRequestShiftChip> {
  late EventChronology _now;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _now = EventChronology.now();
    _timer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => _now = EventChronology.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final shift = _now.activeShift;
    final time = _now.plantTimeOnlyFormatted;
    final hhmm = time.length >= 5 ? time.substring(0, 5) : time;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm + 4,
        vertical: AppSpace.xs + 2,
      ),
      decoration: BoxDecoration(
        color: colors.brand.withValues(alpha: 0.12),
        borderRadius: AppRadius.pillAll,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(shift.icon, size: 15, color: colors.brand),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '${shift.localizedName(context.isArabic)} · $hhmm',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption(context).copyWith(
                color: colors.brand,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

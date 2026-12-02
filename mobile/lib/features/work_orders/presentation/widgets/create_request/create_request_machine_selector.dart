import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../../core/chronology/event_chronology.dart';
import '../../../../../core/chronology/plant_shift.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../../assets/domain/enums/department_type.dart';
import '../../../../assets/domain/models/machine_model.dart';
import '../wo_visuals.dart';

/// "Which machine?" card: soft dropdown for choosing the target machine,
/// department scope note and a live shift chip.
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
    final accent = context.isDarkMode ? CPalette.sky : CPalette.blue;
    return WoSection(
      title: context.tr('cwo_which_machine'),
      margin: EdgeInsets.zero,
      children: [
        if (hasDeptScope && userDept != null)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: CPalette.sky.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Icon(Icons.shield_outlined, color: accent, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.trArgs('dept_machines_restricted', {
                      'dept': userDept!.localizedName(context.isArabic),
                    }),
                    style: TextStyle(
                      color: accent,
                      fontWeight: FontWeight.w800,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Container(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 10, 4),
          decoration: BoxDecoration(
            color: cFieldColor(context),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(Icons.factory_rounded, size: 22, color: accent),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    dropdownColor: cCardColor(context),
                    borderRadius: BorderRadius.circular(16),
                    iconEnabledColor: cMutedColor(context),
                    hint: Text(
                      context.tr('select_machine_hint'),
                      style: TextStyle(
                        color: cMutedColor(context),
                        fontSize: 13,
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
        const SizedBox(height: 12),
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
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Text(
        selected
            ? '${m.name} · ${m.code}'
            : '${m.name} · ${m.code} (${m.department.localizedName(context.isArabic)})',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: cTitleColor(context),
          fontSize: 14,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Soft sky chip with the current plant shift and plant clock.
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
    final shift = _now.activeShift;
    final fg = context.isDarkMode ? CPalette.sky : CPalette.blue;
    final time = _now.plantTimeOnlyFormatted;
    final hhmm = time.length >= 5 ? time.substring(0, 5) : time;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: CPalette.sky.withValues(alpha: context.isDarkMode ? 0.16 : 0.12),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(shift.icon, size: 16, color: fg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '${shift.localizedName(context.isArabic)} · $hhmm',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

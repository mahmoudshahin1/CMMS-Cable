import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../assets/domain/models/machine_model.dart';

/// The chosen machine; tapping it opens a searchable list.
class MachinePickerField extends StatelessWidget {
  final List<MachineModel> machines;
  final String? selectedId;
  final bool hasError;
  final ValueChanged<MachineModel>? onChanged;
  const MachinePickerField({
    super.key,
    required this.machines,
    required this.selectedId,
    this.hasError = false,
    required this.onChanged,
  });

  Future<void> _pick(BuildContext context) async {
    final picked = await Navigator.of(context).push<MachineModel>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => _MachinePickerPage(machines: machines)),
    );
    if (picked != null) onChanged!(picked);
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final index = machines.indexWhere((m) => m.id == selectedId);
    final machine = index < 0 ? null : machines[index];
    return RecordRow(
      code: machine?.code,
      title: machine == null ? (isAr ? 'اختار الماكينة' : 'Choose the machine') : machine.name,
      titleMaxLines: 1,
      subtitle: machine?.departmentLabel(isAr) ??
          (hasError ? (isAr ? 'لازم تختار الماكينة' : 'A machine is required') : null),
      accentColor: hasError ? colors.danger : null,
      icon: machine == null ? IsoIcons.gear : isoForDepartment(machine.effectiveDepartmentCode),
      trailing: machine == null || onChanged == null
          ? null
          : Text(isAr ? 'تغيير' : 'Change', style: AppText.label(context, color: colors.brand)),
      onTap: onChanged == null ? null : () => _pick(context),
    );
  }
}

class _MachinePickerPage extends StatefulWidget {
  final List<MachineModel> machines;
  const _MachinePickerPage({required this.machines});

  @override
  State<_MachinePickerPage> createState() => _MachinePickerPageState();
}

class _MachinePickerPageState extends State<_MachinePickerPage> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final q = _query.trim().toLowerCase();
    final shown = widget.machines
        .where((m) =>
            '${m.code} ${m.name} ${m.departmentLabel(true)} ${m.departmentLabel(false)}'.toLowerCase().contains(q))
        .toList()
      ..sort((a, b) => a.code.compareTo(b.code));
    return Scaffold(
      backgroundColor: CmmsColors.of(context).bg,
      body: Column(children: [
        ScreenHeader.compact(title: isAr ? 'اختار الماكينة' : 'Choose the machine'),
        Padding(
          padding: const EdgeInsets.all(AppSpace.sm),
          child: AppSearchField(
            hintText: isAr ? 'دوّر بالكود أو الاسم أو القسم' : 'Search by code, name or department',
            onChanged: (v) => setState(() => _query = v),
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? EmptyView(icon: Icons.search_off_rounded, title: isAr ? 'مفيش ماكينة بالاسم ده' : 'No machine found')
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(AppSpace.sm, 0, AppSpace.sm, AppSpace.lg),
                  itemCount: shown.length,
                  separatorBuilder: (_, __) => const SizedBox(height: AppSpace.xs),
                  itemBuilder: (_, i) => RecordRow(
                    key: Key('pick_${shown[i].code}'),
                    code: shown[i].code,
                    icon: isoForDepartment(shown[i].effectiveDepartmentCode),
                    title: shown[i].name,
                    titleMaxLines: 1,
                    subtitle: shown[i].departmentLabel(isAr),
                    onTap: () => Navigator.of(context).pop(shown[i]),
                  ),
                ),
        ),
      ]),
    );
  }
}

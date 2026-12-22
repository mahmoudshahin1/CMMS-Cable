import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/departments/department_catalog.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/errors/friendly_error.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../work_orders/presentation/widgets/create_request/create_request_machine_selector.dart';
import '../../../work_orders/presentation/widgets/photos/photo_picker_row.dart';
import '../../data/request_repository.dart';
import '../../domain/models/request_models.dart';
import '../widgets/request_fields.dart';

/// Sends one request of the given kind.
class NewRequestScreen extends StatefulWidget {
  final RequestFlow flow;
  final RequestRepository repository;
  const NewRequestScreen({super.key, required this.flow, this.repository = const RequestRepository()});

  @override
  State<NewRequestScreen> createState() => _NewRequestScreenState();
}

class _NewRequestScreenState extends State<NewRequestScreen> {
  final _id = const Uuid().v4();
  final _title = TextEditingController();
  final _details = TextEditingController();
  final _data = <String, String>{};
  List<PendingPhotoItem> _photos = const [];
  String? _machineId;
  String? _department;
  String? _unitId;
  bool _urgent = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _department = context.read<AuthCubit>().currentUser?.allDepartmentCodes.firstOrNull;
  }

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final isAr = context.isArabic;
    final fields = widget.flow.fields.where((f) => f.step.isEmpty).toList();
    final gap = firstUnanswered(fields, _data);
    final problem = _title.text.trim().length < 2
        ? (isAr ? 'اكتب المطلوب' : 'Write what is needed')
        : widget.flow.target == 'machine' && _department == null && _machineId == null
            ? (isAr ? 'اختار القسم' : 'Choose a department')
            : gap == null
                ? null
                : '${isAr ? 'كمّل' : 'Fill in'}: ${gap.label(isAr)}';
    if (problem != null) return setState(() => _error = problem);
    setState(() => (_busy = true, _error = null));
    try {
      await widget.repository.send(
        id: _id,
        flowId: widget.flow.id,
        title: _title.text,
        description: _details.text,
        department: _department,
        machineId: _machineId,
        unitId: _unitId,
        urgent: _urgent,
        data: _data,
        photos: [for (final p in _photos) if (p.localPath != null) p.localPath!],
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(isAr ? 'الطلب اتبعت' : 'Request sent')));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => (_busy = false, _error = friendlyError(e, isAr)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final flow = widget.flow;
    final state = context.watch<MachineCubit>().state;
    final all = state is MachineLoaded ? state.allMachines : const <MachineModel>[];
    final departments = {for (final m in all) m.effectiveDepartmentCode}.toList()..sort();
    if (_department != null && !departments.contains(_department)) departments.add(_department!);
    final machines = all.where((m) => _department == null || m.effectiveDepartmentCode == _department).toList()
      ..sort((a, b) => a.code.compareTo(b.code));

    return Scaffold(
      backgroundColor: colors.bg,
      bottomNavigationBar: StickyActionBar(
        primary: AppButton.primary(
          key: const Key('request_send'),
          label: isAr ? 'ابعت الطلب' : 'Send request',
          icon: Icons.send_rounded,
          large: true,
          expanded: true,
          loading: _busy,
          onPressed: _busy ? null : _send,
        ),
      ),
      body: Column(children: [
        ScreenHeader.compact(title: flow.name(isAr)),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(AppSpace.sm), children: [
            SectionHeader(title: flow.code == 'WR' ? (isAr ? 'اسم القطعة' : 'Part') : (isAr ? 'المطلوب' : 'What is needed')),
            const SizedBox(height: AppSpace.xs),
            TextField(key: const Key('request_title'), controller: _title, enabled: !_busy, maxLength: 160, decoration: const InputDecoration(counterText: '')),
            if (flow.target == 'machine') ...[
              const SizedBox(height: AppSpace.sm),
              SectionHeader(title: isAr ? 'القسم والماكينة' : 'Department and machine'),
              const SizedBox(height: AppSpace.xs),
              DropdownButtonFormField<String>(
                key: const Key('request_department'),
                initialValue: _department,
                isExpanded: true,
                hint: Text(isAr ? 'اختار القسم' : 'Choose a department'),
                items: [for (final d in departments) DropdownMenuItem(value: d, child: Text(DepartmentCatalog.labelFor(d, isArabic: isAr)))],
                onChanged: _busy ? null : (d) => setState(() => (_department = d, _machineId = null)),
              ),
              const SizedBox(height: AppSpace.xs),
              MachinePickerField(
                machines: machines,
                selectedId: _machineId,
                onChanged: _busy ? null : (m) => setState(() => _machineId = m.id),
              ),
            ],
            if (flow.target == 'unit' && flow.units.isNotEmpty) ...[
              const SizedBox(height: AppSpace.sm),
              DropdownButtonFormField<String>(
                initialValue: _unitId,
                isExpanded: true,
                hint: Text(isAr ? 'اختار من القائمة' : 'Choose from the list'),
                items: [for (final u in flow.units) DropdownMenuItem(value: u.id, child: Text(u.label, overflow: TextOverflow.ellipsis))],
                onChanged: _busy ? null : (u) => setState(() => _unitId = u),
              ),
            ],
            RequestFieldInputs(
              fields: flow.fields.where((f) => f.step.isEmpty).toList(),
              values: _data,
              onChanged: (k, v) => setState(() => _data[k] = v),
            ),
            const SizedBox(height: AppSpace.sm),
            SectionHeader(title: isAr ? 'تفاصيل (اختياري)' : 'Details (optional)'),
            const SizedBox(height: AppSpace.xs),
            TextField(controller: _details, enabled: !_busy, minLines: 2, maxLines: 5),
            const SizedBox(height: AppSpace.xs),
            PhotoPickerRow(
              photos: _photos,
              editable: !_busy,
              title: isAr ? 'صور أو رسمة' : 'Photos or a drawing',
              onPhotoAdded: (path) => setState(() => _photos = [..._photos, PendingPhotoItem(id: const Uuid().v4(), localPath: path)]),
              onRemove: (i) => setState(() => _photos = [..._photos]..removeAt(i)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(isAr ? 'مستعجل' : 'Urgent', style: AppText.label(context)),
              value: _urgent,
              onChanged: _busy ? null : (v) => setState(() => _urgent = v),
            ),
            if (_error != null) Text(_error!, key: const Key('request_error'), style: AppText.body(context, color: colors.danger)),
          ]),
        ),
      ]),
    );
  }
}

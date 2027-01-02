import 'simple_breakdown_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/scope/factory_scope_cubit.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../domain/enums/priority.dart';
import '../../domain/enums/work_order_type.dart';
import '../../domain/logic/order_rights.dart';
import '../../domain/models/failure_category.dart';
import '../widgets/create_request/breakdown_fields.dart';
import '../widgets/create_request/create_request_controller.dart';
import '../widgets/create_request/create_request_machine_selector.dart';
import '../widgets/create_request/create_request_type_priority_section.dart';
import '../widgets/create_request/report_kind_picker.dart';
import '../widgets/photos/photo_picker_row.dart';

/// Reports a breakdown in three short steps: machine, type, what happened. Whoever may log
/// internal stops chooses between the two after the machine.
/// Other kinds of work, the priority and extra notes sit behind "more details".
class CreateRepairRequestScreen extends StatefulWidget {
  final MachineModel? initialMachine;

  const CreateRepairRequestScreen({super.key, this.initialMachine});

  @override
  State<CreateRepairRequestScreen> createState() => _CreateRepairRequestScreenState();
}

class _CreateRepairRequestScreenState extends State<CreateRepairRequestScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fault = TextEditingController();
  final _notes = TextEditingController();
  late final String _draftId = const Uuid().v4();
  late String? _machineId = widget.initialMachine?.id;
  Priority _priority = Priority.high;
  WorkOrderType _type = WorkOrderType.breakdown;
  String? _breakdownType;
  List<PendingPhotoItem> _photos = const [];
  String? _voiceLocalPath;
  bool _submitting = false;
  bool _recording = false;
  bool _checked = false;
  bool _faultChosen = false;

  bool get _isBreakdown => _type == WorkOrderType.breakdown;

  @override
  void dispose() {
    _fault.dispose();
    _notes.dispose();
    super.dispose();
  }

  /// The machines this user may report on, in the factory they are looking at.
  List<MachineModel> _selectable(BuildContext context, UserModel? user) {
    final state = context.watch<MachineCubit>().state;
    if (state is! MachineLoaded) return const [];
    final factory = FactoryScopeCubit.maybeOf(context)?.state;
    return state.allMachines.where((m) {
      if (user != null) {
        if (!user.canAccessFactory(m.effectiveFactoryCode)) return false;
        if (user.role.isProductionSide && !user.canActOnMachine(m)) return false;
      }
      return factory == null || factory == FactoryScopeCubit.allFactories || m.effectiveFactoryCode == factory;
    }).toList();
  }

  Future<void> _submit(MachineModel? machine) async {
    if (_submitting) return;
    setState(() => _checked = true);
    final formOk = _formKey.currentState?.validate() ?? false;
    if (machine == null || !formOk || (_isBreakdown && _breakdownType == null)) return;
    final fault = _fault.text.trim();
    setState(() => _submitting = true);
    try {
      await CreateRequestController.submitRequest(
        context: context,
        machine: machine,
        title: _isBreakdown ? breakdownTitle(machine, _breakdownType!, fault, context.isArabic) : fault,
        description: [fault, _notes.text.trim()].where((t) => t.isNotEmpty).join('\n'),
        selectedType: _type,
        selectedPriority: _priority,
        selectedCategories: _isBreakdown ? breakdownTypeToCategories(_breakdownType) : const [],
        voiceNoteLocalPath: _voiceLocalPath,
        photoLocalPaths: [for (final p in _photos) ?p.localPath],
        workOrderId: _draftId,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Production already chose the machine: one press on a trade is all it takes.
    final preset = widget.initialMachine;
    final role = context.read<AuthCubit>().currentUser?.role;
    if (preset != null && role != null && role.isProductionSide) {
      return SimpleBreakdownScreen(machine: preset);
    }
    final isAr = context.isArabic;
    final machines = _selectable(context, context.watch<AuthCubit>().currentUser);
    // With a single machine there is nothing to choose.
    final selectedId = machines.length == 1 ? machines.first.id : _machineId;
    final index = machines.indexWhere((m) => m.id == selectedId);
    final machine = index < 0 ? null : machines[index];
    const gap = SizedBox(height: AppSpace.sm);
    // Whoever may log internal stops says first which of the two it is.
    final asks = canLogInternalStop(context.read<AuthCubit>().currentUser, machine);
    final isFault = _faultChosen || !asks;

    return Scaffold(
      backgroundColor: CmmsColors.of(context).bg,
      bottomNavigationBar: !isFault ? null : StickyActionBar(
        primary: AppButton.primary(
          key: const Key('create_request_submit_btn'),
          label: _recording
              ? (isAr ? 'وقّف التسجيل الأول' : 'Stop the recording first')
              : (isAr ? 'إرسال البلاغ' : context.tr('submit_request_btn')),
          icon: Icons.send_rounded,
          loading: _submitting,
          large: true,
          expanded: true,
          fitLabel: true,
          onPressed: _submitting || _recording ? null : () => _submit(machine),
        ),
      ),
      body: Form(
        key: _formKey,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ScreenHeader.compact(
            title: asks
                ? (isAr ? 'بلّغ عن عطل أو توقف' : 'Report a fault or a stop')
                : (isAr ? 'بلاغ عطل' : 'Report breakdown'),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.sm, AppSpace.sm, AppSpace.lg),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SectionHeader(title: isAr ? 'الماكينة' : 'Machine'),
                const SizedBox(height: AppSpace.xs),
                MachinePickerField(
                  key: const Key('create_request_machine'),
                  machines: machines,
                  selectedId: machine?.id,
                  hasError: _checked && machine == null,
                  onChanged: _submitting ? null : (m) => setState(() => _machineId = m.id),
                ),
                gap,
                if (machine != null && _isBreakdown) OpenBreakdownsNotice(machineId: machine.id),
                if (asks && machine != null) ...[
                  ReportKindPicker(
                    machine: machine,
                    faultChosen: _faultChosen,
                    onFault: _submitting ? null : () => setState(() => _faultChosen = true),
                  ),
                  gap,
                ],
                if (isFault) ...[
                  if (_isBreakdown) ...[
                    BreakdownTypePicker(
                      value: _breakdownType,
                      hasError: _checked && _breakdownType == null,
                      onChanged: _submitting ? null : (code) => setState(() => _breakdownType = code),
                    ),
                    gap,
                  ],
                  FaultField(
                    controller: _fault,
                    type: _breakdownType,
                    enabled: !_submitting,
                    validator: _isBreakdown
                        ? null
                        : (v) => (v ?? '').trim().isEmpty ? context.tr('fault_title_error') : null,
                  ),
                  gap,
                  EvidenceFields(
                    workOrderId: _draftId,
                    photos: _photos,
                    enabled: !_submitting,
                    onPhotosChanged: (photos) => setState(() => _photos = photos),
                    onVoiceChanged: (path) => setState(() => _voiceLocalPath = path),
                    onRecording: (busy) {
                      if (mounted) setState(() => _recording = busy);
                    },
                  ),
                  gap,
                  _moreDetails(context, isAr),
                ],
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _moreDetails(BuildContext context, bool isAr) => AppCard(
        padding: EdgeInsets.zero,
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: const Key('create_request_more'),
            dense: true,
            maintainState: true,
            tilePadding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
            childrenPadding: const EdgeInsets.fromLTRB(AppSpace.sm, 0, AppSpace.sm, AppSpace.sm),
            title: Text(isAr ? 'تفاصيل أكتر (اختياري)' : 'More details (optional)', style: AppText.label(context)),
            children: [
              CreateRequestTypePrioritySection(
                selectedType: _type,
                onTypeChanged: (t) => setState(() => _type = t),
                selectedPriority: _priority,
                onPriorityChanged: (p) => setState(() => _priority = p),
              ),
              const SizedBox(height: AppSpace.sm),
              TextField(
                controller: _notes,
                enabled: !_submitting,
                minLines: 1,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: context.tr('additional_notes_field'),
                  hintText: context.tr('additional_notes_hint'),
                ),
              ),
            ],
          ),
        ),
      );
}

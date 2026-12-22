import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../domain/enums/priority.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/enums/work_order_type.dart';
import '../../domain/models/failure_category.dart';
import '../../domain/models/work_order_model.dart';
import '../cubit/work_order_cubit.dart';
import '../cubit/work_order_state.dart';
import '../widgets/create_request/create_request_controller.dart';
import '../widgets/photos/photo_picker_row.dart';
import '../widgets/voice_note_recorder_widget.dart';
import 'work_order_detail_screen.dart';

/// Super-simple breakdown report for production supervisors.
///
/// The machine is already chosen. The only required choice is the breakdown
/// type (mechanical / electrical / both); reason, photo and voice are optional.
/// If the machine already has open breakdowns they are listed first, and a new
/// report is simply added on the same machine.
class SimpleBreakdownScreen extends StatefulWidget {
  final MachineModel machine;

  const SimpleBreakdownScreen({super.key, required this.machine});

  @override
  State<SimpleBreakdownScreen> createState() => _SimpleBreakdownScreenState();
}

class _SimpleBreakdownScreenState extends State<SimpleBreakdownScreen> {
  final _formKey = GlobalKey<FormState>();
  final _reasonController = TextEditingController();
  final _titleController = TextEditingController();
  final _descController = TextEditingController();
  final List<PendingPhotoItem> _photos = [];
  late final String _draftId = const Uuid().v4();
  String? _type; // mechanical | electrical | mechanical_electrical
  String? _voiceLocalPath;
  bool _submitting = false;
  bool _typeError = false;

  @override
  void dispose() {
    _reasonController.dispose();
    _titleController.dispose();
    _descController.dispose();
    super.dispose();
  }

  String _typeLabel(String code, bool isAr) {
    for (final o in kBreakdownTypes) {
      if (o.code == code) return isAr ? o.labelAr : o.labelEn;
    }
    return code;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_type == null) {
      setState(() => _typeError = true);
      return;
    }
    final isAr = context.isArabic;
    final reason = _reasonController.text.trim();
    _titleController.text =
        '${widget.machine.code}: ${reason.isEmpty ? _typeLabel(_type!, isAr) : reason}';
    _descController.text = reason;
    setState(() => _submitting = true);
    try {
      await CreateRequestController.submitRequest(
        context: context,
        allMachines: [widget.machine],
        selectedMachineId: widget.machine.id,
        formKey: _formKey,
        titleController: _titleController,
        descriptionController: _descController,
        selectedType: WorkOrderType.breakdown,
        selectedPriority: Priority.high,
        selectedCategories: breakdownTypeToCategories(_type),
        voiceNoteLocalPath: _voiceLocalPath,
        photoLocalPaths:
            _photos.map((p) => p.localPath).whereType<String>().toList(),
        workOrderId: _draftId,
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _typeButton(String code, IconData icon, String label) {
    final colors = CmmsColors.of(context);
    final selected = _type == code;
    return Expanded(
      child: InkWell(
        key: Key('simple_type_$code'),
        borderRadius: BorderRadius.circular(16),
        onTap: _submitting
            ? null
            : () => setState(() {
                  _type = code;
                  _typeError = false;
                }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? colors.brand : colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _typeError && !selected
                  ? colors.danger
                  : (selected ? colors.brand : colors.border),
              width: 2,
            ),
          ),
          child: Column(
            children: [
              Icon(icon,
                  size: 40, color: selected ? colors.onBrand : colors.ink),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                style: AppText.heading(context,
                    color: selected ? colors.onBrand : colors.ink),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final m = widget.machine;

    return Scaffold(
      backgroundColor: colors.bg,
      bottomNavigationBar: StickyActionBar(
        primary: AppButton.primary(
          key: const Key('simple_breakdown_submit'),
          label: isAr ? 'إرسال' : 'Send',
          icon: Icons.send_rounded,
          loading: _submitting,
          large: true,
          expanded: true,
          onPressed: _submitting ? null : _submit,
        ),
      ),
      body: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ScreenHeader.compact(
              title: m.name.isNotEmpty ? m.name : m.code,
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpace.md, AppSpace.md, AppSpace.md, AppSpace.xl),
                children: [
                  _OpenBreakdowns(machine: m),
                  Text(
                    isAr ? 'ايه نوع العطل؟' : 'What kind of breakdown?',
                    style: AppText.title(context),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Row(
                    children: [
                      _typeButton('mechanical', Icons.settings_rounded,
                          isAr ? 'ميكانيكا' : 'Mechanical'),
                      const SizedBox(width: AppSpace.sm),
                      _typeButton('electrical', Icons.bolt_rounded,
                          isAr ? 'كهرباء' : 'Electrical'),
                    ],
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Row(
                    children: [
                      _typeButton('mechanical_electrical',
                          Icons.miscellaneous_services_rounded,
                          isAr ? 'ميكانيكا وكهرباء' : 'Both'),
                    ],
                  ),
                  if (_typeError)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpace.xs),
                      child: Text(
                        isAr ? 'اختار نوع العطل' : 'Choose the breakdown type',
                        style: AppText.caption(context, color: colors.danger),
                      ),
                    ),
                  const SizedBox(height: AppSpace.lg),
                  Text(
                    isAr ? 'السبب (اختياري)' : 'Reason (optional)',
                    style: AppText.title(context),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  TextField(
                    key: const Key('simple_breakdown_reason'),
                    controller: _reasonController,
                    enabled: !_submitting,
                    minLines: 2,
                    maxLines: 4,
                    decoration: InputDecoration(
                      hintText: isAr
                          ? 'اكتب باختصار لو حابب'
                          : 'Write a few words if you like',
                    ),
                  ),
                  const SizedBox(height: AppSpace.lg),
                  Text(
                    isAr ? 'صورة وصوت (اختياري)' : 'Photo and voice (optional)',
                    style: AppText.title(context),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  AppCard(
                    padding: const EdgeInsets.all(AppSpace.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PhotoPickerRow(
                          photos: _photos,
                          editable: !_submitting,
                          onPhotoAdded: (path) => setState(() => _photos.add(
                              PendingPhotoItem(
                                  id: const Uuid().v4(), localPath: path))),
                          onRemove: (i) => setState(() => _photos.removeAt(i)),
                        ),
                        const SizedBox(height: AppSpace.md),
                        Divider(height: 1, color: colors.border),
                        const SizedBox(height: AppSpace.md),
                        VoiceNoteRecorderWidget(
                          label: isAr ? 'تسجيل صوت' : 'Record voice',
                          workOrderId: _draftId,
                          isEditable: !_submitting,
                          bare: true,
                          onAudioUrlChanged: (path) =>
                              setState(() => _voiceLocalPath = path),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lists the machine's currently open breakdowns above the form.
class _OpenBreakdowns extends StatelessWidget {
  final MachineModel machine;
  const _OpenBreakdowns({required this.machine});

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final colors = CmmsColors.of(context);
    final state = context.watch<WorkOrderCubit>().state;
    final List<WorkOrderModel> open = state is WorkOrderLoaded
        ? state.allWorkOrders
            .where((w) =>
                w.machineId == machine.id &&
                w.type == WorkOrderType.breakdown &&
                w.status.isActive)
            .toList()
        : const [];
    if (open.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isAr
                ? 'فيه بلاغ عطل مفتوح على الماكينة دي'
                : 'This machine already has an open breakdown',
            style: AppText.title(context, color: colors.danger),
          ),
          const SizedBox(height: AppSpace.sm),
          for (final wo in open)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.sm),
              child: RecordRow(
                code: machine.code,
                title: wo.title,
                accentColor: colors.danger,
                badges: [StatusChip.workOrder(context, wo.status, compact: true)],
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => WorkOrderDetailScreen(workOrder: wo))),
              ),
            ),
          Text(
            isAr ? 'عاوز تضيف عطل تاني؟ كمّل تحت.' : 'Add another one below.',
            style: AppText.caption(context, color: colors.inkMuted),
          ),
        ],
      ),
    );
  }
}

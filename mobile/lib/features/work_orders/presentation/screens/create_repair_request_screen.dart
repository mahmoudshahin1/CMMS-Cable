import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/scope/factory_scope_cubit.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../domain/enums/priority.dart';
import '../../domain/enums/work_order_type.dart';
import '../../domain/models/failure_category.dart';
import '../widgets/create_request/create_request_controller.dart';
import '../widgets/create_request/create_request_details_fields.dart';
import '../widgets/create_request/create_request_machine_selector.dart';
import '../widgets/create_request/create_request_quick_presets_section.dart';
import '../widgets/create_request/create_request_type_priority_section.dart';
import '../widgets/failure_category_selector.dart';
import '../widgets/photos/photo_picker_row.dart';
import '../widgets/voice_note_recorder_widget.dart';

/// Screen allowing operators and supervisors to log a new breakdown or PM work order.
class CreateRepairRequestScreen extends StatefulWidget {
  final MachineModel? initialMachine;

  const CreateRepairRequestScreen({super.key, this.initialMachine});

  @override
  State<CreateRepairRequestScreen> createState() =>
      _CreateRepairRequestScreenState();
}

class _CreateRepairRequestScreenState extends State<CreateRepairRequestScreen> {
  final _formKey = GlobalKey<FormState>();
  String? _selectedMachineId;
  Priority _selectedPriority = Priority.high;
  WorkOrderType _selectedType = WorkOrderType.breakdown;
  String? _selectedBreakdownType;
  List<String> _selectedCategories = [];
  String? _categoriesError;

  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();

  /// Localization keys of the common cable-plant breakdown presets.
  static const List<String> _quickFaultKeys = [
    'cwo_qf_wire_break',
    'cwo_qf_motor_overload',
    'cwo_qf_belt_slip',
    'cwo_qf_heater_high',
    'cwo_qf_spark_arc',
    'cwo_qf_pressure_drop',
    'cwo_qf_dancer_limit',
    'cwo_qf_traverse_jam',
    'cwo_qf_pump_trip',
  ];

  bool _isSubmitting = false;
  String? _voiceNoteUrl;
  String? _voiceNoteLocalPath;
  final List<PendingPhotoItem> _photos = [];
  late final String _draftWorkOrderId;

  @override
  void initState() {
    super.initState();
    _draftWorkOrderId = const Uuid().v4();
    _selectedMachineId = widget.initialMachine?.id;
    _titleController.addListener(_onTitleChanged);
  }

  void _onTitleChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _titleController.removeListener(_onTitleChanged);
    _titleController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _onPresetSelected(String fault) async {
    final current = _titleController.text.trim();
    if (current.isEmpty || current == fault) {
      setState(() => _titleController.text = fault);
      return;
    }
    final isAr = context.isArabic;
    final replace = await showAppSheet<bool>(
      context,
      title: isAr ? 'استبدال العنوان؟' : 'Replace title?',
      body: (ctx) {
        final colors = CmmsColors.of(ctx);
        return Text(
          isAr
              ? 'سيتم استبدال العنوان الحالي بـ "$fault".'
              : 'Replace the current title with "$fault"?',
          style: AppText.body(ctx).copyWith(color: colors.ink),
        );
      },
      actions: [
        AppButton.outline(
          label: context.tr('c_cancel'),
          expanded: true,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        AppButton.primary(
          label: isAr ? 'استبدال' : 'Replace',
          expanded: true,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    if (replace == true && mounted) {
      setState(() => _titleController.text = fault);
    }
  }

  Future<void> _submitRequest(List<MachineModel> allMachines) async {
    if (_isSubmitting) return;
    final isBreakdown = _selectedType == WorkOrderType.breakdown;
    if (isBreakdown && (_selectedBreakdownType == null || _selectedBreakdownType!.isEmpty)) {
      setState(() {
        _categoriesError = context.isArabic
            ? 'اختر نوع العطل (ميكانيكي / كهربائي / ميكانيكي وكهربائي)'
            : 'Select a breakdown type (Mechanical / Electrical / Mechanical and Electrical)';
      });
      return;
    }
    setState(() {
      _categoriesError = null;
      _isSubmitting = true;
    });
    try {
      await CreateRequestController.submitRequest(
        context: context,
        allMachines: allMachines,
        selectedMachineId: _selectedMachineId,
        formKey: _formKey,
        titleController: _titleController,
        descriptionController: _descriptionController,
        selectedType: _selectedType,
        selectedPriority: _selectedPriority,
        selectedCategories: _selectedCategories,
        voiceNoteUrl: _voiceNoteUrl,
        voiceNoteLocalPath: _voiceNoteLocalPath,
        photoLocalPaths: _photos
            .map((p) => p.localPath)
            .whereType<String>()
            .toList(),
        workOrderId: _draftWorkOrderId,
      );
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;

    return BlocBuilder<MachineCubit, MachineState>(
      builder: (context, machineState) {
        final currentUser = context.watch<AuthCubit>().currentUser;
        final userDept = currentUser?.department;
        final isProductionSide = currentUser?.role.isProductionSide ?? false;
        final hasDeptScope = isProductionSide;

        List<MachineModel> allMachines = [];
        if (machineState is MachineLoaded) {
          allMachines = machineState.allMachines;
        }

        final factoryScope = FactoryScopeCubit.maybeOf(context);
        final activeFactory = factoryScope?.state;

        final List<MachineModel> selectableMachines = allMachines.where((m) {
          if (currentUser != null) {
            if (!currentUser.canAccessFactory(m.effectiveFactoryCode)) {
              return false;
            }
            if (hasDeptScope && !currentUser.canActOnMachine(m)) {
              return false;
            }
          }
          if (activeFactory != null &&
              activeFactory != FactoryScopeCubit.allFactories &&
              m.effectiveFactoryCode != activeFactory) {
            return false;
          }
          return true;
        }).toList();

        if ((_selectedMachineId == null ||
                !selectableMachines.any((m) => m.id == _selectedMachineId)) &&
            selectableMachines.isNotEmpty) {
          final validInitialMachine =
              widget.initialMachine != null &&
              selectableMachines.any(
                (m) => m.id == widget.initialMachine!.id,
              );

          _selectedMachineId = validInitialMachine
              ? widget.initialMachine!.id
              : selectableMachines.first.id;
        }

        final effectiveMachineId =
            selectableMachines.any((m) => m.id == _selectedMachineId)
            ? _selectedMachineId
            : (selectableMachines.isNotEmpty
                  ? selectableMachines.first.id
                  : null);

        final quickFaults = _quickFaultKeys
            .map((k) => context.tr(k))
            .toList();

        return Scaffold(
          backgroundColor: colors.bg,
          bottomNavigationBar: StickyActionBar(
            primary: AppButton.primary(
              key: const Key('create_request_submit_btn'),
              label: isAr ? 'إرسال البلاغ' : context.tr('submit_request_btn'),
              icon: Icons.send_rounded,
              loading: _isSubmitting,
              large: true,
              expanded: true,
              fitLabel: true,
              onPressed: _isSubmitting
                  ? null
                  : () => _submitRequest(selectableMachines),
            ),
          ),
          body: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ScreenHeader.compact(
                  title: context.tr('repair_request_btn'),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpace.md,
                      AppSpace.md,
                      AppSpace.md,
                      AppSpace.xl,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // 1. الماكينة / Machine
                        SectionHeader(title: isAr ? 'الماكينة' : 'Machine'),
                        const SizedBox(height: AppSpace.sm),
                        AppCard(
                          padding: const EdgeInsets.all(AppSpace.md),
                          child: CreateRequestMachineSelector(
                            selectableMachines: selectableMachines,
                            selectedMachineId: effectiveMachineId,
                            userDept: userDept,
                            hasDeptScope: hasDeptScope,
                            onMachineChanged: (val) {
                              if (val != null) {
                                setState(() => _selectedMachineId = val);
                              }
                            },
                          ),
                        ),
                        const SizedBox(height: AppSpace.md),

                        // 2. المشكلة / Issue
                        SectionHeader(title: isAr ? 'المشكلة' : 'Issue'),
                        const SizedBox(height: AppSpace.sm),
                        AppCard(
                          padding: const EdgeInsets.all(AppSpace.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              CreateRequestTypePrioritySection(
                                selectedType: _selectedType,
                                onTypeChanged: (t) =>
                                    setState(() => _selectedType = t),
                                selectedPriority: _selectedPriority,
                                onPriorityChanged: (p) =>
                                    setState(() => _selectedPriority = p),
                              ),
                              if (_selectedType == WorkOrderType.breakdown) ...[
                                const SizedBox(height: AppSpace.md),
                                BreakdownTypeDropdown(
                                  value: _selectedBreakdownType,
                                  required: true,
                                  errorText: _categoriesError,
                                  onChanged: (val) => setState(() {
                                    _selectedBreakdownType = val;
                                    _selectedCategories =
                                        breakdownTypeToCategories(val);
                                    _categoriesError = null;
                                  }),
                                ),
                              ],
                              const SizedBox(height: AppSpace.md),
                              CreateRequestQuickPresetsSection(
                                quickFaults: quickFaults,
                                onFaultSelected: _onPresetSelected,
                              ),
                              const SizedBox(height: AppSpace.md),
                              CreateRequestDetailsFields(
                                titleController: _titleController,
                                descriptionController: _descriptionController,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpace.md),

                        // 3. الأدلة (صور وصوت) / Evidence (Photos & Voice)
                        SectionHeader(
                          title: isAr
                              ? 'الأدلة (صور وصوت)'
                              : 'Evidence (Photos & Voice)',
                        ),
                        const SizedBox(height: AppSpace.sm),
                        AppCard(
                          padding: const EdgeInsets.all(AppSpace.md),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              PhotoPickerRow(
                                photos: _photos,
                                editable: !_isSubmitting,
                                onPhotoAdded: (path) => setState(() {
                                  _photos.add(
                                    PendingPhotoItem(
                                      id: const Uuid().v4(),
                                      localPath: path,
                                    ),
                                  );
                                }),
                                onRemove: (index) =>
                                    setState(() => _photos.removeAt(index)),
                              ),
                              const SizedBox(height: AppSpace.md),
                              Divider(height: 1, color: colors.border),
                              const SizedBox(height: AppSpace.md),
                              VoiceNoteRecorderWidget(
                                label: context.tr('cwo_voice_fault_optional'),
                                workOrderId: _draftWorkOrderId,
                                initialAudioUrl: _voiceNoteUrl,
                                isEditable: !_isSubmitting,
                                bare: true,
                                onAudioUrlChanged: (path) => setState(() {
                                  _voiceNoteUrl = null;
                                  _voiceNoteLocalPath = path;
                                }),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

import '../widgets/voice_note_recorder_widget.dart';
import 'package:uuid/uuid.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../domain/enums/priority.dart';
import '../../domain/enums/work_order_type.dart';
import '../widgets/create_request/create_request_controller.dart';
import '../widgets/create_request/create_request_details_fields.dart';
import '../widgets/create_request/create_request_machine_selector.dart';
import '../widgets/create_request/create_request_quick_presets_section.dart';
import '../widgets/create_request/create_request_step_progress.dart';
import '../widgets/create_request/create_request_submit_button.dart';
import '../widgets/create_request/create_request_type_priority_section.dart';
import '../widgets/photos/photo_picker_row.dart';
import '../widgets/wo_visuals.dart';
import 'work_orders_list_screen.dart';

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

  Future<void> _submitRequest(List<MachineModel> allMachines) async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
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
    return Scaffold(
      body: BlocBuilder<MachineCubit, MachineState>(
        builder: (context, machineState) {
          final currentUser = context.watch<AuthCubit>().currentUser;
          final userDept = currentUser?.department;
          final isPlantManager = currentUser?.role == UserRole.plantManager;
          final isOperator = currentUser?.role == UserRole.operator;
          final hasDeptScope =
              isOperator || (userDept != null && !isPlantManager);

          List<MachineModel> allMachines = [];
          if (machineState is MachineLoaded) {
            allMachines = machineState.allMachines;
          }

          final List<MachineModel> selectableMachines =
              (hasDeptScope && userDept != null)
              ? allMachines.where((m) => m.department == userDept).toList()
              : (isOperator ? <MachineModel>[] : allMachines);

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

          // Step progress: machine chosen -> type/priority (always preset)
          // -> fault title typed.
          final completedSteps =
              (effectiveMachineId != null ? 1 : 0) +
              1 +
              (_titleController.text.trim().isNotEmpty ? 1 : 0);

          final quickFaults = _quickFaultKeys
              .map((k) => context.tr(k))
              .toList();

          return Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  WoHeader(
                    title: context.tr('repair_request_btn'),
                    bottomPadding: 46,
                    actions: [
                      TextButton(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (context) =>
                                  const WorkOrdersListScreen(),
                            ),
                          );
                        },
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          visualDensity: VisualDensity.compact,
                        ),
                        child: Text(
                          context.tr('track_orders'),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                    bottom: CreateRequestStepProgress(
                      completed: completedSteps,
                    ),
                  ),
                  WoOverlap(
                    overlap: 30,
                    child: SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            CreateRequestMachineSelector(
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
                            const SizedBox(height: 14),
                            CCard(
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
                                  const SizedBox(height: 16),
                                  CreateRequestQuickPresetsSection(
                                    quickFaults: quickFaults,
                                    onFaultSelected: (fault) {
                                      setState(
                                        () => _titleController.text = fault,
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            CreateRequestDetailsFields(
                              titleController: _titleController,
                              descriptionController: _descriptionController,
                            ),
                            const SizedBox(height: 14),
                            CCard(
                              child: PhotoPickerRow(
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
                            ),
                            const SizedBox(height: 14),
                            VoiceNoteRecorderWidget(
                              label: context.tr('cwo_voice_fault_optional'),
                              workOrderId: _draftWorkOrderId,
                              initialAudioUrl: _voiceNoteUrl,
                              isEditable: !_isSubmitting,
                              onAudioUrlChanged: (path) => setState(() {
                                _voiceNoteUrl = null;
                                _voiceNoteLocalPath = path;
                              }),
                            ),
                            const SizedBox(height: 22),
                            CreateRequestSubmitButton(
                              isSubmitting: _isSubmitting,
                              onSubmit: () =>
                                  _submitRequest(selectableMachines),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

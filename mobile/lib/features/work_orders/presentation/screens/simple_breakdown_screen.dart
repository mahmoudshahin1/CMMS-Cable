import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../domain/enums/priority.dart';
import '../../domain/enums/work_order_type.dart';
import '../../domain/logic/order_rights.dart';
import '../../domain/models/failure_category.dart';
import '../widgets/create_request/breakdown_fields.dart';
import '../widgets/create_request/create_request_controller.dart';
import '../widgets/create_request/report_kind_picker.dart';
import '../widgets/photos/photo_picker_row.dart';

/// Super-simple breakdown report for production supervisors.
///
/// The machine is already chosen. First: a maintenance fault, or an internal stop, which has
/// its own page. Then one press on a trade sends the fault;
/// reason, photo and voice are optional and go with it.
/// If the machine already has open breakdowns they are listed first, and a new
/// report is simply added on the same machine.
class SimpleBreakdownScreen extends StatefulWidget {
  final MachineModel machine;

  const SimpleBreakdownScreen({super.key, required this.machine});

  @override
  State<SimpleBreakdownScreen> createState() => _SimpleBreakdownScreenState();
}

class _SimpleBreakdownScreenState extends State<SimpleBreakdownScreen> {
  final _reason = TextEditingController();
  late final String _draftId = const Uuid().v4();
  List<PendingPhotoItem> _photos = const [];
  String? _type; // the trade being sent: mechanical | electrical
  String? _voiceLocalPath;
  bool _submitting = false;
  bool _recording = false;
  bool _faultChosen = false;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit(String type) async {
    if (_submitting) return;
    setState(() {
      _type = type;
      _submitting = true;
    });
    try {
      await CreateRequestController.submitRequest(
        context: context,
        machine: widget.machine,
        title: breakdownTitle(widget.machine, type, _reason.text, context.isArabic),
        description: _reason.text,
        selectedType: WorkOrderType.breakdown,
        selectedPriority: Priority.high,
        selectedCategories: breakdownTypeToCategories(type),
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
    final isAr = context.isArabic;
    final m = widget.machine;
    const gap = SizedBox(height: AppSpace.sm);
    final asks = canLogInternalStop(context.read<AuthCubit>().currentUser, m);
    final isFault = _faultChosen || !asks;

    return Scaffold(
      backgroundColor: CmmsColors.of(context).bg,
      bottomNavigationBar: !isFault ? null : Material(
        color: CmmsColors.of(context).surface,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.sm),
            child: Row(children: [
              for (final (trade, icon, label) in [
                ('mechanical', Icons.settings_rounded, isAr ? 'بلّغ ميكانيكا' : 'Mechanical'),
                ('electrical', Icons.bolt_rounded, isAr ? 'بلّغ كهرباء' : 'Electrical'),
              ]) ...[
                if (trade == 'electrical') const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: AppButton.primary(
                    key: Key('report_$trade'),
                    label: _recording ? (isAr ? 'وقّف التسجيل الأول' : 'Stop the recording first') : label,
                    icon: icon,
                    loading: _submitting && _type == trade,
                    large: true,
                    expanded: true,
                    fitLabel: true,
                    onPressed: _submitting || _recording ? null : () => _submit(trade),
                  ),
                ),
              ],
            ]),
          ),
        ),
      ),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ScreenHeader.compact(
          title: asks
              ? (isAr ? 'بلّغ عن عطل أو توقف' : 'Report a fault or a stop')
              : (isAr ? 'بلاغ عطل' : 'Report breakdown'),
          subtitle: m.name.isEmpty ? m.code : '${m.code} · ${m.name}',
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(AppSpace.sm), children: [
            OpenBreakdownsNotice(machineId: m.id),
            if (asks) ...[
              ReportKindPicker(
                machine: m,
                faultChosen: _faultChosen,
                onFault: _submitting ? null : () => setState(() => _faultChosen = true),
              ),
              gap,
            ],
            if (isFault) ...[
              FaultField(controller: _reason, type: null, enabled: !_submitting),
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
            ],
          ]),
        ),
      ]),
    );
  }
}

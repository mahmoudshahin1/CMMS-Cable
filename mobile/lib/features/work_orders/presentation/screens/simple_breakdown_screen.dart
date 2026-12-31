import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../machine_reports/presentation/screens/internal_stop_screen.dart';
import '../../domain/enums/priority.dart';
import '../../domain/enums/work_order_type.dart';
import '../../domain/models/failure_category.dart';
import '../widgets/create_request/breakdown_fields.dart';
import '../widgets/create_request/create_request_controller.dart';
import '../widgets/photos/photo_picker_row.dart';

/// Super-simple breakdown report for production supervisors.
///
/// The machine is already chosen. One press on a trade sends the report;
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

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  bool get _mayLogInternalStop =>
      AppConfig.instance.internalStops != 'off' && AppConfig.instance.can('stop_log', orElse: true);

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

    return Scaffold(
      backgroundColor: CmmsColors.of(context).bg,
      bottomNavigationBar: Material(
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
                    label: label,
                    icon: icon,
                    loading: _submitting && _type == trade,
                    large: true,
                    expanded: true,
                    fitLabel: true,
                    onPressed: _submitting ? null : () => _submit(trade),
                  ),
                ),
              ],
            ]),
          ),
        ),
      ),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ScreenHeader.compact(
          title: isAr ? 'بلاغ عطل' : 'Report breakdown',
          subtitle: m.name.isEmpty ? m.code : '${m.code} · ${m.name}',
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(AppSpace.sm), children: [
            OpenBreakdownsNotice(machineId: m.id),
            FaultField(controller: _reason, type: null, enabled: !_submitting),
            gap,
            EvidenceFields(
              workOrderId: _draftId,
              photos: _photos,
              enabled: !_submitting,
              onPhotosChanged: (photos) => setState(() => _photos = photos),
              onVoiceChanged: (path) => setState(() => _voiceLocalPath = path),
            ),
            if (_mayLogInternalStop) ...[
            const SizedBox(height: AppSpace.xs),
            TextButton.icon(
              key: const Key('simple_breakdown_internal_stop'),
              onPressed: _submitting
                  ? null
                  : () => Navigator.of(context)
                      .push(MaterialPageRoute(builder: (_) => InternalStopScreen(initialMachine: m))),
              icon: const Icon(Icons.timer_outlined, size: AppIconSize.sm),
              label: Text([
                isAr ? 'مش عطل صيانة؟ سجّله توقف داخلي' : 'Not for maintenance? Log an internal stop',
                if (AppConfig.instance.internalStops == 'trial') isAr ? '(تجريبي)' : '(trial)',
              ].join(' ')),
            ),
            ],
          ]),
        ),
      ]),
    );
  }
}

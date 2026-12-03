import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../downtime/domain/enums/downtime_category.dart';
import '../../../work_orders/presentation/screens/create_repair_request_screen.dart';
import '../../domain/models/machine_model.dart';
import 'downtime_sheet/downtime_category_selector.dart';
import 'downtime_sheet/downtime_machine_identity_card.dart';
import 'downtime_sheet/downtime_reason_notes_section.dart';
import 'downtime_sheet/downtime_sheet_controller.dart';

/// Concept C bottom sheet for immediate shop-floor logging of an unplanned
/// downtime event. Use [DowntimeReportSheet.show] so the sheet gets the shared
/// Concept C surface (rounded top, drag handle, keyboard inset handling).
class DowntimeReportSheet extends StatefulWidget {
  final MachineModel machine;

  const DowntimeReportSheet({super.key, required this.machine});

  static Future<void> show(BuildContext context, MachineModel machine) {
    return showCSheet<void>(
      context: context,
      builder: (_) => DowntimeReportSheet(machine: machine),
    );
  }

  @override
  State<DowntimeReportSheet> createState() => _DowntimeReportSheetState();
}

class _DowntimeReportSheetState extends State<DowntimeReportSheet> {
  DowntimeCategory _selectedCategory = DowntimeCategory.mechanicalBreakdown;
  final TextEditingController _reasonController = TextEditingController();
  bool _isMaintenanceRequested = true;
  bool _isSubmitting = false;

  List<String> _quickReasons(BuildContext context) => [
        context.tr('ds_r_wire_break'),
        context.tr('ds_r_temp_high'),
        context.tr('ds_r_overload'),
        context.tr('ds_r_material'),
        context.tr('ds_r_pressure'),
        context.tr('ds_r_belt_slip'),
        context.tr('ds_r_voltage'),
      ];

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  Future<void> _submitDowntime() async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      await DowntimeSheetController.submitDowntime(
        context: context,
        machine: widget.machine,
        category: _selectedCategory,
        reasonText: _reasonController.text,
        isMaintenanceRequested: _isMaintenanceRequested,
      );
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DowntimeMachineIdentityCard(machine: widget.machine),
        const SizedBox(height: 18),
        DowntimeCategorySelector(
          selectedCategory: _selectedCategory,
          onCategorySelected: (cat) {
            setState(() {
              _selectedCategory = cat;
              _isMaintenanceRequested = cat.isMaintenance;
            });
          },
        ),
        const SizedBox(height: 18),
        DowntimeReasonNotesSection(
          reasonController: _reasonController,
          quickReasons: _quickReasons(context),
          onQuickReasonSelected: (reason) {
            _reasonController.text = reason;
          },
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                context.tr('ds_urgent'),
                style: TextStyle(
                  color: cTitleColor(context),
                  fontSize: 14.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            Switch(
              value: _isMaintenanceRequested,
              onChanged: (val) => setState(() => _isMaintenanceRequested = val),
              activeThumbColor: Colors.white,
              activeTrackColor: CPalette.done,
            ),
          ],
        ),
        const SizedBox(height: 4),
        CSoftButton(
          label: context.tr('ds_detailed_wo'),
          icon: Icons.assignment_rounded,
          height: 44,
          onPressed: () {
            final navigator = Navigator.of(context);
            final machine = widget.machine;
            navigator.pop();
            navigator.push(
              MaterialPageRoute(
                builder: (_) => CreateRepairRequestScreen(
                  initialMachine: machine,
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        CGradientButton(
          label: context.tr('ds_confirm'),
          loading: _isSubmitting,
          onPressed: _isSubmitting ? null : _submitDowntime,
        ),
      ],
    );
  }
}

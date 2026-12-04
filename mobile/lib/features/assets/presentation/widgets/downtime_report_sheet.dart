import 'package:flutter/material.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../downtime/domain/enums/downtime_category.dart';
import '../../../work_orders/presentation/screens/create_repair_request_screen.dart';
import '../../domain/models/machine_model.dart';
import 'downtime_sheet/downtime_category_selector.dart';
import 'downtime_sheet/downtime_machine_identity_card.dart';
import 'downtime_sheet/downtime_reason_notes_section.dart';
import 'downtime_sheet/downtime_sheet_controller.dart';

/// Bottom sheet for immediate shop-floor logging of an unplanned downtime
/// event, built on [AppSheet] with a pinned primary action.
class DowntimeReportSheet extends StatefulWidget {
  final MachineModel machine;

  const DowntimeReportSheet({super.key, required this.machine});

  static Future<void> show(BuildContext context, MachineModel machine) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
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
    final colors = CmmsColors.of(context);
    return AppSheet(
      title: context.tr('ds_title'),
      subtitle: '${widget.machine.name} · ${widget.machine.code}',
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DowntimeMachineIdentityCard(machine: widget.machine),
          const SizedBox(height: AppSpace.md),
          DowntimeCategorySelector(
            selectedCategory: _selectedCategory,
            onCategorySelected: (cat) {
              setState(() {
                _selectedCategory = cat;
                _isMaintenanceRequested = cat.isMaintenance;
              });
            },
          ),
          const SizedBox(height: AppSpace.md),
          DowntimeReasonNotesSection(
            reasonController: _reasonController,
            quickReasons: _quickReasons(context),
            onQuickReasonSelected: (reason) {
              _reasonController.text = reason;
            },
          ),
          const SizedBox(height: AppSpace.sm + 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  context.tr('ds_urgent'),
                  style: AppText.label(context).copyWith(color: colors.ink),
                ),
              ),
              Switch(
                value: _isMaintenanceRequested,
                onChanged: (val) =>
                    setState(() => _isMaintenanceRequested = val),
                activeThumbColor: colors.onBrand,
                activeTrackColor: colors.success,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.xs),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppButton.text(
              label: context.tr('ds_detailed_wo'),
              icon: Icons.assignment_rounded,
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
          ),
        ],
      ),
      actions: [
        AppButton.primary(
          label: context.tr('ds_confirm'),
          loading: _isSubmitting,
          expanded: true,
          onPressed: _isSubmitting ? null : _submitDowntime,
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../domain/models/repair_step_model.dart';
import '../../domain/models/work_order_model.dart';
import 'repair_step_item_tile.dart';
import 'wo_visuals.dart';

/// Interactive UI section for viewing and recording structured repair steps.
class StructuredRepairStepsSection extends StatefulWidget {
  final WorkOrderModel workOrder;
  final bool isEditable;
  final ValueChanged<List<RepairStepModel>> onStepsChanged;

  const StructuredRepairStepsSection({
    super.key,
    required this.workOrder,
    required this.isEditable,
    required this.onStepsChanged,
  });

  @override
  State<StructuredRepairStepsSection> createState() =>
      _StructuredRepairStepsSectionState();
}

class _StructuredRepairStepsSectionState
    extends State<StructuredRepairStepsSection> {
  late final List<RepairStepModel> _steps;
  final TextEditingController _descController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _steps = List<RepairStepModel>.from(widget.workOrder.repairSteps);
  }

  @override
  void dispose() {
    _descController.dispose();
    super.dispose();
  }

  void _addStep() {
    final desc = _descController.text.trim();
    if (desc.isEmpty) return;

    final step = RepairStepModel(
      id: 'step-${DateTime.now().millisecondsSinceEpoch}',
      description: desc,
      completedAt: DateTime.now(),
    );

    setState(() {
      _steps.add(step);
      _descController.clear();
    });
    widget.onStepsChanged(List.unmodifiable(_steps));
  }

  void _removeStep(int index) {
    setState(() => _steps.removeAt(index));
    widget.onStepsChanged(List.unmodifiable(_steps));
  }

  @override
  Widget build(BuildContext context) {
    return WoSection(
      title: context.tr('cwo_steps_title'),
      margin: EdgeInsets.zero,
      trailing: CStatusPill(
        label: '${_steps.length} ${context.tr('cwo_steps_unit')}',
        color: CPalette.sky,
      ),
      children: [
        if (widget.isEditable) _buildStepInputCard(context),
        if (_steps.isEmpty && !widget.isEditable)
          Text(
            context.tr('cwo_no_steps'),
            style: TextStyle(
              color: cMutedColor(context),
              fontSize: 12,
              fontStyle: FontStyle.italic,
            ),
          ),
        if (_steps.isNotEmpty)
          ...List.generate(
            _steps.length,
            (i) => RepairStepItemTile(
              index: i,
              step: _steps[i],
              isEditable: widget.isEditable,
              onRemove: () => _removeStep(i),
            ),
          ),
      ],
    );
  }

  Widget _buildStepInputCard(BuildContext context) {
    final style = TextStyle(color: cTitleColor(context), fontSize: 13);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _descController,
            style: style,
            decoration: cInputDecoration(
              context,
              hint: context.tr('cwo_step_action_hint'),
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: SizedBox(
              width: 120,
              child: CGradientButton(
                label: context.tr('cwo_add'),
                icon: Icons.add_rounded,
                height: 42,
                onPressed: _addStep,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

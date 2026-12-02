import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/models/repair_step_model.dart';
import '../../domain/models/spare_part_model.dart';
import '../../domain/models/work_order_model.dart';
import '../cubit/work_order_cubit.dart';
import '../cubit/work_order_state.dart';
import '../widgets/interactive_work_order_action_card.dart';
import '../widgets/live_mttr_timer_card.dart';
import '../widgets/live_downtime_counter_widget.dart';
import '../widgets/work_order_activity_timeline_widget.dart';
import '../widgets/work_order_priority_header_card.dart';
import '../widgets/work_order_repair_form_section.dart';
import '../widgets/work_order_status_timeline_bar.dart';
import '../widgets/wo_swipe_gradient_button.dart';
import '../widgets/wo_visuals.dart';

/// Screen detailing a specific Work Order with industrial 5-step lifecycle actions.
class WorkOrderDetailScreen extends StatefulWidget {
  final WorkOrderModel workOrder;

  const WorkOrderDetailScreen({super.key, required this.workOrder});

  @override
  State<WorkOrderDetailScreen> createState() => _WorkOrderDetailScreenState();
}

class _WorkOrderDetailScreenState extends State<WorkOrderDetailScreen> {
  Timer? _timer;
  int _elapsedSeconds = 0;
  final TextEditingController _rootCauseController = TextEditingController();
  final TextEditingController _actionsTakenController = TextEditingController();
  final TextEditingController _partNameController = TextEditingController();
  final TextEditingController _partQtyController = TextEditingController(
    text: '1',
  );
  List<RepairStepModel> _repairSteps = const [];
  String? _repairVoiceUrl;

  @override
  void initState() {
    super.initState();
    _rootCauseController.text = widget.workOrder.rootCause ?? '';
    _actionsTakenController.text = widget.workOrder.actionsTaken ?? '';
    _repairSteps = widget.workOrder.repairSteps;
    _repairVoiceUrl = widget.workOrder.repairVoiceUrl;

    if (widget.workOrder.status == WorkOrderStatus.inProgress &&
        widget.workOrder.startedAt != null) {
      _elapsedSeconds = DateTime.now()
          .difference(widget.workOrder.startedAt!)
          .inSeconds;
      _startTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsedSeconds++);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _rootCauseController.dispose();
    _actionsTakenController.dispose();
    _partNameController.dispose();
    _partQtyController.dispose();
    super.dispose();
  }

  String get _formattedTimer {
    final hours = _elapsedSeconds ~/ 3600;
    final minutes = (_elapsedSeconds % 3600) ~/ 60;
    final seconds = _elapsedSeconds % 60;
    return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  void _addSparePart() {
    final name = _partNameController.text.trim();
    final qty = int.tryParse(_partQtyController.text.trim()) ?? 1;

    if (name.isNotEmpty) {
      final part = SparePartModel(
        id: const Uuid().v4(),
        partNumber: 'PN-${const Uuid().v4().substring(0, 5).toUpperCase()}',
        name: name,
        quantityUsed: qty,
        unitCost: 45.0,
      );

      final currentUser = context.read<AuthCubit>().currentUser;
      context.read<WorkOrderCubit>().addSparePart(
        widget.workOrder.id,
        part,
        caller: currentUser,
      );
      _partNameController.clear();
      _partQtyController.text = '1';
    }
  }

  void _onCompleteRepairRequested(WorkOrderModel wo) {
    final currentUser = context.read<AuthCubit>().currentUser;
    context.read<WorkOrderCubit>().completeWorkOrder(
      wo.id,
      rootCause: _rootCauseController.text.trim().isNotEmpty
          ? _rootCauseController.text.trim()
          : 'Maintenance fix completed',
      actionsTaken: _actionsTakenController.text.trim().isNotEmpty
          ? _actionsTakenController.text.trim()
          : 'Machine components repaired & restored',
      repairSteps: _repairSteps,
      repairVoiceUrl: _repairVoiceUrl,
      caller: currentUser,
    );
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.tr('cwo_snack_repair_done')),
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.slateCard,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<WorkOrderCubit, WorkOrderState>(
      builder: (context, state) {
        WorkOrderModel wo = widget.workOrder;
        if (state is WorkOrderLoaded) {
          wo = state.allWorkOrders.firstWhere(
            (w) => w.id == widget.workOrder.id,
            orElse: () => widget.workOrder,
          );
        }

        final isCompleted =
            wo.status == WorkOrderStatus.completed ||
            wo.status == WorkOrderStatus.verified ||
            wo.status == WorkOrderStatus.verifiedClosed;
        final isTech = context.read<AuthCubit>().hasRole([
          UserRole.maintenanceTech,
        ]);

        final machine = woFindMachine(context, wo.machineId);
        final partsCount = wo.spareParts.fold<int>(
          0,
          (sum, p) => sum + p.quantityUsed,
        );
        final tiles = <Widget>[
          if (!isCompleted)
            LiveDowntimeCounterWidget.fromWorkOrder(
              wo,
              style: LiveDowntimeStyle.tile,
            ),
          if (wo.status == WorkOrderStatus.inProgress)
            LiveMttrTimerCard(formattedTimer: _formattedTimer),
          WoMetricTile(
            label: context.tr('cwo_spare_parts_short'),
            value: '$partsCount',
            valueColor: cTitleColor(context),
          ),
        ];

        return Scaffold(
          body: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                WorkOrderPriorityHeaderCard(workOrder: wo, machine: machine),
                WoOverlap(
                  overlap: 26,
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      child: _buildBody(
                        context,
                        wo,
                        isCompleted,
                        isTech,
                        tiles,
                      ),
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

  Widget _buildBody(
    BuildContext context,
    WorkOrderModel wo,
    bool isCompleted,
    bool isTech,
    List<Widget> tiles,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        WorkOrderStatusTimelineBar(currentStatus: wo.status),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < tiles.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: tiles[i]),
            ],
          ],
        ),
        const SizedBox(height: 14),
        InteractiveWorkOrderActionCard(
          workOrder: wo,
          onRepairStarted: _startTimer,
          onCompleteRepairRequested: () => _onCompleteRepairRequested(wo),
        ),
        const SizedBox(height: 14),
        WorkOrderRepairFormSection(
          workOrder: wo,
          isCompleted: isCompleted,
          isTech: isTech,
          rootCauseController: _rootCauseController,
          actionsTakenController: _actionsTakenController,
          partNameController: _partNameController,
          partQtyController: _partQtyController,
          onAddSparePart: _addSparePart,
          repairSteps: _repairSteps,
          onStepsChanged: (steps) => setState(() => _repairSteps = steps),
          repairVoiceUrl: _repairVoiceUrl,
          onRepairVoiceUrlChanged: (url) =>
              setState(() => _repairVoiceUrl = url),
        ),
        const SizedBox(height: 14),
        WorkOrderActivityTimelineWidget(
          activityLogs: wo.activityLogs,
          workOrder: wo,
        ),
        const SizedBox(height: 22),
        if (!isCompleted && wo.status == WorkOrderStatus.inProgress && isTech)
          WoSwipeGradientButton(
            label: context.tr('cwo_swipe_complete'),
            onSwipeCompleted: () {
              final u = context.read<AuthCubit>().currentUser;
              context.read<WorkOrderCubit>().completeWorkOrder(
                wo.id,
                rootCause: _rootCauseController.text.trim().isNotEmpty
                    ? _rootCauseController.text.trim()
                    : 'Maintenance fix completed',
                actionsTaken: _actionsTakenController.text.trim().isNotEmpty
                    ? _actionsTakenController.text.trim()
                    : 'Field repair completed',
                repairSteps: _repairSteps,
                repairVoiceUrl: _repairVoiceUrl,
                caller: u,
              );
              Navigator.of(context).pop();
            },
          ),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/models/work_order_model.dart';
import '../cubit/work_order_cubit.dart';
import '../cubit/work_order_state.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../auth/domain/models/user_model.dart';
import '../../../auth/domain/repositories/auth_repository.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/utils/bidi_text.dart';
import '../../../../core/auth/user_directory_helper.dart';
import 'wo_visuals.dart';
import '../../data/field_service.dart';
import '../../domain/field_facts.dart';
import '../../domain/logic/work_order_code.dart';

/// "Assign technician" bottom sheet built on [AppSheet]: work order summary,
/// speciality filter chips and the technicians. Tapping a name gives them the work.
///
/// Public API is unchanged: use [AssignTechnicianDialog.show].
class AssignTechnicianDialog extends StatefulWidget {
  final WorkOrderModel workOrder;

  const AssignTechnicianDialog({super.key, required this.workOrder});

  static Future<void> show(BuildContext context, WorkOrderModel workOrder) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => AssignTechnicianDialog(workOrder: workOrder),
    );
  }

  @override
  State<AssignTechnicianDialog> createState() => _AssignTechnicianDialogState();
}

class _AssignTechnicianDialogState extends State<AssignTechnicianDialog> {
  String? _selectedSpeciality;
  List<UserModel> _technicians = [];
  bool _isLoading = true;
  bool _failed = false;
  String? _assigningId;

  /// What each one is on now, as the server knows it; empty without a connection.
  Map<String, TechnicianLoad> _loads = const {};

  @override
  void initState() {
    super.initState();
    _loadTechnicians();
    _loadWork();
  }

  Future<void> _loadWork() async {
    try {
      final list = await const FieldService().technicians();
      if (mounted) setState(() => _loads = {for (final t in list) t.id: t});
    } catch (e) {
      debugPrint('AssignTechnicianDialog: $e');
    }
  }

  Future<void> _loadTechnicians() async {
    final repo = getIt<AuthRepository>();
    final speciality = _selectedSpeciality;

    // 1. Cache-First: Display locally cached technicians immediately with 0ms delay
    final localTechs = repo.getLocalUsersByRole(
      'TECHNICIAN',
      speciality: _selectedSpeciality,
    );

    UserDirectoryHelper.registerUsers(localTechs);
    setState(() {
      _technicians = localTechs;
      _isLoading = localTechs.isEmpty;
      _failed = false;
    });

    // 2. Background Refresh: Pull latest technician profiles from Supabase if online
    try {
      final remoteTechs = await repo
          .getUsersByRole('TECHNICIAN', speciality: _selectedSpeciality)
          .timeout(const Duration(seconds: 3));

      if (!mounted || speciality != _selectedSpeciality) return;
      UserDirectoryHelper.registerUsers(remoteTechs);
      setState(() {
        if (remoteTechs.isNotEmpty) _technicians = remoteTechs;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted || speciality != _selectedSpeciality) return;
      setState(() {
        _isLoading = false;
        _failed = _technicians.isEmpty;
      });
    }
  }

  Future<void> _assign(UserModel tech) async {
    final supervisor = context.read<AuthCubit>().currentUser;
    if (supervisor == null || _assigningId != null) return;
    // Already theirs: nothing to do.
    if (tech.id == widget.workOrder.assignedToTechnicianId) return Navigator.of(context).pop();
    setState(() => _assigningId = tech.id);
    UserDirectoryHelper.registerUser(tech);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final snack = context.trArgs('cwo_assign_snack', {'name': tech.name});
    final colors = CmmsColors.of(context);
    final done = await context.read<WorkOrderCubit>().assignTechnician(
      widget.workOrder.id,
      tech.id,
      supervisor.id,
      caller: supervisor,
      technicianName: tech.name,
    );
    if (mounted) navigator.pop();
    // A refusal is told by the listener around the app.
    if (!done) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(snack),
        behavior: SnackBarBehavior.floating,
        backgroundColor: colors.ink,
      ),
    );
  }

  /// Number of non-finished tickets currently assigned to [techId].
  int _activeTasks(WorkOrderState state, String techId) {
    if (state is! WorkOrderLoaded) return 0;
    return state.allWorkOrders
        .where(
          (wo) =>
              wo.assignedToTechnicianId == techId &&
              (wo.status == WorkOrderStatus.assigned ||
                  wo.status == WorkOrderStatus.inProgress ||
                  wo.status == WorkOrderStatus.pendingParts),
        )
        .length;
  }

  @override
  Widget build(BuildContext context) {
    final wo = widget.workOrder;

    return AppSheet(
      title: context.trArgs('cwo_assign_title', {'no': woNumber(wo)}),
      subtitle: context.trArgs('cwo_assign_sub', {
        'title': wo.title,
        'p': woPriorityLabel(context, wo.priority),
      }),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _filterChip(context.tr('cwo_dept_all'), null),
                const SizedBox(width: AppSpace.sm),
                _filterChip(context.tr('cwo_spec_electrical'), 'Electrical'),
                const SizedBox(width: AppSpace.sm),
                _filterChip(context.tr('cwo_spec_mechanical'), 'Mechanical'),
                const SizedBox(width: AppSpace.sm),
                _filterChip(specialtyLabel('welding', isAr: context.isArabic), 'Welding'),
                const SizedBox(width: AppSpace.sm),
                _filterChip(specialtyLabel('machining', isAr: context.isArabic), 'Machining'),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
          _buildTechnicianList(),
        ],
      ),
    );
  }

  Widget _buildTechnicianList() {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpace.xl),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_failed) {
      return ErrorView(
        message: context.isArabic ? 'أسماء الفنيين مظهرتش. جرّب تاني.' : 'The technicians did not load. Try again.',
        onRetry: _loadTechnicians,
      );
    }

    if (_technicians.isEmpty) {
      return EmptyView(
        icon: Icons.people_outline_rounded,
        title: context.tr('cwo_no_techs'),
        action: _selectedSpeciality != null
            ? AppButton.tonal(
                label: context.tr('cwo_show_all_techs'),
                icon: Icons.clear_all_rounded,
                onPressed: () {
                  setState(() => _selectedSpeciality = null);
                  _loadTechnicians();
                },
              )
            : null,
      );
    }

    final woState = context.watch<WorkOrderCubit>().state;
    int weight(UserModel u) {
      final load = _loads[u.id];
      return load == null ? 0 : (load.isBusy ? 1000 : 0) + load.orders;
    }

    // Free people first, once the server has said who is free.
    final technicians = [..._technicians]..sort((a, b) => weight(a).compareTo(weight(b)));
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < technicians.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpace.sm),
          _TechnicianRow(
            tech: technicians[i],
            load: _loads[technicians[i].id],
            activeTasks: _activeTasks(woState, technicians[i].id),
            selected: technicians[i].id == widget.workOrder.assignedToTechnicianId,
            assigning: technicians[i].id == _assigningId,
            onTap: _assigningId == null ? () => _assign(technicians[i]) : null,
          ),
        ],
      ],
    );
  }

  Widget _filterChip(String label, String? speciality) {
    final colors = CmmsColors.of(context);
    final selected = _selectedSpeciality == speciality;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) {
        setState(() => _selectedSpeciality = speciality);
        _loadTechnicians();
      },
      selectedColor: colors.brand.withValues(alpha: 0.14),
      backgroundColor: colors.surfaceAlt,
      side: BorderSide(color: selected ? colors.brand : colors.border),
      labelStyle: AppText.label(context).copyWith(
        color: selected ? colors.brand : colors.ink,
      ),
      showCheckmark: false,
    );
  }
}

class _TechnicianRow extends StatelessWidget {
  final UserModel tech;
  final int activeTasks;
  final TechnicianLoad? load;
  final bool selected;
  final bool assigning;
  final VoidCallback? onTap;

  const _TechnicianRow({
    required this.tech,
    required this.activeTasks,
    required this.load,
    required this.selected,
    required this.assigning,
    required this.onTap,
  });

  String _specialityLabel(BuildContext context) {
    final spec = tech.speciality?.toLowerCase();
    if (spec == 'electrical') return context.tr('cwo_spec_electrical');
    if (spec == 'mechanical') return context.tr('cwo_spec_mechanical');
    final name = specialtyLabel(spec, isAr: context.isArabic);
    return name.isNotEmpty ? name : tech.speciality ?? context.tr('maint_tech_default');
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final tasksLabel = load?.text(isAr: context.isArabic) ??
        (activeTasks == 0
            ? context.tr('cwo_tech_available')
            : context.trArgs('cwo_tech_active_tasks', {'n': '$activeTasks'}));
    final initial = tech.name.trim().isEmpty
        ? '?'
        : tech.name.trim().characters.first;

    return Material(
      color: selected
          ? colors.brand.withValues(alpha: 0.12)
          : colors.surfaceAlt,
      borderRadius: AppRadius.mdAll,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('assign_${tech.id}'),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.sm + 4,
            vertical: AppSpace.sm + 4,
          ),
          decoration: BoxDecoration(
            borderRadius: AppRadius.mdAll,
            border: Border.all(
              color: selected ? colors.brand : colors.border,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: colors.brand.withValues(alpha: 0.14),
                child: Text(
                  initial,
                  style: AppText.title(context).copyWith(
                    color: colors.brand,
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.sm + 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tech.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: textDirectionFor(tech.name),
                      style: AppText.label(context).copyWith(
                        color: colors.ink,
                        fontSize: 14.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_specialityLabel(context)} · $tasksLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption(context).copyWith(
                        color: load?.isBusy ?? false ? colors.warning : colors.inkMuted,
                        fontWeight: load?.isBusy ?? false ? FontWeight.w700 : null,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              if (assigning)
                const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
              else
                Icon(
                  selected ? Icons.check_circle_rounded : Icons.person_add_alt_1_rounded,
                  color: selected ? colors.success : colors.brand,
                  size: 22,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

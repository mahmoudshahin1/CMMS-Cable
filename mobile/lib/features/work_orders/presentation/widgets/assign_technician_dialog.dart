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
import '../../../auth/data/mock_users.dart';
import 'wo_visuals.dart';
import '../../domain/logic/work_order_code.dart';

/// "Assign technician" bottom sheet built on [AppSheet]: work order summary,
/// speciality filter chips, selectable technician rows (initial avatar /
/// speciality / active tasks), and a pinned "assign & notify" button.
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
  String? _selectedTechId;

  @override
  void initState() {
    super.initState();
    _selectedTechId = widget.workOrder.assignedToTechnicianId;
    _loadTechnicians();
  }

  Future<void> _loadTechnicians() async {
    final repo = getIt<AuthRepository>();

    // 1. Cache-First: Display locally cached technicians immediately with 0ms delay
    final localTechs = repo.getLocalUsersByRole(
      'TECHNICIAN',
      speciality: _selectedSpeciality,
    );

    if (localTechs.isNotEmpty) {
      _technicians = localTechs;
      _isLoading = false;
      UserDirectoryHelper.registerUsers(localTechs);
      if (mounted) setState(() {});
    } else {
      setState(() {
        _isLoading = true;
      });
    }

    // 2. Background Refresh: Pull latest technician profiles from Supabase if online
    try {
      final remoteTechs = await repo
          .getUsersByRole('TECHNICIAN', speciality: _selectedSpeciality)
          .timeout(const Duration(seconds: 3));

      if (remoteTechs.isNotEmpty && mounted) {
        UserDirectoryHelper.registerUsers(remoteTechs);
        setState(() {
          _technicians = remoteTechs;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (_technicians.isEmpty) {
        final fallbackTechs = MockUsers.getTechnicians(
          speciality: _selectedSpeciality,
        );
        UserDirectoryHelper.registerUsers(fallbackTechs);
        if (mounted) {
          setState(() {
            _technicians = fallbackTechs;
            _isLoading = false;
          });
        }
      }
    }
  }

  void _assign(UserModel tech, UserModel? supervisor) {
    UserDirectoryHelper.registerUser(tech);
    if (supervisor != null) {
      UserDirectoryHelper.registerUser(supervisor);
    }
    final messenger = ScaffoldMessenger.of(context);
    final snack = context.trArgs('cwo_assign_snack', {'name': tech.name});
    final colors = CmmsColors.of(context);
    context.read<WorkOrderCubit>().assignTechnician(
      widget.workOrder.id,
      tech.id,
      supervisor?.id ?? 'supervisor',
      caller: supervisor,
      technicianName: tech.name,
    );
    Navigator.of(context).pop();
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
    final supervisor = context.read<AuthCubit>().currentUser;
    final wo = widget.workOrder;
    UserModel? selected;
    for (final t in _technicians) {
      if (t.id == _selectedTechId) selected = t;
    }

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
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
          _buildTechnicianList(),
        ],
      ),
      actions: [
        AppButton.primary(
          label: context.tr('cwo_assign_notify'),
          icon: Icons.send_rounded,
          onPressed: selected == null
              ? null
              : () => _assign(selected!, supervisor),
        ),
      ],
    );
  }

  Widget _buildTechnicianList() {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpace.xl),
        child: Center(child: CircularProgressIndicator()),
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < _technicians.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpace.sm),
          _TechnicianRow(
            tech: _technicians[i],
            activeTasks: _activeTasks(woState, _technicians[i].id),
            selected: _technicians[i].id == _selectedTechId,
            onTap: () => setState(() => _selectedTechId = _technicians[i].id),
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
  final bool selected;
  final VoidCallback onTap;

  const _TechnicianRow({
    required this.tech,
    required this.activeTasks,
    required this.selected,
    required this.onTap,
  });

  String _specialityLabel(BuildContext context) {
    final spec = tech.speciality?.toLowerCase();
    if (spec == 'electrical') return context.tr('cwo_spec_electrical');
    if (spec == 'mechanical') return context.tr('cwo_spec_mechanical');
    return tech.speciality ?? context.tr('maint_tech_default');
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final tasksLabel = activeTasks == 0
        ? context.tr('cwo_tech_available')
        : context.trArgs('cwo_tech_active_tasks', {'n': '$activeTasks'});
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
                        color: colors.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? colors.success : colors.inkMuted,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

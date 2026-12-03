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
import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../../core/auth/user_directory_helper.dart';
import '../../../auth/data/mock_users.dart';
import 'wo_visuals.dart';

/// Concept C "assign technician" bottom sheet: work order summary, department
/// filter chips, selectable technician rows (initial avatar / department /
/// active tasks) and a gradient "assign & notify" button.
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
      barrierColor: Colors.black.withValues(alpha: 0.45),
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
    final darkSnack = context.isDarkMode;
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
        backgroundColor: darkSnack
            ? AppColors.slateCard
            : AppColors.energyaDeepNavy,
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
    final maxHeight = MediaQuery.of(context).size.height * 0.88;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final wo = widget.workOrder;
    UserModel? selected;
    for (final t in _technicians) {
      if (t.id == _selectedTechId) selected = t;
    }

    return Container(
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        color: cCardColor(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(20, 10, 20, 16 + bottomInset),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(
                  color: context.isDarkMode
                      ? AppColors.slateBorder
                      : const Color(0xFFD5DEEC),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              context.trArgs('cwo_assign_title', {'no': woNumber(wo.id)}),
              style: TextStyle(
                color: cTitleColor(context),
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              context.trArgs('cwo_assign_sub', {
                'title': wo.title,
                'p': woPriorityLabel(context, wo.priority),
              }),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: cMutedColor(context),
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 14),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _filterChip(context.tr('cwo_dept_all'), null),
                  const SizedBox(width: 8),
                  _filterChip(context.tr('cwo_spec_electrical'), 'Electrical'),
                  const SizedBox(width: 8),
                  _filterChip(context.tr('cwo_spec_mechanical'), 'Mechanical'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Flexible(child: _buildTechnicianList()),
            const SizedBox(height: 14),
            CGradientButton(
              label: context.tr('cwo_assign_notify'),
              icon: Icons.send_rounded,
              onPressed: selected == null
                  ? null
                  : () => _assign(selected!, supervisor),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTechnicianList() {
    if (_isLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_technicians.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CIconTile(
                icon: Icons.people_outline_rounded,
                color: CPalette.sky,
                size: 56,
              ),
              const SizedBox(height: 12),
              Text(
                context.tr('cwo_no_techs'),
                style: TextStyle(
                  color: cMutedColor(context),
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (_selectedSpeciality != null) ...[
                const SizedBox(height: 12),
                CSoftButton(
                  label: context.tr('cwo_show_all_techs'),
                  icon: Icons.clear_all_rounded,
                  height: 40,
                  onPressed: () {
                    setState(() => _selectedSpeciality = null);
                    _loadTechnicians();
                  },
                ),
              ],
            ],
          ),
        ),
      );
    }

    final woState = context.watch<WorkOrderCubit>().state;
    return ListView.separated(
      shrinkWrap: true,
      physics: const BouncingScrollPhysics(),
      itemCount: _technicians.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final tech = _technicians[i];
        return _TechnicianRow(
          tech: tech,
          activeTasks: _activeTasks(woState, tech.id),
          selected: tech.id == _selectedTechId,
          onTap: () => setState(() => _selectedTechId = tech.id),
        );
      },
    );
  }

  Widget _filterChip(String label, String? speciality) {
    return CChip(
      label: label,
      selected: _selectedSpeciality == speciality,
      selectedColor: CPalette.blue,
      onTap: () {
        setState(() => _selectedSpeciality = speciality);
        _loadTechnicians();
      },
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
    final dark = context.isDarkMode;
    final tasksLabel = activeTasks == 0
        ? context.tr('cwo_tech_available')
        : context.trArgs('cwo_tech_active_tasks', {'n': '$activeTasks'});
    final initial = tech.name.trim().isEmpty
        ? '?'
        : tech.name.trim().characters.first;

    return Material(
      color: selected
          ? (dark
                ? CPalette.sky.withValues(alpha: 0.14)
                : const Color(0xFFF0F8FE))
          : Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? CPalette.sky : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: dark
                    ? AppColors.darkNavy
                    : const Color(0xFFE1E8F2),
                child: Text(
                  initial,
                  style: TextStyle(
                    color: dark ? CPalette.sky : CPalette.blue,
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tech.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: cTitleColor(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${_specialityLabel(context)} · $tasksLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: cMutedColor(context),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? CPalette.done : cMutedColor(context),
                size: 24,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

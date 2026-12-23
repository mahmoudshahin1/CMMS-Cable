import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/status_styles.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../domain/enums/machine_status.dart';
import '../../domain/models/machine_model.dart';
import '../cubit/machine_cubit.dart';
import '../cubit/machine_state.dart';
import 'machine_detail_screen.dart';

bool isMachineRunning(MachineModel m) => const {MachineStatus.running, MachineStatus.partial, MachineStatus.idle}.contains(m.status);

/// The machines behind a number on a home page: stopped ones first, each opens its own page.
/// It reads the live list, so a machine that starts again leaves "stopped" by itself.
class MachineListScreen extends StatelessWidget {
  final String title;
  final bool Function(MachineModel) where;
  const MachineListScreen({super.key, required this.title, required this.where});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final state = context.watch<MachineCubit>().state;
    final machines = state is MachineLoaded ? state.allMachines.where(where).toList() : <MachineModel>[];
    machines.sort((a, b) {
      final running = (isMachineRunning(a) ? 1 : 0) - (isMachineRunning(b) ? 1 : 0);
      return running != 0 ? running : a.code.compareTo(b.code);
    });
    return Scaffold(
      backgroundColor: colors.bg,
      body: Column(children: [
        ScreenHeader.compact(title: '$title (${machines.length})'),
        Expanded(
          child: state is! MachineLoaded
              ? const LoadingView(itemCount: 5)
              : machines.isEmpty
                  ? EmptyView(icon: Icons.check_circle_outline_rounded, title: isAr ? 'مفيش ماكينات هنا' : 'No machines here')
                  : ListView.separated(
                      padding: const EdgeInsets.all(AppSpace.sm),
                      itemCount: machines.length,
                      separatorBuilder: (_, __) => const SizedBox(height: AppSpace.xs),
                      itemBuilder: (_, i) {
                        final m = machines[i];
                        return RecordRow(
                          key: Key('machine_row_${m.code}'),
                          code: m.code,
                          icon: isoForDepartment(m.effectiveDepartmentCode),
                          title: m.name.isNotEmpty ? m.name : m.code,
                          titleMaxLines: 1,
                          subtitle: m.departmentLabel(isAr),
                          tint: MachineStatusStyle.of(m.status, brightness: Theme.of(context).brightness).fg,
                          badges: [StatusChip.machine(context, m.status, compact: true)],
                          onTap: () => Navigator.of(context).push(MaterialPageRoute(
                              builder: (_) => MachineDetailScreen(machineCode: m.code))),
                        );
                      },
                    ),
        ),
      ]),
    );
  }
}

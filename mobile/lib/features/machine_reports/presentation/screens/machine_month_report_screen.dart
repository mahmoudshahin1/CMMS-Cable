import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/departments/department_catalog.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/department_chip_bar.dart';
import '../../../../core/widgets/department_names_builder.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../data/machine_report_repository.dart';
import '../../domain/models/machine_report.dart';
import '../report_format.dart';
import '../widgets/report_widgets.dart';

/// One month of the engineer's departments: how much the machines ran, which
/// ones stopped and why. Machines that never stopped are folded away.
class MachineMonthReportScreen extends StatefulWidget {
  final MachineReportRepository repository;
  const MachineMonthReportScreen({super.key, this.repository = const MachineReportRepository()});

  @override
  State<MachineMonthReportScreen> createState() => _MachineMonthReportScreenState();
}

class _MachineMonthReportScreenState extends State<MachineMonthReportScreen> {
  final DateTime _thisMonth = DateTime(DateTime.now().year, DateTime.now().month);
  late DateTime _month = _thisMonth;
  String? _department;
  MachineReport? _report;
  bool _failed = false;

  bool get _isCurrent => _month == _thisMonth;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final month = _month;
    try {
      final report = await widget.repository.report(month, DateTime(month.year, month.month + 1));
      if (mounted && month == _month) {
        setState(() {
          _report = report;
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted && month == _month) setState(() => _failed = true);
    }
  }

  void _shift(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
      _report = null;
      _failed = false;
    });
    _load();
  }

  void _retry() {
    setState(() => _failed = false);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final owned = context.read<AuthCubit>().currentUser?.allDepartmentCodes ?? const <String>[];
    final report = _report?.where((r) => owned.isEmpty || owned.contains(r.department));

    return Scaffold(
      backgroundColor: colors.bg,
      body: Column(children: [
        ScreenHeader.compact(title: isAr ? 'تقرير الماكينات' : 'Machine report'),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.sm, AppSpace.sm, 0),
          child: _MonthStepper(
            label: '${context.monthName(_month.month)} ${_month.year}',
            onPrevious: () => _shift(-1),
            onNext: _isCurrent ? null : () => _shift(1),
          ),
        ),
        Expanded(
          child: _failed
              ? ErrorView(
                  message: isAr ? 'مفيش اتصال. حاول تاني.' : 'No connection. Try again.',
                  onRetry: _retry,
                )
              : report == null
                  ? const LoadingView(itemCount: 3)
                  : report.rows.isEmpty
                      ? EmptyView(icon: Icons.bar_chart_rounded, title: isAr ? 'مفيش بيانات' : 'No data')
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: DepartmentNamesBuilder(builder: (context) => _body(context, report)),
                        ),
        ),
      ]),
    );
  }

  Widget _body(BuildContext context, MachineReport all) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final departments = all.departments;
    final department = departments.contains(_department) ? _department : null;
    final report = all.ofDepartment(department);
    final stopped = report.stopped;
    // The status is today's, so it can only be compared with the running month.
    final unexplained = _isCurrent ? report.unexplained : const <MachineReportRow>[];
    final healthy = report.rows.where((r) => !r.split.hasStop && !unexplained.contains(r)).toList();

    final cards = [
      RunSummaryCard(
        report: report,
        title: department == null
            ? (isAr ? 'كل الماكينات' : 'All machines')
            : DepartmentCatalog.labelFor(department, isArabic: isAr),
      ),
      ReportListCard(
        title: isAr ? 'ماكينات وقفت' : 'Machines that stopped',
        trailing: '${stopped.length}',
        emptyText: isAr ? 'مفيش توقفات متسجلة في الشهر ده.' : 'No stops were recorded this month.',
        children: [
          for (final r in stopped)
            StoppedMachineRow(
              row: r,
              showDepartment: department == null && departments.length > 1,
              showStatus: _isCurrent,
            ),
        ],
      ),
      if (unexplained.isNotEmpty)
        MachineCodesFold(
          icon: Icons.warning_amber_rounded,
          tone: colors.warning,
          title: isAr ? 'واقفة دلوقتي من غير بلاغ' : 'Stopped now without a report',
          note: isAr ? 'ساعات وقوفها مش محسوبة' : 'Their stopped hours are not counted',
          rows: unexplained,
        ),
      if (healthy.isNotEmpty)
        MachineCodesFold(
          icon: Icons.check_circle_rounded,
          tone: colors.success,
          title: isAr ? 'شغالة من غير توقف' : 'Ran without a stop',
          rows: healthy,
        ),
    ];

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: AppSpace.lg),
      children: [
        if (departments.length > 1)
          DepartmentChipBar(
            availableDepartmentCodes: departments,
            selectedDepartmentCode: department,
            onDepartmentCodeSelected: (code) => setState(() => _department = code),
          )
        else
          const SizedBox(height: AppSpace.sm),
        for (var i = 0; i < cards.length; i++)
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.sm, 0, AppSpace.sm, AppSpace.sm),
            child: AppEntrance(index: i, child: cards[i]),
          ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpace.sm),
          child: ReportFootnote(),
        ),
      ],
    );
  }
}

class _MonthStepper extends StatelessWidget {
  final String label;
  final VoidCallback onPrevious;
  final VoidCallback? onNext;
  const _MonthStepper({required this.label, required this.onPrevious, required this.onNext});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: AppRadius.mdAll,
        border: Border.all(color: colors.border),
      ),
      child: Row(children: [
        IconButton(
          key: const Key('month_previous'),
          onPressed: onPrevious,
          tooltip: isAr ? 'الشهر اللي قبله' : 'Previous month',
          color: colors.brand,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(child: Text(label, textAlign: TextAlign.center, style: AppText.label(context))),
        IconButton(
          key: const Key('month_next'),
          onPressed: onNext,
          tooltip: isAr ? 'الشهر اللي بعده' : 'Next month',
          color: colors.brand,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ]),
    );
  }
}

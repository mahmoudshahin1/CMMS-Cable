import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/departments/department_catalog.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../data/machine_report_repository.dart';
import '../../domain/models/machine_month_row.dart';

/// Per-month report for engineers: for each of their departments, how long each
/// machine ran, how long it was down, how many breakdowns and internal stops.
class MachineMonthReportScreen extends StatefulWidget {
  final MachineReportRepository? repository;
  const MachineMonthReportScreen({super.key, this.repository});

  @override
  State<MachineMonthReportScreen> createState() => _MachineMonthReportScreenState();
}

class _MachineMonthReportScreenState extends State<MachineMonthReportScreen> {
  late final MachineReportRepository _repo = widget.repository ?? MachineReportRepository();
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  List<MachineMonthRow>? _rows;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _rows = null;
      _error = null;
    });
    try {
      final rows = await _repo.monthReport(_month);
      if (mounted) setState(() => _rows = rows);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _shift(int delta) {
    setState(() => _month = DateTime(_month.year, _month.month + delta));
    _load();
  }

  String _monthLabel(bool isAr) {
    const ar = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
    const en = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    return '${(isAr ? ar : en)[_month.month - 1]} ${_month.year}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final user = context.read<AuthCubit>().currentUser;
    final owned = user?.allDepartmentCodes ?? const <String>[];
    final rows = (_rows ?? const <MachineMonthRow>[])
        .where((r) => owned.isEmpty || owned.contains(r.department.toLowerCase()) || owned.contains(r.department))
        .toList();
    final depts = <String>[];
    for (final r in rows) {
      if (!depts.contains(r.department)) depts.add(r.department);
    }

    return Scaffold(
      backgroundColor: colors.bg,
      body: Column(children: [
        ScreenHeader.compact(title: isAr ? 'تقرير الماكينات' : 'Machine report'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.md, vertical: AppSpace.sm),
          child: Row(children: [
            IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left_rounded)),
            Expanded(
              child: Text(_monthLabel(isAr), textAlign: TextAlign.center, style: AppText.title(context)),
            ),
            IconButton(onPressed: () => _shift(1), icon: const Icon(Icons.chevron_right_rounded)),
          ]),
        ),
        Expanded(
          child: _error != null
              ? EmptyView(
                  icon: Icons.cloud_off_rounded,
                  title: isAr ? 'مفيش اتصال. حاول تاني.' : 'No connection. Try again.',
                )
              : _rows == null
                  ? const LoadingView(itemCount: 3)
                  : rows.isEmpty
                      ? EmptyView(icon: Icons.bar_chart_rounded, title: isAr ? 'مفيش بيانات' : 'No data')
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView(
                            padding: const EdgeInsets.all(AppSpace.md),
                            children: [
                              for (final d in depts) ...[
                                _DeptSection(
                                  code: d,
                                  rows: rows.where((r) => r.department == d).toList(),
                                ),
                                const SizedBox(height: AppSpace.md),
                              ],
                            ],
                          ),
                        ),
        ),
      ]),
    );
  }
}

class _DeptSection extends StatelessWidget {
  final String code;
  final List<MachineMonthRow> rows;
  const _DeptSection({required this.code, required this.rows});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    double sum(double Function(MachineMonthRow) f) => rows.fold(0, (a, r) => a + f(r));
    String h(double v) => v.toStringAsFixed(1);
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(DepartmentCatalog.labelFor(code, isArabic: isAr), style: AppText.heading(context)),
        const SizedBox(height: AppSpace.sm),
        Row(children: [
          _num(context, h(sum((r) => r.runningHours)), isAr ? 'ساعات تشغيل' : 'Running h', colors.success),
          _num(context, h(sum((r) => r.downtimeHours)), isAr ? 'ساعات أعطال' : 'Breakdown h', colors.danger),
          _num(context, h(sum((r) => r.internalStopHours)), isAr ? 'توقف داخلي' : 'Internal h', colors.warning),
        ]),
        const Divider(height: AppSpace.lg),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Expanded(
                flex: 3,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.code, style: AppText.label(context)),
                  Text(
                    '${isAr ? 'أعطال' : 'Breakdowns'}: ${r.breakdownCount}'
                    '${r.internalStopCount > 0 ? ' · ${isAr ? 'توقفات' : 'stops'}: ${r.internalStopCount}' : ''}',
                    style: AppText.caption(context, color: colors.inkMuted),
                  ),
                ]),
              ),
              Expanded(
                flex: 2,
                child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('${h(r.runningHours)} ${isAr ? 'س' : 'h'}', style: AppText.label(context, color: colors.success)),
                  Text('${r.runningPercent}%', style: AppText.caption(context, color: colors.inkMuted)),
                ]),
              ),
            ]),
          ),
      ]),
    );
  }

  Widget _num(BuildContext context, String v, String label, Color c) => Expanded(
        child: Column(children: [
          Text(v, style: AppText.title(context, color: c)),
          Text(label, style: AppText.caption(context, color: CmmsColors.of(context).inkMuted), textAlign: TextAlign.center),
        ]),
      );
}

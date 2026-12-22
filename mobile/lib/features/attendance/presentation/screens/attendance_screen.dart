import 'package:flutter/material.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/departments/department_catalog.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/errors/friendly_error.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/share/excel_book.dart';
import '../../../machine_reports/presentation/report_format.dart';
import '../../data/attendance_file.dart';
import '../../data/attendance_repository.dart';
import '../../domain/attendance_month.dart';

/// One day of one department: each worker's attendance and overtime. The second
/// tab adds the company month up.
class AttendanceScreen extends StatefulWidget {
  final AttendanceRepository repository;
  const AttendanceScreen({super.key, this.repository = const AttendanceRepository()});

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  final _config = AppConfig.instance;
  List<Employee>? _employees;
  Map<String, Map<String, DayMark>> _marks = const {};
  String? _department;
  late DateTime _day;
  late AttendanceMonth _month;
  bool _report = false;
  bool _busy = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _day = DateTime(now.year, now.month, now.day);
    _month = AttendanceMonth.of(_day, _config.monthStartDay);
    _start();
  }

  List<Employee> get _team => [for (final e in _employees ?? const <Employee>[]) if (e.department == _department) e];

  Future<void> _start() async {
    try {
      final list = await widget.repository.employees();
      if (!mounted) return;
      setState(() {
        _employees = list;
        _department ??= list.firstOrNull?.department;
        _error = null;
      });
      await _loadMarks();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _loadMarks() async {
    final ids = [for (final e in _team) e.id];
    if (ids.isEmpty) return;
    try {
      final marks = await widget.repository.marks(ids, _month.start, _month.end);
      if (mounted) setState(() => _marks = marks);
    } catch (e) {
      if (mounted) _say(friendlyError(e, context.isArabic));
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  DayMark _mark(Employee e, [DateTime? day]) => _marks[e.id]?[dayKey(day ?? _day)] ?? const DayMark();

  void _goTo(DateTime day) {
    final month = AttendanceMonth.of(day, _config.monthStartDay);
    final changed = month.start != _month.start;
    setState(() => (_day = day, _month = month));
    if (changed) _loadMarks();
  }

  Future<void> _put(Map<String, DayMark> changes) async {
    if (changes.isEmpty || _busy) return;
    final before = _marks;
    setState(() {
      _busy = true;
      _marks = {
        ...before,
        for (final c in changes.entries) c.key: {...?before[c.key], dayKey(_day): c.value},
      };
    });
    try {
      await widget.repository.save(_day, changes);
    } catch (e) {
      if (mounted) {
        setState(() => _marks = before);
        _say(friendlyError(e, context.isArabic));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Color _tone(BuildContext context, String kind) {
    final colors = CmmsColors.of(context);
    return switch (_config.dayKinds.where((k) => k.code == kind).firstOrNull?.group) {
      'present' => colors.success,
      'leave' => colors.brand,
      'absent' => colors.danger,
      _ => colors.inkMuted,
    };
  }

  Future<void> _edit(Employee e) async {
    final isAr = context.isArabic;
    final picked = await showAppSheet<DayMark>(
      context,
      title: e.name,
      subtitle: e.code,
      body: (sheet) {
        var mark = _mark(e);
        return StatefulBuilder(
          builder: (sheet, set) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: AppSpace.xs, runSpacing: AppSpace.xxs, children: [
              for (final k in _config.dayKinds)
                ChoiceChip(
                  key: Key('kind_${k.code}'),
                  label: Text(k.label(isAr)),
                  showCheckmark: false,
                  selected: mark.kind == k.code,
                  onSelected: (_) => set(() => mark = mark.copyWith(kind: mark.kind == k.code ? '' : k.code)),
                ),
            ]),
            const SizedBox(height: AppSpace.sm),
            Row(children: [
              Expanded(child: Text(isAr ? 'إضافي (ساعات)' : 'Overtime (hours)', style: AppText.label(sheet))),
              IconButton.outlined(
                tooltip: isAr ? 'نقّص' : 'Less',
                onPressed: mark.overtime <= 0 ? null : () => set(() => mark = mark.copyWith(overtime: mark.overtime - 0.5)),
                icon: const Icon(Icons.remove_rounded),
              ),
              SizedBox(width: 52, child: Text(_hours(mark.overtime), textAlign: TextAlign.center, style: AppText.heading(sheet))),
              IconButton.outlined(
                key: const Key('overtime_more'),
                tooltip: isAr ? 'زوّد' : 'More',
                onPressed: mark.overtime >= 24 ? null : () => set(() => mark = mark.copyWith(overtime: mark.overtime + 0.5)),
                icon: const Icon(Icons.add_rounded),
              ),
            ]),
            const SizedBox(height: AppSpace.sm),
            AppButton.primary(label: isAr ? 'حفظ' : 'Save', expanded: true, large: true, onPressed: () => Navigator.of(sheet).pop(mark)),
          ]),
        );
      },
    );
    if (picked != null) await _put({e.id: picked});
  }

  Future<void> _share(List<Employee> team) async {
    final isAr = context.isArabic;
    try {
      await shareExcel(
        buildAttendanceFile(
          team: team,
          marks: _marks,
          month: _month,
          kinds: _config.dayKinds,
          department: DepartmentCatalog.labelFor(_department!, isArabic: isAr),
          isArabic: isAr,
        ),
        'attendance-${team.length == 1 ? team.single.code : _department}-${dayKey(_month.end).substring(0, 7)}.xlsx',
      );
    } catch (e) {
      if (mounted) _say(friendlyError(e, isAr));
    }
  }

  /// One worker's month, day by day.
  Future<void> _showMonth(Employee e) {
    final isAr = context.isArabic;
    final marks = _marks[e.id] ?? const <String, DayMark>{};
    final recorded = [for (final d in _month.days) if (marks[dayKey(d)] case final m? when !m.isEmpty) (d, m)];
    return showAppSheet<void>(
      context,
      title: e.name,
      subtitle: e.code,
      body: (sheet) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (recorded.isEmpty) Text(isAr ? 'مفيش أيام متسجلة' : 'No days recorded', style: AppText.body(sheet)),
        for (final (d, m) in recorded)
          KeyValueRow(
            label: '${_weekdays(isAr)[d.weekday - 1]} ${d.day}/${d.month}',
            value: [
              _config.dayKinds.where((k) => k.code == m.kind).firstOrNull?.label(isAr) ?? m.kind,
              if (m.overtime > 0) '+${_hours(m.overtime)} ${isAr ? 'س' : 'h'}',
            ].join('  '),
            valueColor: _tone(sheet, m.kind),
          ),
        const SizedBox(height: AppSpace.sm),
        AppButton.tonal(
          label: isAr ? 'ابعت تقريره Excel' : 'Share this report',
          icon: Icons.ios_share_rounded,
          expanded: true,
          onPressed: () => _share([e]),
        ),
      ]),
    );
  }

  static List<String> _weekdays(bool isAr) => isAr
      ? const ['الاتنين', 'التلات', 'الأربع', 'الخميس', 'الجمعة', 'السبت', 'الأحد']
      : const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  static String _hours(double h) => h == h.roundToDouble() ? '${h.round()}' : h.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final employees = _employees;
    final departments = {for (final e in employees ?? const <Employee>[]) e.department}.toList();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final isRest = _config.restDays.contains(_day.weekday % 7);
    final unmarked = [for (final e in _team) if (_mark(e).kind.isEmpty) e];

    Widget body;
    if (employees == null) {
      body = _error == null ? const LoadingView(itemCount: 5) : ErrorView(message: friendlyError(_error!, isAr), onRetry: _start);
    } else if (employees.isEmpty) {
      body = EmptyView(icon: Icons.groups_rounded, title: isAr ? 'مفيش موظفين متسجلين. الأدمن يضيفهم من الويب.' : 'No workers yet. The admin adds them on the web.');
    } else {
      body = ListView(padding: const EdgeInsets.all(AppSpace.sm), children: [
        if (departments.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.xs),
            child: DropdownButtonFormField<String>(
              key: const Key('attendance_department'),
              initialValue: _department,
              isExpanded: true,
              items: [
                for (final d in departments)
                  DropdownMenuItem(value: d, child: Text(DepartmentCatalog.labelFor(d, isArabic: isAr))),
              ],
              onChanged: (d) {
                setState(() => (_department = d, _marks = const {}));
                _loadMarks();
              },
            ),
          ),
        SegmentedTabs<bool>(
          items: [
            SegmentedTabItem(value: false, label: isAr ? 'تسجيل اليوم' : 'Record a day'),
            SegmentedTabItem(value: true, label: isAr ? 'تقرير الشهر' : 'Month report'),
          ],
          selected: _report,
          onChanged: (v) => setState(() => _report = v),
        ),
        const SizedBox(height: AppSpace.xs),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(children: [
            IconButton(
              tooltip: isAr ? 'اللي قبله' : 'Previous',
              onPressed: () => _goTo(_report ? _month.shift(-1).start : DateTime(_day.year, _day.month, _day.day - 1)),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Text(
                _report
                    ? '${context.monthName(_month.end.month)} ${_month.end.year}\n${context.dayName(_month.start)} - ${context.dayName(_month.end)}'
                    : '${_weekdays(isAr)[_day.weekday - 1]} ${context.dayName(_day)}',
                textAlign: TextAlign.center,
                style: AppText.label(context),
              ),
            ),
            IconButton(
              tooltip: isAr ? 'اللي بعده' : 'Next',
              onPressed: _report && _month.end.isAfter(today) || !_report && _day.difference(today).inDays >= 60
                  ? null
                  : () => _goTo(_report ? _month.shift(1).start : DateTime(_day.year, _day.month, _day.day + 1)),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ]),
        ),
        const SizedBox(height: AppSpace.xs),
        if (!_report) ...[
          if (unmarked.isNotEmpty && !_day.isAfter(today))
            AppButton.tonal(
              key: const Key('attendance_fill'),
              label: isRest
                  ? (isAr ? 'راحة للـ ${unmarked.length} الباقيين' : 'Day off for the other ${unmarked.length}')
                  : (isAr ? 'حضور للـ ${unmarked.length} الباقيين' : 'Present for the other ${unmarked.length}'),
              icon: Icons.done_all_rounded,
              expanded: true,
              onPressed: _busy ? null : () => _put({for (final e in unmarked) e.id: _mark(e).copyWith(kind: isRest ? 'rest' : 'present')}),
            ),
          for (final e in _team)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: Builder(builder: (context) {
                final mark = _mark(e);
                final tone = _tone(context, mark.kind);
                final kind = _config.dayKinds.where((k) => k.code == mark.kind).firstOrNull?.label(isAr);
                return AppCard(
                  key: Key('worker_${e.code}'),
                  onTap: () => _edit(e),
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm, vertical: AppSpace.xs),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(e.name, style: AppText.label(context)),
                        Text(e.code, style: AppText.caption(context, color: colors.inkMuted)),
                      ]),
                    ),
                    if (mark.overtime > 0)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: AppSpace.xs),
                        child: Text('+${_hours(mark.overtime)} ${isAr ? 'س' : 'h'}', style: AppText.label(context, color: colors.warning)),
                      ),
                    if (kind == null)
                      Text(isAr ? 'مش متسجل' : 'Not recorded', style: AppText.caption(context, color: colors.inkMuted))
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: tone.withValues(alpha: 0.13), borderRadius: AppRadius.pillAll),
                        child: Text(kind, style: AppText.label(context, color: tone)),
                      ),
                  ]),
                );
              }),
            ),
        ] else ...[
          AppButton.tonal(
            key: const Key('attendance_share'),
            label: isAr ? 'ابعت تقرير القسم Excel' : 'Share the department report',
            icon: Icons.ios_share_rounded,
            expanded: true,
            onPressed: () => _share(_team),
          ),
          const SizedBox(height: AppSpace.xs),
          for (final e in _team)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.xs),
              child: Builder(builder: (context) {
                final t = monthTotals((_marks[e.id] ?? const {}).values);
                return AppCard(
                  onTap: () => _showMonth(e),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: Text('${e.name} (${e.code})', style: AppText.label(context))),
                      Text('${isAr ? 'إضافي' : 'O.T.'} ${_hours(t.overtime)}', style: AppText.label(context, color: colors.warning)),
                    ]),
                    const SizedBox(height: AppSpace.xxs),
                    Wrap(spacing: AppSpace.sm, children: [
                      for (final k in _config.dayKinds)
                        if ((t.kinds[k.code] ?? 0) > 0)
                          Text('${k.label(isAr)} ${t.kinds[k.code]}', style: AppText.caption(context, color: _tone(context, k.code))),
                      if (t.kinds.isEmpty) Text(isAr ? 'مفيش أيام متسجلة' : 'No days recorded', style: AppText.caption(context, color: colors.inkMuted)),
                    ]),
                  ]),
                );
              }),
            ),
        ],
      ]);
    }
    return Scaffold(
      backgroundColor: colors.bg,
      body: Column(children: [
        ScreenHeader.compact(
          title: isAr ? 'الحضور والإجازات' : 'Attendance and leave',
          subtitle: _config.attendanceOnTrial ? (isAr ? 'شكل مبدئي للعرض' : 'First version') : null,
        ),
        Expanded(child: body),
      ]),
    );
  }
}

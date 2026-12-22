import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/departments/department_catalog.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/errors/friendly_error.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../work_orders/presentation/cubit/work_order_state.dart';
import '../../../work_orders/presentation/screens/work_order_detail_screen.dart';
import '../../data/preventive_repository.dart';
import '../../domain/preventive_models.dart';
import '../widgets/pm_line_row.dart';
import '../widgets/pm_line_sheet.dart';
import '../widgets/pm_month.dart';
import '../widgets/pm_timeline.dart';

enum _View { list, calendar, chart }

/// Preventive maintenance: what is due and when, as a list, a calendar or a Gantt chart.
class PreventiveScreen extends StatefulWidget {
  final PreventiveRepository repository;
  const PreventiveScreen({super.key, this.repository = const PreventiveRepository()});

  @override
  State<PreventiveScreen> createState() => _PreventiveScreenState();
}

class _PreventiveScreenState extends State<PreventiveScreen> {
  PmBoard? _board;
  Object? _error;
  _View _view = _View.list;
  String? _department;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final board = await widget.repository.board();
      if (mounted) setState(() => (_board = board, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _open(PmLine line) async {
    if (line.orderId != null) {
      final state = context.read<WorkOrderCubit>().state;
      final order = state is WorkOrderLoaded ? state.allWorkOrders.where((w) => w.id == line.orderId).firstOrNull : null;
      if (order != null) {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => WorkOrderDetailScreen(workOrder: order)));
        return _load();
      }
    }
    if (!AppConfig.instance.can('pm_manage', orElse: false)) return;
    if (await showPmLineSheet(context, board: _board!, line: line, repository: widget.repository)) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final board = _board;
    final departments = {for (final l in board?.lines ?? const <PmLine>[]) l.department}.toList()..sort();
    final lines = [for (final l in board?.lines ?? const <PmLine>[]) if (_department == null || l.department == _department) l];
    return Scaffold(
      backgroundColor: CmmsColors.of(context).bg,
      body: Column(children: [
        ScreenHeader.compact(title: isAr ? 'الصيانة الوقائية' : 'Preventive maintenance'),
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.sm, AppSpace.sm, AppSpace.xxs),
          child: SegmentedTabs<_View>(
            selected: _view,
            onChanged: (v) => setState(() => _view = v),
            items: [
              SegmentedTabItem(value: _View.list, label: isAr ? 'قايمة' : 'List'),
              SegmentedTabItem(value: _View.calendar, label: isAr ? 'كالندر' : 'Calendar', key: const Key('pm_calendar')),
              SegmentedTabItem(value: _View.chart, label: isAr ? 'جانت' : 'Gantt', key: const Key('pm_chart')),
            ],
          ),
        ),
        if (departments.length > 1)
          SizedBox(
            height: 48,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm), children: [
              for (final d in [null, ...departments])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: AppSpace.xs),
                  child: ChoiceChip(
                    label: Text(d == null ? (isAr ? 'الكل' : 'All') : DepartmentCatalog.labelFor(d, isArabic: isAr)),
                    showCheckmark: false,
                    selected: _department == d,
                    onSelected: (_) => setState(() => _department = d),
                  ),
                ),
            ]),
          ),
        Expanded(
          child: board == null
              ? _error == null
                  ? const LoadingView()
                  : ErrorView(message: friendlyError(_error!, isAr), onRetry: _load)
              : lines.isEmpty
                  ? EmptyView(icon: Icons.event_rounded, title: isAr ? 'مفيش خطط شغالة' : 'No plan is on')
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: switch (_view) {
                        _View.calendar => PmMonth(board: board, lines: lines, onOpen: _open),
                        _View.chart => PmTimeline(board: board, lines: lines, onOpen: _open),
                        _View.list => _PmList(board: board, lines: lines, onOpen: _open),
                      },
                    ),
        ),
      ]),
    );
  }
}

class _PmList extends StatelessWidget {
  final PmBoard board;
  final List<PmLine> lines;
  final ValueChanged<PmLine> onOpen;
  const _PmList({required this.board, required this.lines, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final groups = [for (var i = 0; i < 4; i++) <PmLine>[]];
    for (final l in lines) {
      final days = board.daysLeft(l);
      final dated = board.plans[l.planId]?.hasDates ?? true;
      groups[dated && days < 0 ? 0 : (dated && days <= 7) || board.hoursNear(l) ? 1 : dated && days <= 30 ? 2 : 3].add(l);
    }
    final titles = isAr ? ['متأخرة', 'الأسبوع ده', 'خلال 30 يوم', 'بعد كده'] : ['Late', 'This week', 'Next 30 days', 'Later'];
    final items = <Object>[
      for (var i = 0; i < 4; i++)
        if (groups[i].isNotEmpty) ...[(titles[i], groups[i].length), ...groups[i]],
    ];
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.xs, AppSpace.sm, AppSpace.xl),
      itemCount: items.length,
      itemBuilder: (_, i) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.xs),
        child: switch (items[i]) {
          (final String title, final int count) => SectionHeader(title: title, count: count),
          final PmLine line => PmLineRow(board: board, line: line, onTap: () => onOpen(line)),
          _ => const SizedBox.shrink(),
        },
      ),
    );
  }
}

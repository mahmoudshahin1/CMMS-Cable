import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart' as intl;

import '../../core/config/app_config.dart';
import '../../core/design/app_typography.dart';
import '../../core/design/cmms_colors.dart';
import '../../core/design/components/components.dart';
import '../../core/design/status_styles.dart';
import '../../core/design/tokens.dart';
import '../../core/errors/friendly_error.dart';
import '../../core/factories/factory_catalog.dart';
import '../../core/localization/app_strings.dart';
import '../../core/scope/factory_scope_cubit.dart';
import '../assets/domain/enums/machine_status.dart';
import '../auth/presentation/cubit/auth_cubit.dart';
import '../work_orders/domain/field_facts.dart';
import '../work_orders/presentation/cubit/work_order_cubit.dart';
import '../work_orders/presentation/cubit/work_order_state.dart';
import '../work_orders/presentation/screens/work_order_detail_screen.dart';
import 'shift_repository.dart';

/// One shift on one page: how many technicians there were, what they finished,
/// what waits and why, and what still runs in part.
class ShiftScreen extends StatefulWidget {
  final ShiftRepository repository;
  const ShiftScreen({super.key, this.repository = const ShiftRepository()});

  @override
  State<ShiftScreen> createState() => _ShiftScreenState();
}

class _ShiftScreenState extends State<ShiftScreen> {
  ShiftSummary? _data;
  List<ShiftNote> _notes = const [];
  ({String day, String shift})? _at;
  String? _factory;
  Object? _error;
  bool _busy = false;
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthCubit>().currentUser;
    final mine = [for (final f in FactoryCatalog.getAll()) if (user?.canAccessFactory(f.code) ?? false) f.code];
    final chosen = FactoryScopeCubit.maybeOf(context, listen: false)?.state;
    _factory = mine.contains(chosen) ? chosen : mine.firstOrNull;
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await widget.repository.summary(day: _at?.day, shift: _at?.shift, factory: _factory);
      final notes = await widget.repository.notes(data.day, data.shift, _factory);
      if (!mounted) return;
      setState(() {
        _data = data;
        _notes = notes;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _go(({String day, String shift})? to) {
    setState(() => _at = to);
    _load();
  }

  Future<void> _act(Future<void> Function() work) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final isAr = context.isArabic;
    try {
      await work();
      await _load();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e, isAr))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _open(String id) {
    final state = context.read<WorkOrderCubit>().state;
    final order = state is WorkOrderLoaded ? state.allWorkOrders.where((w) => w.id == id).firstOrNull : null;
    if (order != null) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WorkOrderDetailScreen(workOrder: order)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final user = context.read<AuthCubit>().currentUser;
    final factories = [for (final f in FactoryCatalog.getAll()) if (user?.canAccessFactory(f.code) ?? false) f];
    final data = _data;
    return Scaffold(
      backgroundColor: CmmsColors.of(context).bg,
      body: Column(children: [
        ScreenHeader.compact(title: isAr ? 'الوردية' : 'The shift'),
        if (factories.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.sm, AppSpace.sm, 0),
            child: SegmentedTabs<String?>(
              selected: _factory,
              onChanged: (f) {
                setState(() => _factory = f);
                _load();
              },
              items: [for (final f in factories) SegmentedTabItem(value: f.code, label: isAr ? f.nameAr : f.nameEn)],
            ),
          ),
        Expanded(
          child: data == null
              ? _error == null
                  ? const LoadingView()
                  : ErrorView(message: friendlyError(_error!, isAr), onRetry: _load)
              : RefreshIndicator(onRefresh: _load, child: _body(context, data)),
        ),
      ]),
    );
  }

  Widget _body(BuildContext context, ShiftSummary data) {
    final isAr = context.isArabic;
    final colors = CmmsColors.of(context);
    final brightness = Theme.of(context).brightness;
    final partial = MachineStatusStyle.of(MachineStatus.partial, brightness: brightness).fg;
    final mayWrite = AppConfig.instance.can('order_assign', orElse: false) && _factory != null;
    final perPerson = data.technicians == 0 ? '—' : (data.finished / data.technicians).toStringAsFixed(1);
    final tiles = <(String, String, Color)>[
      ('${data.opened}', isAr ? 'بلاغ جه' : 'Reported', colors.danger),
      ('${data.finished}', isAr ? 'بلاغ اتصلح' : 'Repaired', colors.success),
      (perPerson, isAr ? 'بلاغ لكل فني' : 'Per technician', colors.brand),
      ('${data.stoppedNow}', isAr ? 'واقفة دلوقتي' : 'Stopped now', colors.danger),
      ('${data.partial.length}', isAr ? 'شغالة جزئي' : 'In part', partial),
      ('${data.waiting.length}', isAr ? 'متعلّق' : 'On hold', colors.warning),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.sm, AppSpace.sm, AppSpace.xl),
      children: [
        Row(children: [
          IconButton(
            key: const Key('shift_before'),
            tooltip: isAr ? 'اللي قبلها' : 'Before',
            onPressed: () => _go(shiftStep(data.day, data.shift, forward: false)),
            icon: Icon(isAr ? Icons.chevron_right_rounded : Icons.chevron_left_rounded),
          ),
          Expanded(
            child: Column(children: [
              Text(_shiftName(data.shift, isAr), style: AppText.title(context).copyWith(color: colors.ink)),
              Text(
                '${_date(data.day, isAr)} · ${_clock(data.from, isAr)} – ${_clock(data.to, isAr)}',
                textAlign: TextAlign.center,
                style: AppText.caption(context).copyWith(color: colors.inkMuted),
              ),
            ]),
          ),
          IconButton(
            key: const Key('shift_after'),
            tooltip: isAr ? 'اللي بعدها' : 'After',
            onPressed: data.isNow ? null : () => _go(shiftStep(data.day, data.shift, forward: true)),
            icon: Icon(isAr ? Icons.chevron_left_rounded : Icons.chevron_right_rounded),
          ),
        ]),
        const SizedBox(height: AppSpace.sm),
        AppCard(
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(isAr ? 'عدد الفنيين الفعلي' : 'Technicians in the shift', style: AppText.label(context).copyWith(color: colors.ink)),
                Text(
                  isAr ? 'اشتغلوا على السيستم: ${data.worked}' : 'Seen in the system: ${data.worked}',
                  style: AppText.caption(context).copyWith(color: colors.inkMuted),
                ),
              ]),
            ),
            if (mayWrite)
              IconButton(
                key: const Key('crew_less'),
                tooltip: isAr ? 'أقل' : 'Less',
                onPressed: _busy || data.technicians == 0 ? null : () => _act(() => widget.repository.saveCrew(data, _factory!, data.technicians - 1)),
                icon: const Icon(Icons.remove_circle_outline_rounded),
              ),
            Text('${data.technicians}', style: AppText.title(context).copyWith(color: colors.brand, fontSize: 26)),
            if (mayWrite)
              IconButton(
                key: const Key('crew_more'),
                tooltip: isAr ? 'أكتر' : 'More',
                onPressed: _busy ? null : () => _act(() => widget.repository.saveCrew(data, _factory!, data.technicians + 1)),
                icon: const Icon(Icons.add_circle_outline_rounded),
              ),
          ]),
        ),
        const SizedBox(height: AppSpace.sm),
        AppCard(
          child: Column(children: [
            for (var row = 0; row < 2; row++) ...[
              if (row > 0) const SizedBox(height: AppSpace.md),
              Row(children: [
                for (final (value, label, tone) in tiles.sublist(row * 3, row * 3 + 3))
                  Expanded(
                    child: Column(children: [
                      Text(value, style: AppText.title(context).copyWith(color: value == '0' ? colors.inkMuted : tone, fontSize: 24)),
                      Text(label, textAlign: TextAlign.center, style: AppText.caption(context).copyWith(color: colors.inkMuted)),
                    ]),
                  ),
              ]),
            ],
            if (data.outsideMinutes + data.insideMinutes > 0) ...[
              const SizedBox(height: AppSpace.md),
              Text(
                isAr
                    ? 'وقت التعليق مش على الصيانة: ${_duration(data.outsideMinutes, isAr)}'
                    : 'Waiting outside maintenance: ${_duration(data.outsideMinutes, isAr)}',
                textAlign: TextAlign.center,
                style: AppText.caption(context).copyWith(color: colors.ink, fontWeight: FontWeight.w700),
              ),
            ],
          ]),
        ),
        SectionHeader(title: isAr ? 'رجعت تشتغل جزئي' : 'Back in part', count: data.partial.length),
        if (data.partial.isEmpty) _none(context, isAr ? 'مفيش.' : 'None.'),
        for (final o in data.partial)
          _orderRow(context, o, chip: partialLabel(o.percent ?? 0, isAr: isAr), tone: partial, detail: isAr ? 'المشكلة لسه مخلصتش' : 'The repair is not complete'),
        SectionHeader(title: isAr ? 'متعلّق على إيه' : 'What waits, and why', count: data.waiting.length),
        if (data.waiting.isEmpty) _none(context, isAr ? 'مفيش بلاغات متعلّقة.' : 'Nothing is waiting.'),
        for (final o in data.waiting)
          _orderRow(
            context,
            o,
            chip: holdLabel(o.reason, isAr: isAr) ?? '',
            tone: colors.warning,
            detail: [
              if (o.outside) isAr ? 'مش على الصيانة' : 'Not maintenance',
              if (o.note.isNotEmpty && o.note != holdLabel(o.reason, isAr: true)) o.note,
            ].join(' · '),
          ),
        SectionHeader(title: isAr ? 'الفنيين' : 'Technicians', count: data.people.length),
        if (data.people.isEmpty) _none(context, isAr ? 'محدش عليه بلاغات.' : 'Nobody has orders.'),
        if (data.people.isNotEmpty)
          AppCard(
            child: Column(children: [
              for (final p in data.people)
                KeyValueRow(
                  label: [p.name, specialtyLabel(p.specialty, isAr: isAr)].where((t) => t.isNotEmpty).join(' · '),
                  value: [
                    if (p.workingOn.isNotEmpty) (isAr ? 'شغال على ${p.workingOn}' : 'On ${p.workingOn}'),
                    isAr ? 'خلّص ${p.finished}' : 'Finished ${p.finished}',
                  ].join(' · '),
                  showDivider: p != data.people.last,
                ),
            ]),
          ),
        SectionHeader(title: isAr ? 'ملاحظات الوردية' : 'Shift notes', count: _notes.length),
        if (data.isNow && _factory != null) ...[
          TextField(
            key: const Key('shift_note_field'),
            controller: _note,
            minLines: 1,
            maxLines: 3,
            maxLength: 500,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              counterText: '',
              labelText: isAr ? 'اتفاق أو أولوية' : 'An agreement or a priority',
              hintText: isAr ? 'مثلًا: الفني يخلص DR01 الأول وبعدها EX04' : null,
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          AppButton.primary(
            key: const Key('shift_note_save'),
            label: isAr ? 'سجّل الملاحظة' : 'Write the note',
            icon: Icons.edit_note_rounded,
            expanded: true,
            onPressed: _busy || _note.text.trim().isEmpty
                ? null
                : () => _act(() async {
                      await widget.repository.addNote(data, _factory!, _note.text);
                      _note.clear();
                    }),
          ),
          const SizedBox(height: AppSpace.sm),
        ],
        if (_notes.isEmpty) _none(context, isAr ? 'مفيش ملاحظات.' : 'No notes.'),
        for (final n in _notes)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.xs),
            child: AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(n.body, style: AppText.body(context).copyWith(color: colors.ink)),
                const SizedBox(height: 4),
                Text(
                  [n.author, _clock(n.at, isAr), if (n.orderCode != null) n.orderCode!].where((t) => t.isNotEmpty).join(' · '),
                  style: AppText.caption(context).copyWith(color: colors.inkMuted),
                ),
              ]),
            ),
          ),
      ],
    );
  }

  Widget _none(BuildContext context, String text) =>
      Padding(padding: const EdgeInsets.only(bottom: AppSpace.xs), child: Text(text, style: AppText.caption(context).copyWith(color: CmmsColors.of(context).inkMuted)));

  Widget _orderRow(BuildContext context, ShiftOrder o, {required String chip, required Color tone, String detail = ''}) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpace.xs),
        child: AppCard(
          onTap: () => _open(o.id),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${o.machine} · ${o.title}', maxLines: 2, overflow: TextOverflow.ellipsis, style: AppText.label(context).copyWith(color: CmmsColors.of(context).ink)),
            const SizedBox(height: 6),
            Wrap(spacing: AppSpace.xs, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              StatusChip(label: chip, bg: tone.withValues(alpha: 0.14), fg: tone, icon: Icons.hourglass_bottom_rounded, compact: true),
              Text(o.code, textDirection: TextDirection.ltr, style: AppText.caption(context).copyWith(color: CmmsColors.of(context).inkMuted)),
            ]),
            if (detail.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(detail, style: AppText.caption(context).copyWith(color: CmmsColors.of(context).inkMuted))),
          ]),
        ),
      );
}

String _shiftName(String shift, bool isAr) => switch (shift) {
      'shift1' => isAr ? 'الوردية الأولى' : 'First shift',
      'shift2' => isAr ? 'الوردية التانية' : 'Second shift',
      _ => isAr ? 'الوردية التالتة' : 'Third shift',
    };
String _clock(DateTime at, bool isAr) => intl.DateFormat('h:mm a', isAr ? 'ar' : 'en').format(at.toLocal());
String _date(String day, bool isAr) => intl.DateFormat('EEEE d MMMM', isAr ? 'ar' : 'en').format(DateTime.parse(day));
String _duration(int minutes, bool isAr) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return isAr ? '$m د' : '$m m';
  return isAr ? '$h س${m > 0 ? ' $m د' : ''}' : '$h h${m > 0 ? ' $m m' : ''}';
}

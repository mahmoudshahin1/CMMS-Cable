import 'package:flutter/material.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/status_styles.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/errors/friendly_error.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/utils/digits.dart';
import '../../../assets/domain/enums/machine_status.dart';
import '../../data/field_service.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/enums/work_order_type.dart';
import '../../domain/field_facts.dart';
import '../../domain/models/work_order_model.dart';
import 'repair/pending_parts_sheet.dart';

/// How the machine runs now, why the order waits, what kind of work it is and
/// who else is on it.
class WorkOrderFieldCard extends StatefulWidget {
  final WorkOrderModel workOrder;

  /// Works on it, or is of the production side of this machine.
  final bool canRun;

  /// The person's own bar under the page already offers waiting.
  final bool hasHoldButton;

  /// The trade this person may hand the fault to, if any.
  final String? handOverTo;
  final VoidCallback onChanged;
  final FieldService service;

  const WorkOrderFieldCard({
    super.key,
    required this.workOrder,
    required this.canRun,
    required this.onChanged,
    this.hasHoldButton = false,
    this.handOverTo,
    this.service = const FieldService(),
  });

  @override
  State<WorkOrderFieldCard> createState() => _WorkOrderFieldCardState();
}

class _WorkOrderFieldCardState extends State<WorkOrderFieldCard> {
  List<TechnicianLoad> _people = const [];
  List<String> _helpers = const [];
  bool _busy = false;
  String? _error;

  bool get _leads => AppConfig.instance.can('order_assign', orElse: false);
  WorkOrderModel get _wo => widget.workOrder;
  bool get _open => const {
        WorkOrderStatus.open,
        WorkOrderStatus.assigned,
        WorkOrderStatus.inProgress,
        WorkOrderStatus.pendingParts,
      }.contains(_wo.status);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(WorkOrderFieldCard old) {
    super.didUpdateWidget(old);
    if (old.workOrder.version != _wo.version || old.workOrder.status != _wo.status) _load();
  }

  Future<void> _load() async {
    if (!_open || !_leads) return;
    try {
      final people = await widget.service.technicians();
      final helpers = await widget.service.helpers(_wo.id);
      if (!mounted) return;
      setState(() {
        _people = people;
        _helpers = helpers;
      });
    } catch (e) {
      // Without a connection the card shows what the order itself says.
      debugPrint('WorkOrderFieldCard: $e');
    }
  }

  Future<void> _act(Future<void> Function() work) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
      await _load();
      widget.onChanged();
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e, context.isArabic));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _run() async {
    final answer = await showPartialRunSheet(context, percent: _wo.runningPercent);
    if (answer != null) await _act(() => widget.service.setRunning(_wo.id, answer.percent, note: answer.note));
  }

  Future<void> _hold() async {
    final answer = await showPendingPartsSheet(context);
    if (answer != null) await _act(() => widget.service.hold(_wo.id, _wo.version, answer.reason, answer.note));
  }

  Future<void> _handOver(String trade) async {
    final isAr = context.isArabic;
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(handOverLabel(trade, isAr: isAr)),
        content: Text(isAr
            ? 'البلاغ هيرجع جديد عند التخصص التاني، ومدة العطل تفضل محسوبة.'
            : 'The fault goes to the other trade as a new report. The stop keeps counting.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialog).pop(false), child: Text(isAr ? 'إلغاء' : 'Cancel')),
          FilledButton(
            key: const Key('field_hand_over_confirm'),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(isAr ? 'حوّل' : 'Hand over'),
          ),
        ],
      ),
    );
    if (sure == true) await _act(() => widget.service.handOver(_wo.id, trade));
  }

  Future<void> _chooseHelpers() async {
    final chosen = await showHelpersSheet(
      context,
      people: [for (final p in _people) if (p.id != _wo.assignedToTechnicianId) p],
      chosen: _helpers,
    );
    if (chosen != null) await _act(() => widget.service.setHelpers(_wo.id, chosen));
  }

  @override
  Widget build(BuildContext context) {
    if (!_open) return const SizedBox.shrink();
    final isAr = context.isArabic;
    final colors = CmmsColors.of(context);
    final tone = MachineStatusStyle.of(MachineStatus.partial, brightness: Theme.of(context).brightness).fg;
    final runs = _wo.type == WorkOrderType.breakdown || _wo.type == WorkOrderType.corrective;
    final percent = _wo.runningPercent;
    final waiting = _wo.status == WorkOrderStatus.pendingParts;
    final kind = _wo.workKind ?? 'repair';
    final helpers = [for (final p in _people) if (_helpers.contains(p.id)) p.name];
    final mayRun = runs && (widget.canRun || _leads);
    final handOverTo = widget.handOverTo;
    if (!mayRun && handOverTo == null && percent == null && !waiting && helpers.isEmpty && kind == 'repair') {
      return const SizedBox.shrink();
    }

    StatusChip chip(String label, Color c, IconData icon) =>
        StatusChip(label: label, bg: c.withValues(alpha: 0.14), fg: c, icon: icon, compact: true);

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: AppSpace.xs, runSpacing: AppSpace.xs, children: [
            if (runs)
              percent == null
                  ? chip(isAr ? 'الماكينة واقفة' : 'The machine is stopped', colors.danger, Icons.stop_circle_rounded)
                  : chip(partialLabel(percent, isAr: isAr), tone, Icons.speed_rounded),
            if (waiting) chip(holdLabel(_wo.holdReason, isAr: isAr) ?? (isAr ? 'متعلّق' : 'On hold'), colors.warning, Icons.hourglass_bottom_rounded),
            if (kind != 'repair') chip(workKindLabel(kind, isAr: isAr) ?? kind, colors.brand, Icons.build_rounded),
            for (final name in helpers) chip(name, colors.info, Icons.person_add_alt_1_rounded),
          ]),
          if (mayRun || _leads || handOverTo != null) ...[
            const SizedBox(height: AppSpace.sm),
            Wrap(spacing: AppSpace.xs, runSpacing: AppSpace.xs, children: [
              if (mayRun)
                AppButton.tonal(
                  key: const Key('field_partial_btn'),
                  label: percent == null ? (isAr ? 'شغالة جزئي' : 'Runs in part') : (isAr ? 'غيّر النسبة' : 'Change it'),
                  icon: Icons.speed_rounded,
                  onPressed: _busy ? null : _run,
                ),
              if (mayRun && percent != null)
                AppButton.danger(
                  key: const Key('field_stopped_btn'),
                  label: isAr ? 'وقفت تاني' : 'Stopped again',
                  icon: Icons.stop_circle_rounded,
                  onPressed: _busy ? null : () => _act(() => widget.service.setRunning(_wo.id, null)),
                ),
              if (_leads && !widget.hasHoldButton && _wo.status == WorkOrderStatus.inProgress)
                AppButton.outline(
                  key: const Key('field_hold_btn'),
                  label: isAr ? 'متعلّق على حاجة' : 'Put on hold',
                  icon: Icons.hourglass_bottom_rounded,
                  onPressed: _busy ? null : _hold,
                ),
              if (handOverTo != null)
                AppButton.outline(
                  key: const Key('field_hand_over_btn'),
                  label: handOverLabel(handOverTo, isAr: isAr),
                  icon: Icons.swap_horiz_rounded,
                  onPressed: _busy ? null : () => _handOver(handOverTo),
                ),
              if (_leads && _people.isNotEmpty && AppConfig.instance.technicianAssign)
                AppButton.outline(
                  key: const Key('field_helpers_btn'),
                  label: isAr ? 'فنيين معاه' : 'More technicians',
                  icon: Icons.group_add_rounded,
                  onPressed: _busy ? null : _chooseHelpers,
                ),
            ]),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpace.xs),
            Text(_error!, style: AppText.caption(context).copyWith(color: colors.danger)),
          ],
        ]),
      ),
    );
  }
}

String handOverLabel(String trade, {required bool isAr}) => trade == 'electrical'
    ? (isAr ? 'حوّلها كهرباء' : 'Hand to electrical')
    : (isAr ? 'حوّلها ميكانيكا' : 'Hand to mechanical');

/// At what percentage it runs, and a note.
Future<({int percent, String note})?> showPartialRunSheet(BuildContext context, {int? percent}) =>
    showModalBottomSheet<({int percent, String note})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PartialRunSheet(percent: percent),
    );

class _PartialRunSheet extends StatefulWidget {
  final int? percent;
  const _PartialRunSheet({this.percent});

  @override
  State<_PartialRunSheet> createState() => _PartialRunSheetState();
}

class _PartialRunSheetState extends State<_PartialRunSheet> {
  late final _percent = TextEditingController(text: '${widget.percent ?? 50}');
  final _note = TextEditingController();

  int? get _value {
    final n = int.tryParse(normalizeDigits(_percent.text.trim()));
    return n != null && n > 0 && n < 100 ? n : null;
  }

  @override
  void dispose() {
    _percent.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final value = _value;
    return AppSheet(
      title: isAr ? 'الماكينة شغالة جزئي' : 'The machine runs in part',
      subtitle: isAr ? 'البلاغ بيفضل مفتوح لحد ما الإصلاح يكمل' : 'The order stays open until the repair is complete',
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Wrap(spacing: AppSpace.xs, children: [
          for (final p in const [25, 50, 75, 90])
            ChoiceChip(
              key: Key('percent_$p'),
              label: Text('$p%'),
              showCheckmark: false,
              selected: value == p,
              onSelected: (_) => setState(() => _percent.text = '$p'),
            ),
        ]),
        const SizedBox(height: AppSpace.sm),
        TextField(
          key: const Key('percent_field'),
          controller: _percent,
          keyboardType: TextInputType.number,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: isAr ? 'شغالة بكام في المية؟' : 'At what percentage?',
            errorText: value == null ? (isAr ? 'رقم من 1 لـ 99' : 'A number from 1 to 99') : null,
          ),
        ),
        const SizedBox(height: AppSpace.sm),
        TextField(
          controller: _note,
          maxLength: 300,
          decoration: InputDecoration(counterText: '', labelText: isAr ? 'ملاحظة (اختياري)' : 'Note (optional)'),
        ),
      ]),
      actions: [
        AppButton.primary(
          key: const Key('percent_save'),
          label: isAr ? 'احفظ' : 'Save',
          icon: Icons.check_rounded,
          expanded: true,
          onPressed: value == null ? null : () => Navigator.of(context).pop((percent: value, note: _note.text)),
        ),
      ],
    );
  }
}

/// Everyone who may help on the order; what each one is on now is beside the name.
Future<List<String>?> showHelpersSheet(BuildContext context, {required List<TechnicianLoad> people, required List<String> chosen}) {
  final picked = {...chosen};
  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => StatefulBuilder(builder: (context, setSheet) {
      final isAr = context.isArabic;
      return AppSheet(
        title: isAr ? 'مين معاه على نفس البلاغ؟' : 'Who else is on this order?',
        body: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final p in people)
            CheckboxListTile(
              key: Key('helper_${p.id}'),
              contentPadding: EdgeInsets.zero,
              value: picked.contains(p.id),
              title: Text(p.name),
              subtitle: Text([specialtyLabel(p.specialty, isAr: isAr), p.text(isAr: isAr)].where((t) => t.isNotEmpty).join(' · ')),
              onChanged: (on) => setSheet(() => on! ? picked.add(p.id) : picked.remove(p.id)),
            ),
        ]),
        actions: [
          AppButton.primary(
            key: const Key('helpers_save'),
            label: isAr ? 'احفظ' : 'Save',
            icon: Icons.check_rounded,
            expanded: true,
            onPressed: () => Navigator.of(context).pop(picked.toList()),
          ),
        ],
      );
    }),
  );
}

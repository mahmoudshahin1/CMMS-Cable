import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/chronology/plant_shift.dart';
import '../../../../core/chronology/shift_clock.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/errors/friendly_error.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/utils/digits.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../work_orders/domain/logic/order_rights.dart';
import '../../../work_orders/presentation/widgets/create_request/create_request_machine_selector.dart';
import '../../data/machine_report_repository.dart';
import '../../domain/models/stop_entry.dart';
import '../report_format.dart';

/// Logs a stop that stays on the machine only (size change, a break…): why, which shift,
/// how long. The clock times only for whoever knows them. It never creates a work order,
/// so maintenance is not bothered. Pops true once the stop is kept.
class InternalStopScreen extends StatefulWidget {
  final MachineModel? initialMachine;
  final MachineReportRepository repository;

  /// The time now; tests set their own.
  final DateTime Function() clock;
  const InternalStopScreen({
    super.key,
    this.initialMachine,
    this.repository = const MachineReportRepository(),
    this.clock = DateTime.now,
  });

  @override
  State<InternalStopScreen> createState() => _InternalStopScreenState();
}

class _InternalStopScreenState extends State<InternalStopScreen> {
  /// The last line of the list: a cause people write themselves.
  static const _other = '…';
  static const _quick = [15, 30, 60, 120];

  final _reason = TextEditingController();
  final _hours = TextEditingController();
  final _mins = TextEditingController();
  late String? _machineId = widget.initialMachine?.id;
  String? _picked;
  late PlantShift _shift;
  late DateTime _day;
  bool _changing = false;
  bool _chosen = false; // the shift or the day
  bool _dayPicked = false;
  bool _tried = false;
  bool _exact = false;
  TimeOfDay? _from;
  TimeOfDay? _to;
  bool _saving = false;
  String? _error;
  Timer? _minute;

  /// The last press and what it said: the same stop sent again keeps its name.
  StopEntry? _last;

  @override
  void initState() {
    super.initState();
    _shift = _startShift;
    _day = _shift.lastDay(widget.clock());
    // Left open across a shift change, an empty page moves on with the clock.
    _minute = Timer.periodic(const Duration(seconds: 30), (_) => _followClock());
  }

  @override
  void dispose() {
    _minute?.cancel();
    for (final c in [_reason, _hours, _mins]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The person's own shift, as the admin set it; also there with no connection.
  PlantShift? get _ownShift => shiftFromKey('shift${context.read<AuthCubit>().currentUser?.shift}');

  /// What the page starts from: for whoever has no shift of their own, the one that is running.
  PlantShift get _startShift => _ownShift ?? shiftAt(widget.clock());

  void _followClock() {
    final filled = _picked != null || _from != null || _to != null ||
        [_reason, _hours, _mins].any((c) => c.text.isNotEmpty);
    if (_chosen || _tried || filled) return;
    setState(() {
      _shift = _startShift;
      _day = _shift.lastDay(widget.clock());
    });
  }

  List<String> get _reasons => AppConfig.instance.internalStopReasons;
  bool get _writes => _picked == _other || _reasons.isEmpty;
  String get _cause => (_writes ? _reason.text : _picked ?? '').trim();

  (DateTime, DateTime)? get _times {
    final from = _from, to = _to;
    if (!_exact || from == null || to == null) return null;
    return _shift.timesInside(_day, from.hour * 60 + from.minute, to.hour * 60 + to.minute);
  }

  int get _minutes {
    int typed(TextEditingController c) => int.tryParse(normalizeDigits(c.text)) ?? 0;
    if (!_exact) return typed(_hours) * 60 + typed(_mins);
    final times = _times;
    return times == null ? 0 : times.$2.difference(times.$1).inMinutes;
  }

  void _chooseShift(PlantShift shift) => setState(() {
        _error = null;
        _chosen = true;
        _shift = shift;
        // A day somebody picked stays, unless this shift has not begun on it yet.
        final last = shift.lastDay(widget.clock());
        if (!_dayPicked || _day.isAfter(last)) {
          _day = last;
          _dayPicked = false;
        }
      });

  Future<void> _pickDay() async {
    final last = _shift.lastDay(widget.clock());
    final day = await showDatePicker(
      context: context,
      initialDate: _day.isAfter(last) ? last : _day,
      firstDate: DateTime(last.year - 1, last.month, last.day),
      lastDate: last,
    );
    if (day != null && mounted) {
      setState(() {
        _error = null;
        _chosen = _dayPicked = true;
        _day = day;
      });
    }
  }

  Future<void> _pickTime(bool from) async {
    final start = TimeOfDay(hour: _shift.startMinute ~/ 60, minute: _shift.startMinute % 60);
    final picked = await showTimePicker(context: context, initialTime: (from ? _from : _to ?? _from) ?? start);
    if (picked != null && mounted) {
      setState(() {
        _error = null;
        from ? _from = picked : _to = picked;
      });
    }
  }

  void _setLength(int minutes) => setState(() {
        _error = null;
        _hours.text = minutes >= 60 ? '${minutes ~/ 60}' : '';
        _mins.text = minutes % 60 > 0 ? '${minutes % 60}' : '';
      });

  /// What is still missing, or null.
  String? _missing(bool isAr) {
    if (_machineId == null) return isAr ? 'اختار الماكينة' : 'Choose a machine';
    if (_cause.isEmpty) return isAr ? 'اختار السبب أو اكتبه' : 'Choose the cause or write it';
    if (_exact && _from != null && _to != null && _times == null) {
      return isAr
          ? 'الوقت لازم يكون جوه ${_shift.plainName(true)}، والنهاية بعد البداية'
          : 'The times must be inside the ${_shift.plainName(false).toLowerCase()}, the end after the start';
    }
    if (_minutes <= 0) {
      if (_exact) return isAr ? 'اختار من الساعة كام لحد كام' : 'Choose from when to when';
      return isAr ? 'اكتب المدة' : 'Type how long it took';
    }
    if (_minutes > 1440) return isAr ? 'المدة أطول من الوردية' : 'That is longer than a shift';
    return null;
  }

  StopEntry _entry(String code) {
    StopEntry make(String id) => StopEntry(
          commandId: id, machineId: _machineId!, machineCode: code, reason: _cause, day: _day, shift: _shift,
          minutes: _minutes, times: _times,
        );
    final last = _last;
    return _last =
        make(last != null && make(last.commandId).sameAs(last) ? last.commandId : const Uuid().v4());
  }

  Future<void> _save(String machineCode) async {
    final isAr = context.isArabic;
    final missing = _missing(isAr);
    if (missing != null) {
      setState(() => _error = missing);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = _tried = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    final entry = _entry(machineCode);
    try {
      final sent = await widget.repository.logStop(entry);
      messenger.showSnackBar(SnackBar(
        content: Text(sent
            ? (isAr ? 'التوقف اتسجل على الماكينة $machineCode' : 'The stop is saved on machine $machineCode')
            : (isAr
                ? 'مفيش اتصال بالسيرفر. التوقف محفوظ على الموبايل وهيتبعت لوحده لما الاتصال يرجع'
                : 'No connection to the server. The stop is kept on the phone and goes by itself when it is back')),
      ));
      if (!mounted || route == null) return;
      // A notice may have opened on top meanwhile: that one stays.
      route.isCurrent ? navigator.pop(true) : navigator.removeRoute(route);
    } catch (e) {
      if (mounted && (route?.isActive ?? false)) {
        setState(() => (_saving = false, _error = friendlyError(e, isAr)));
      } else {
        // They went back without waiting: say which stop it was.
        messenger.showSnackBar(SnackBar(content: Text(StopEntry.refusal(entry.toCommand(), e, isAr))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final user = context.read<AuthCubit>().currentUser;
    final machineState = context.watch<MachineCubit>().state;
    final machines = machineState is MachineLoaded
        ? (machineState.allMachines.where((m) => user == null || canLogInternalStop(user, m)).toList()
          ..sort((a, b) => a.code.compareTo(b.code)))
        : [?widget.initialMachine];
    final code = machines.where((m) => m.id == _machineId).firstOrNull?.code ?? widget.initialMachine?.code ?? '';
    final now = widget.clock();
    final isRunning = _shift == shiftAt(now) && _day == _shift.lastDay(now);
    const gap = SizedBox(height: AppSpace.sm);
    const small = SizedBox(height: AppSpace.xs);

    return Scaffold(
      backgroundColor: colors.bg,
      bottomNavigationBar: StickyActionBar(
        caption: _error == null
            ? null
            : Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  key: const Key('internal_stop_error'),
                  textAlign: TextAlign.center,
                  style: AppText.label(context, color: colors.danger),
                ),
              ),
        primary: AppButton.primary(
          key: const Key('internal_stop_save'),
          label: isAr ? 'سجّل التوقف' : 'Log the stop',
          icon: Icons.check_rounded,
          large: true,
          expanded: true,
          loading: _saving,
          onPressed: _saving ? null : () => _save(code),
        ),
      ),
      body: Column(children: [
        ScreenHeader.compact(
          title: [
            isAr ? 'توقف داخلي' : 'Internal stop',
            if (AppConfig.instance.internalStops == 'trial') isAr ? '(تجريبي)' : '(trial)',
          ].join(' '),
          subtitle: isAr ? 'بيتسجل على الماكينة بس، ومبيروحش لحد' : 'Kept on the machine only, sent to nobody',
        ),
        Expanded(
          // Nothing changes while it is being saved.
          child: AbsorbPointer(
            absorbing: _saving,
            child: ListView(padding: const EdgeInsets.all(AppSpace.sm), children: [
              SectionHeader(title: isAr ? 'الماكينة' : 'Machine'),
              small,
              MachinePickerField(
                key: const Key('internal_stop_machine'),
                machines: machines,
                selectedId: _machineId,
                onChanged: (m) => setState(() => (_machineId = m.id, _error = null)),
              ),
              gap,
              SectionHeader(title: isAr ? 'سبب التوقف' : 'Why it stopped'),
              small,
              if (_reasons.isNotEmpty)
                DropdownButtonFormField<String>(
                  key: const Key('internal_stop_reason'),
                  initialValue: _picked,
                  isExpanded: true,
                  hint: Text(isAr ? 'اختار السبب' : 'Choose the cause'),
                  items: [
                    for (final r in {..._reasons}) DropdownMenuItem(value: r, child: Text(r, overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: _other, child: Text(isAr ? 'سبب تاني (اكتبه)' : 'Another cause (write it)')),
                  ],
                  onChanged: (r) => setState(() => (_picked = r, _error = null)),
                ),
              if (_writes) ...[
                if (_reasons.isNotEmpty) small,
                TextField(
                  key: const Key('internal_stop_reason_text'),
                  controller: _reason,
                  minLines: 1,
                  maxLines: 3,
                  maxLength: 500,
                  decoration: InputDecoration(hintText: isAr ? 'اكتب السبب' : 'Write the cause', counterText: ''),
                ),
              ],
              gap,
              SectionHeader(title: isAr ? 'الوردية' : 'Shift'),
              small,
              // Filled in already; changed only when it was another one.
              if (!_changing)
                RecordRow(
                  key: const Key('internal_stop_shift'),
                  leading: Icon(_shift.icon, color: colors.brand),
                  title: '${_shift.plainName(isAr)} · ${context.dayName(_day)}',
                  subtitle: [
                    if (_shift == _ownShift) isAr ? 'ورديتك' : 'Your shift',
                    '\u2066${_shift.hours}\u2069',
                  ].join(' · '),
                  trailing: Text(isAr ? 'تغيير' : 'Change', style: AppText.label(context, color: colors.brand)),
                  onTap: () => setState(() => _changing = true),
                )
              else ...[
                IntrinsicHeight(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final s in PlantShift.values) ...[
                      if (s != PlantShift.values.first) const SizedBox(width: AppSpace.xs),
                      Expanded(
                        child: ChoiceTile(
                          key: Key('internal_${s.key}'),
                          icon: s.icon,
                          label: s.plainName(isAr),
                          selected: _shift == s,
                          onTap: () => _chooseShift(s),
                        ),
                      ),
                    ],
                  ]),
                ),
                Row(children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: isAr ? 'يوم ${context.dayName(_day)}   ' : '${context.dayName(_day)}   '),
                        TextSpan(text: '\u2066${_shift.hours}\u2069'),
                      ]),
                      key: const Key('internal_stop_day'),
                      style: AppText.caption(context, color: colors.inkMuted),
                    ),
                  ),
                  TextButton(
                    key: const Key('internal_stop_change_day'),
                    onPressed: _pickDay,
                    child: Text(isAr ? 'يوم تاني' : 'Another day'),
                  ),
                ]),
              ],
              if (!isRunning) ...[
                const SizedBox(height: AppSpace.xxs),
                Text(
                  isAr ? 'دي مش الوردية الشغالة دلوقتي.' : 'This is not the shift running now.',
                  key: const Key('internal_stop_not_running'),
                  style: AppText.caption(context, color: colors.warning),
                ),
              ],
              gap,
              SectionHeader(
                title: isAr ? 'وقفت قد إيه؟' : 'How long?',
                trailing: _minutes <= 0
                    ? null
                    : Text(
                        lengthText(_minutes, isAr),
                        key: const Key('internal_stop_duration'),
                        style: AppText.heading(context, color: colors.warning),
                      ),
              ),
              small,
              if (_exact)
                Row(children: [
                  for (final (from, label, at) in [
                    (true, isAr ? 'من' : 'From', _from),
                    (false, isAr ? 'لحد' : 'To', _to),
                  ]) ...[
                    if (!from) const SizedBox(width: AppSpace.xs),
                    Expanded(
                      child: AppButton.tonal(
                        key: Key(from ? 'internal_stop_from' : 'internal_stop_to'),
                        label: '$label ${at?.format(context) ?? '…'}',
                        icon: Icons.schedule_rounded,
                        expanded: true,
                        fitLabel: true,
                        onPressed: () => _pickTime(from),
                      ),
                    ),
                  ],
                ])
              else ...[
                Wrap(spacing: AppSpace.xs, children: [
                  for (final m in _quick)
                    ChoiceChip(
                      key: Key('internal_quick_$m'),
                      label: Text(lengthText(m, isAr)),
                      showCheckmark: false,
                      selected: _minutes == m,
                      onSelected: (_) => _setLength(m),
                    ),
                ]),
                small,
                Row(children: [
                  for (final (controller, key, label) in [
                    (_hours, 'internal_stop_hours', isAr ? 'ساعات' : 'Hours'),
                    (_mins, 'internal_stop_minutes', isAr ? 'دقايق' : 'Minutes'),
                  ]) ...[
                    if (controller == _mins) const SizedBox(width: AppSpace.xs),
                    Expanded(
                      child: TextField(
                        key: Key(key),
                        controller: controller,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9٠-٩۰-۹]')), LengthLimitingTextInputFormatter(4)],
                        decoration: InputDecoration(labelText: label),
                        onChanged: (_) => setState(() => _error = null),
                      ),
                    ),
                  ],
                ]),
              ],
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const Key('internal_stop_exact'),
                  onPressed: () => setState(() => (_exact = !_exact, _error = null)),
                  child: Text(_exact
                      ? (isAr ? 'مش فاكر الساعة، هكتب المدة بس' : 'I only know how long')
                      : (isAr ? 'عارف الساعة بالظبط؟ (اختياري)' : 'Know the exact time? (optional)')),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

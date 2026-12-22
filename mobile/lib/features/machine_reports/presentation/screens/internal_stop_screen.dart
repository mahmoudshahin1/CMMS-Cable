import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../work_orders/presentation/widgets/create_request/create_request_machine_selector.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../data/machine_report_repository.dart';
import '../../domain/models/internal_stop_category.dart';

/// Logs a stop that stays on the machine only (wire break, size change…).
/// It never creates a work order, so maintenance is not bothered.
class InternalStopScreen extends StatefulWidget {
  final MachineModel? initialMachine;
  final MachineReportRepository? repository;
  const InternalStopScreen({super.key, this.initialMachine, this.repository});

  @override
  State<InternalStopScreen> createState() => _InternalStopScreenState();
}

class _InternalStopScreenState extends State<InternalStopScreen> {
  late final MachineReportRepository _repo = widget.repository ?? MachineReportRepository();
  final _reason = TextEditingController();
  String? _machineId;
  InternalStopCategory _category = InternalStopCategory.internal;
  late TimeOfDay _from = TimeOfDay.fromDateTime(DateTime.now().subtract(const Duration(hours: 1)));
  late TimeOfDay _to = TimeOfDay.now();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _machineId = widget.initialMachine?.id;
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  /// Turns a time of day into the latest matching moment that is not in the future.
  DateTime _at(TimeOfDay t, DateTime now) {
    var d = DateTime(now.year, now.month, now.day, t.hour, t.minute);
    if (d.isAfter(now.add(const Duration(minutes: 1)))) d = d.subtract(const Duration(days: 1));
    return d;
  }

  Future<void> _pick(bool from) async {
    final picked = await showTimePicker(context: context, initialTime: from ? _from : _to);
    if (picked != null) setState(() => from ? _from = picked : _to = picked);
  }

  Future<void> _save() async {
    final isAr = context.isArabic;
    if (_machineId == null) {
      setState(() => _error = isAr ? 'اختار الماكينة' : 'Choose a machine');
      return;
    }
    final now = DateTime.now();
    final end = _at(_to, now);
    var start = _at(_from, now);
    if (!start.isBefore(end)) start = start.subtract(const Duration(days: 1));
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _repo.logInternalStop(
        machineId: _machineId!,
        startedAt: start,
        endedAt: end,
        category: _category,
        reason: _reason.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(isAr ? 'تم التسجيل' : 'Saved')));
      Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = isAr ? 'مفيش اتصال أو الصلاحية غير متاحة. حاول تاني.' : 'No connection or not allowed. Try again.';
        });
      }
    }
  }

  /// Sets "from" so the stop lasted [minutes] up to now.
  void _quick(int minutes) {
    final now = DateTime.now();
    setState(() {
      _to = TimeOfDay.fromDateTime(now);
      _from = TimeOfDay.fromDateTime(now.subtract(Duration(minutes: minutes)));
    });
  }

  /// Stop length in minutes; a "from" later than "to" means yesterday.
  int get _minutes {
    final d = (_to.hour * 60 + _to.minute) - (_from.hour * 60 + _from.minute);
    return d > 0 ? d : d + 24 * 60;
  }

  String _durationLabel(int minutes, bool isAr) {
    if (isAr && minutes == 60) return 'ساعة';
    if (isAr && minutes == 120) return 'ساعتين';
    final h = minutes ~/ 60, m = minutes % 60;
    return [
      if (h > 0) '$h ${isAr ? 'س' : 'h'}',
      if (m > 0) '$m ${isAr ? 'د' : 'min'}',
    ].join(isAr ? ' و' : ' ');
  }

  Widget _catButton(InternalStopCategory c, IconData icon, String label) =>
      Expanded(
        child: ChoiceTile(
          key: Key('internal_cat_${c.code}'),
          icon: icon,
          label: label,
          selected: _category == c,
          onTap: _saving ? null : () => setState(() => _category = c),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final user = context.read<AuthCubit>().currentUser;
    final machineState = context.watch<MachineCubit>().state;
    final machines = machineState is MachineLoaded
        ? (machineState.allMachines.where((m) => user?.canActOnMachine(m) ?? true).toList()
          ..sort((a, b) => a.code.compareTo(b.code)))
        : <MachineModel>[];

    return Scaffold(
      backgroundColor: colors.bg,
      bottomNavigationBar: StickyActionBar(
        primary: AppButton.primary(
          key: const Key('internal_stop_save'),
          label: isAr ? 'تسجيل' : 'Save',
          icon: Icons.check_rounded,
          large: true,
          expanded: true,
          loading: _saving,
          onPressed: _saving ? null : _save,
        ),
      ),
      body: Column(children: [
        ScreenHeader.compact(
          title: [
            isAr ? 'توقف داخلي' : 'Internal stop',
            if (AppConfig.instance.internalStops == 'trial') isAr ? '(تجريبي)' : '(trial)',
          ].join(' '),
          subtitle: isAr ? 'للإنتاج بس، ومبيروحش للصيانة' : 'Production only, not sent to maintenance',
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(AppSpace.sm), children: [
            SectionHeader(title: isAr ? 'الماكينة' : 'Machine'),
            const SizedBox(height: AppSpace.xs),
            MachinePickerField(
              key: const Key('internal_stop_machine'),
              machines: machines,
              selectedId: _machineId,
              onChanged: _saving ? null : (m) => setState(() => _machineId = m.id),
            ),
            const SizedBox(height: AppSpace.sm),
            SectionHeader(title: isAr ? 'نوع التوقف' : 'Type'),
            const SizedBox(height: AppSpace.xs),
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _catButton(InternalStopCategory.internal, Icons.tune_rounded, isAr ? 'داخلي' : 'Internal'),
                const SizedBox(width: AppSpace.xs),
                _catButton(InternalStopCategory.mechanical, Icons.settings_rounded, isAr ? 'ميكانيكا' : 'Mech'),
                const SizedBox(width: AppSpace.xs),
                _catButton(InternalStopCategory.electrical, Icons.bolt_rounded, isAr ? 'كهرباء' : 'Elec'),
                const SizedBox(width: AppSpace.xs),
                _catButton(InternalStopCategory.mechanicalElectrical, Icons.miscellaneous_services_rounded,
                    isAr ? 'الاتنين' : 'Both'),
              ]),
            ),
            const SizedBox(height: AppSpace.sm),
            SectionHeader(
              title: isAr ? 'وقفت قد إيه؟' : 'How long?',
              trailing: Text(
                _durationLabel(_minutes, isAr),
                key: const Key('internal_stop_duration'),
                style: AppText.heading(context, color: colors.warning),
              ),
            ),
            const SizedBox(height: AppSpace.xs),
            Wrap(spacing: AppSpace.xs, children: [
              for (final q in const [15, 30, 60, 120])
                ChoiceChip(
                  key: Key('internal_quick_$q'),
                  label: Text(_durationLabel(q, isAr)),
                  showCheckmark: false,
                  selected: _minutes == q,
                  onSelected: _saving ? null : (_) => _quick(q),
                ),
            ]),
            const SizedBox(height: AppSpace.xs),
            Row(children: [
              Expanded(
                child: AppButton.tonal(
                  label: '${isAr ? 'من' : 'From'} ${_from.format(context)}',
                  icon: Icons.schedule_rounded,
                  expanded: true,
                  onPressed: _saving ? null : () => _pick(true),
                ),
              ),
              const SizedBox(width: AppSpace.xs),
              Expanded(
                child: AppButton.tonal(
                  label: '${isAr ? 'إلى' : 'To'} ${_to.format(context)}',
                  icon: Icons.schedule_rounded,
                  expanded: true,
                  onPressed: _saving ? null : () => _pick(false),
                ),
              ),
            ]),
            const SizedBox(height: AppSpace.sm),
            SectionHeader(title: isAr ? 'إيه اللي حصل؟ (اختياري)' : 'What happened? (optional)'),
            const SizedBox(height: AppSpace.xs),
            TextField(
              controller: _reason,
              enabled: !_saving,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: isAr ? 'قطع سلك، تغيير مقاس…' : 'Wire break, size change…',
              ),
            ),
            const SizedBox(height: AppSpace.xs),
            Wrap(spacing: AppSpace.xs, children: [
              for (final r in AppConfig.instance.internalStopReasons)
                ActionChip(label: Text(r), onPressed: _saving ? null : () => _reason.text = r),
            ]),
            if (_error != null) ...[
              const SizedBox(height: AppSpace.sm),
              Text(_error!, style: AppText.caption(context, color: colors.danger)),
            ],
          ]),
        ),
      ]),
    );
  }
}

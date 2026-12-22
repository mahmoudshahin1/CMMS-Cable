import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../data/machine_report_repository.dart';
import '../../domain/models/machine_month_row.dart';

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

  Widget _catButton(InternalStopCategory c, IconData icon, String label) {
    final colors = CmmsColors.of(context);
    final sel = _category == c;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _saving ? null : () => setState(() => _category = c),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
          decoration: BoxDecoration(
            color: sel ? colors.brand : colors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: sel ? colors.brand : colors.border, width: 2),
          ),
          child: Column(children: [
            Icon(icon, color: sel ? colors.onBrand : colors.ink),
            const SizedBox(height: 4),
            Text(label,
                textAlign: TextAlign.center,
                style: AppText.label(context, color: sel ? colors.onBrand : colors.ink)),
          ]),
        ),
      ),
    );
  }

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
        ScreenHeader.compact(title: isAr ? 'توقف داخلي' : 'Internal stop'),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(AppSpace.md), children: [
            Text(
              isAr
                  ? 'التوقف ده بيتسجل على الماكينة بس، ومبيروحش للصيانة.'
                  : 'This stays on the machine only and is not sent to maintenance.',
              style: AppText.body(context, color: colors.inkMuted),
            ),
            const SizedBox(height: AppSpace.md),
            Text(isAr ? 'الماكينة' : 'Machine', style: AppText.title(context)),
            const SizedBox(height: AppSpace.sm),
            DropdownButtonFormField<String>(
              key: const Key('internal_stop_machine'),
              initialValue: machines.any((m) => m.id == _machineId) ? _machineId : null,
              isExpanded: true,
              items: [
                for (final m in machines)
                  DropdownMenuItem(value: m.id, child: Text('${m.code} — ${m.name}', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: _saving ? null : (v) => setState(() => _machineId = v),
            ),
            const SizedBox(height: AppSpace.lg),
            Text(isAr ? 'نوع التوقف' : 'Type', style: AppText.title(context)),
            const SizedBox(height: AppSpace.sm),
            Row(children: [
              _catButton(InternalStopCategory.internal, Icons.tune_rounded, isAr ? 'داخلي' : 'Internal'),
              const SizedBox(width: AppSpace.xs),
              _catButton(InternalStopCategory.mechanical, Icons.settings_rounded, isAr ? 'ميكانيكا' : 'Mech'),
              const SizedBox(width: AppSpace.xs),
              _catButton(InternalStopCategory.electrical, Icons.bolt_rounded, isAr ? 'كهرباء' : 'Elec'),
            ]),
            const SizedBox(height: AppSpace.lg),
            Row(children: [
              Expanded(
                child: AppButton.tonal(
                  label: '${isAr ? 'من' : 'From'} ${_from.format(context)}',
                  icon: Icons.schedule_rounded,
                  expanded: true,
                  onPressed: _saving ? null : () => _pick(true),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: AppButton.tonal(
                  label: '${isAr ? 'إلى' : 'To'} ${_to.format(context)}',
                  icon: Icons.schedule_rounded,
                  expanded: true,
                  onPressed: _saving ? null : () => _pick(false),
                ),
              ),
            ]),
            const SizedBox(height: AppSpace.lg),
            Text(isAr ? 'إيه اللي حصل؟ (اختياري)' : 'What happened? (optional)', style: AppText.title(context)),
            const SizedBox(height: AppSpace.sm),
            TextField(
              controller: _reason,
              enabled: !_saving,
              minLines: 2,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: isAr ? 'قطع سلك، تغيير مقاس…' : 'Wire break, size change…',
              ),
            ),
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

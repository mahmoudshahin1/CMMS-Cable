import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../auth/domain/enums/app_permission.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../domain/models/machine_model.dart';
import '../../domain/models/process_log_model.dart';
import '../cubit/machine_cubit.dart';
import '../cubit/machine_state.dart';

/// Who may feed real speed / output readings: operators
/// ([AppPermission.recordProcessLogs]) and production supervisors. Operators
/// are additionally limited to machines of their own department.
bool canRecordProduction(BuildContext context, MachineModel machine) {
  final auth = context.read<AuthCubit>();
  final user = auth.currentUser;
  if (user == null) return false;
  final allowed = auth.can(AppPermission.recordProcessLogs) ||
      user.role == UserRole.productionSupervisor;
  if (!allowed) return false;
  if (user.role == UserRole.operator &&
      user.department != null &&
      user.department != machine.department) {
    return false;
  }
  return true;
}

/// Converts Arabic-Indic / Persian digits and Arabic decimal separators to
/// ASCII so numbers typed on an Arabic keyboard parse correctly.
String normalizeDigits(String input) {
  const arabicIndic = '٠١٢٣٤٥٦٧٨٩';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  final buffer = StringBuffer();
  for (final rune in input.runes) {
    final ch = String.fromCharCode(rune);
    final a = arabicIndic.indexOf(ch);
    final p = persian.indexOf(ch);
    if (a >= 0) {
      buffer.write(a);
    } else if (p >= 0) {
      buffer.write(p);
    } else if (ch == '٫' || ch == ',') {
      buffer.write('.');
    } else {
      buffer.write(ch);
    }
  }
  return buffer.toString().trim();
}

/// Compact form built on [AppSheet] that records the machine's real line speed
/// and the meters produced since the previous reading as a [ProcessLogModel].
class ProductionUpdateSheet extends StatefulWidget {
  final MachineModel machine;

  const ProductionUpdateSheet({super.key, required this.machine});

  static Future<bool?> show(BuildContext context, MachineModel machine) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ProductionUpdateSheet(machine: machine),
    );
  }

  @override
  State<ProductionUpdateSheet> createState() => _ProductionUpdateSheetState();
}

class _ProductionUpdateSheetState extends State<ProductionUpdateSheet> {
  late final TextEditingController _speedController;
  final TextEditingController _metersController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final speed = widget.machine.currentSpeedMpm;
    _speedController = TextEditingController(
      text: speed > 0 ? speed.toStringAsFixed(speed % 1 == 0 ? 0 : 1) : '',
    );
  }

  @override
  void dispose() {
    _speedController.dispose();
    _metersController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final speed = double.tryParse(normalizeDigits(_speedController.text));
    final metersText = normalizeDigits(_metersController.text);
    final meters = metersText.isEmpty ? 0.0 : double.tryParse(metersText);

    if (speed == null ||
        speed < 0 ||
        speed > 5000 ||
        meters == null ||
        meters < 0) {
      setState(() => _error = context.tr('pu_invalid'));
      return;
    }

    final cubit = context.read<MachineCubit>();
    final operatorId = context.read<AuthCubit>().currentUser?.id ?? 'unknown';
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final savedText = context.tr('pu_saved_snack');
    final failedText = context.tr('pu_failed_snack');
    final notes = _notesController.text.trim();

    setState(() {
      _error = null;
      _saving = true;
    });

    await cubit.logRunningParameters(
      ProcessLogModel(
        id: const Uuid().v4(),
        machineId: widget.machine.id,
        operatorId: operatorId,
        timestamp: DateTime.now().toUtc(),
        meterCount: meters,
        speedMpm: speed,
        notes: notes.isEmpty ? null : notes,
      ),
    );

    final failed = cubit.state is MachineError;
    navigator.pop(!failed);
    messenger.showSnackBar(
      SnackBar(content: Text(failed ? failedText : savedText)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return AppSheet(
      title: context.tr('pu_title'),
      subtitle: '${widget.machine.name} · ${widget.machine.code}',
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FieldLabel(context.tr('pu_speed')),
          TextField(
            controller: _speedController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: AppText.body(context).copyWith(color: colors.ink),
            decoration: InputDecoration(
              hintText: '0',
              prefixIcon: Icon(
                Icons.speed_rounded,
                color: colors.inkMuted,
                size: 20,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.sm + 4),
          _FieldLabel(context.tr('pu_meters')),
          TextField(
            controller: _metersController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: AppText.body(context).copyWith(color: colors.ink),
            decoration: InputDecoration(
              hintText: '0',
              prefixIcon: Icon(
                Icons.straighten_rounded,
                color: colors.inkMuted,
                size: 20,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.sm + 4),
          TextField(
            controller: _notesController,
            style: AppText.body(context).copyWith(color: colors.ink),
            decoration: InputDecoration(
              hintText: context.tr('pu_notes_hint'),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpace.sm + 2),
            Text(
              _error!,
              style: AppText.caption(context).copyWith(
                color: colors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          const SizedBox(height: AppSpace.sm),
          Text(
            context.tr('pu_local_note'),
            style: AppText.caption(context).copyWith(color: colors.inkMuted),
          ),
        ],
      ),
      actions: [
        AppButton.primary(
          label: context.tr('pu_save'),
          icon: Icons.check_rounded,
          loading: _saving,
          expanded: true,
          onPressed: _saving ? null : _save,
        ),
      ],
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String text;
  const _FieldLabel(this.text);

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.xs + 2),
      child: Text(
        text,
        style: AppText.label(context).copyWith(color: colors.inkMuted),
      ),
    );
  }
}

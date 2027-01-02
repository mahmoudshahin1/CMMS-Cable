import '../../../../core/chronology/plant_shift.dart';
import '../../../../core/chronology/shift_clock.dart';
import '../../../../core/errors/friendly_error.dart';
import '../../../../core/sync/outbox/outbox_command.dart';
import 'internal_stop_category.dart';

/// An internal stop somebody is logging: why, which shift, how long. The exact times
/// only for whoever knows them.
class StopEntry {
  /// Names this press, so sending it again never makes a second stop.
  final String commandId;
  final String machineId;
  final String machineCode;
  final String reason;
  final DateTime day;
  final PlantShift shift;
  final int minutes;
  final (DateTime, DateTime)? times;

  const StopEntry({
    required this.commandId,
    required this.machineId,
    required this.machineCode,
    required this.reason,
    required this.day,
    required this.shift,
    required this.minutes,
    this.times,
  });

  static const commandType = 'log_internal_stop';

  /// The same stop, whatever the presses are called.
  bool sameAs(StopEntry o) =>
      (machineId, reason, day, shift, minutes, times) == (o.machineId, o.reason, o.day, o.shift, o.minutes, o.times);

  /// As it waits on the phone. Its own id is the aggregate: a stop never holds up the machine's other changes.
  OutboxCommand toCommand() {
    final times = this.times;
    return OutboxCommand(
      commandId: commandId,
      commandType: commandType,
      aggregateId: commandId,
      occurredAt: DateTime.now(),
      payload: {
        'machine': machineCode,
        'minutes': minutes,
        'rpc': times == null ? 'rpc_log_shift_stop' : 'rpc_log_internal_stop',
        'params': {
          'p_command_id': commandId,
          'p_machine_id': machineId,
          if (times == null) ...{
            'p_day': dayKey(day),
            'p_shift': shift.key,
            'p_minutes': minutes,
          } else ...{
            'p_started_at': times.$1.toUtc().toIso8601String(),
            'p_ended_at': times.$2.toUtc().toIso8601String(),
            'p_category': InternalStopCategory.internal.code,
          },
          'p_reason': reason.trim(),
        },
      },
    );
  }

  /// Said when a stop that waited on the phone is refused: which one it was, and why.
  static String refusal(OutboxCommand command, Object error, bool isArabic) {
    final p = command.payload;
    final reason = (p['params'] as Map?)?['p_reason'] ?? '';
    final length = lengthText((p['minutes'] as num?)?.toInt() ?? 0, isArabic);
    final why = friendlyError(error, isArabic);
    return isArabic
        ? 'التوقف الداخلي على ${p['machine']} ($reason، $length) متسجلش. $why'
        : 'The internal stop on ${p['machine']} ($reason, $length) was not logged. $why';
  }
}

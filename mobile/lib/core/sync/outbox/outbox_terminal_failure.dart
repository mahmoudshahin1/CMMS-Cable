import '../../../features/machine_reports/domain/models/stop_entry.dart';
import 'command_error_classifier.dart';
import 'outbox_command.dart';

/// Encapsulates a terminal failure dispatched from the outbox.
class OutboxTerminalFailure {
  final OutboxCommand command;
  final CommandClassification classification;
  final String rawError;

  const OutboxTerminalFailure({
    required this.command,
    required this.classification,
    required this.rawError,
  });

  /// Nothing was refused; it just never went through and can be sent again.
  bool get canRetry =>
      classification.type == CommandFailureType.retryableTransport;

  String message(bool isArabic) => command.commandType == StopEntry.commandType && !canRetry
      ? StopEntry.refusal(command, rawError, isArabic)
      : classification.message(isArabic);
}

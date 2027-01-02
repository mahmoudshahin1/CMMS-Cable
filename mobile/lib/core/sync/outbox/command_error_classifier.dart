import 'dart:async';
import 'dart:io';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../errors/friendly_error.dart';
import '../../errors/security_exceptions.dart';
import 'outbox_command.dart';

/// Semantic classification of outbox command dispatch failures.
enum CommandFailureType {
  retryableTransport,
  retryableRateLimit,
  terminalConflict, // 40001
  terminalUnauthorized, // 42501
  terminalMissingData, // INVALID_ARGUMENT: *_required
  terminalIllegalState, // P0001
  terminalNotFound, // P0002
  terminalConstraint, // 22P02, 23502, 23503, etc.
  terminalOther,
}

/// Structured outcome of classifying an error.
class CommandClassification {
  final CommandFailureType type;
  final bool isRetryable;
  final OutboxCommandStatus terminalStatus;
  final String userMessageEn;
  final String userMessageAr;

  const CommandClassification({
    required this.type,
    required this.isRetryable,
    required this.terminalStatus,
    required this.userMessageEn,
    required this.userMessageAr,
  });

  /// Tried many times without an answer.
  static const gaveUp = CommandClassification(
    type: CommandFailureType.retryableTransport,
    isRetryable: false,
    terminalStatus: OutboxCommandStatus.deadLetter,
    userMessageEn: 'Your change could not be sent. Try again.',
    userMessageAr: 'التعديل بتاعك متبعتش. جرّب تاني.',
  );

  String message(bool isArabic) => isArabic ? userMessageAr : userMessageEn;
}

/// Classifies RPC / transport failures into retryable vs. terminal rejections.
class CommandErrorClassifier {
  static const Set<String> _terminalCodes = {
    '40001', // Version conflict / serialization failure
    '42501', // Insufficient privilege / unauthorized
    'P0001', // Raise exception / illegal state transition
    'P0002', // No data found / work order not found
    '22P02', // Invalid text representation (UUID syntax error)
    '23502', // Not null violation
    '23503', // Foreign key violation
    '23505', // Unique violation
    '23514', // Check constraint violation
  };

  static const _refused = CommandClassification(
    type: CommandFailureType.terminalOther,
    isRetryable: false,
    terminalStatus: OutboxCommandStatus.failedRejected,
    userMessageEn: 'The server did not accept this change.',
    userMessageAr: 'السيرفر مقبلش التعديل ده.',
  );

  static const _notAllowed = CommandClassification(
    type: CommandFailureType.terminalUnauthorized,
    isRetryable: false,
    terminalStatus: OutboxCommandStatus.failedRejected,
    userMessageEn: 'You are not assigned to this ticket or lack permission.',
    userMessageAr: 'البلاغ ده مش معاك، أو الصلاحية بتاعتك متسمحش بكده.',
  );

  static const _wrongStep = CommandClassification(
    type: CommandFailureType.terminalIllegalState,
    isRetryable: false,
    terminalStatus: OutboxCommandStatus.failedRejected,
    userMessageEn:
        'This work order is no longer in a state where this action is possible.',
    userMessageAr: 'البلاغ اتنقل لخطوة تانية، فمينفعش تعمل كده دلوقتي.',
  );

  static const _noAnswer = CommandClassification(
    type: CommandFailureType.retryableTransport,
    isRetryable: true,
    terminalStatus: OutboxCommandStatus.failed,
    userMessageEn: 'Network error. Will retry automatically.',
    userMessageAr: 'فيه مشكلة في الشبكة. هنجرّب تاني لوحدنا.',
  );

  /// The session ran out or the database is out of reach: worth another try.
  static final _passing = RegExp(r'^(PGRST(00|30)|08|5)');

  static CommandClassification classify(Object error) {
    if (isRateLimited(error)) {
      return const CommandClassification(
        type: CommandFailureType.retryableRateLimit,
        isRetryable: true,
        terminalStatus: OutboxCommandStatus.failed,
        userMessageEn: 'Rate limit exceeded. Retrying shortly...',
        userMessageAr: 'فيه ضغط على السيرفر. هنجرّب تاني لوحدنا.',
      );
    }

    if (_passwordFirst(error)) return _noAnswer;
    final code = extractErrorCode(error);
    if (error is PostgrestException && _passing.hasMatch(code ?? '')) {
      return _noAnswer;
    }
    final str = error.toString().toLowerCase();

    // 1. Version conflict (40001)
    if (code == '40001' ||
        str.contains('40001') ||
        str.contains('version conflict') ||
        str.contains('version_mismatch')) {
      return const CommandClassification(
        type: CommandFailureType.terminalConflict,
        isRetryable: false,
        terminalStatus: OutboxCommandStatus.failedConflict,
        userMessageEn: 'This work order was already updated by someone else.',
        userMessageAr: 'حد غيّر البلاغ ده قبلك. راجعه وجرّب تاني.',
      );
    }

    // 2. A rule of the path the admin set (approval first, photo needed...).
    final rule = friendlyRule(error.toString(), true);
    if (rule != null) {
      return CommandClassification(
        type: CommandFailureType.terminalMissingData,
        isRetryable: false,
        terminalStatus: OutboxCommandStatus.failedRejected,
        userMessageEn: friendlyRule(error.toString(), false)!,
        userMessageAr: rule,
      );
    }

    // The phone's own checks, before anything is sent.
    if (error is IllegalStateTransitionException) return _wrongStep;
    if (error is SecurityException) return _notAllowed;

    // 3. Unauthorized / Forbidden (42501)
    if (code == '42501' ||
        str.contains('42501') ||
        str.contains('unauthorized') ||
        str.contains('forbidden') ||
        str.contains('not assigned')) {
      return _notAllowed;
    }

    // 3a. Server-side validation: required repair data missing
    //     (e.g. failure_code_required / downtime_required / root_cause_required
    //     from a command queued by an older app build).
    if (str.contains('_required') || str.contains('pm_checklist_incomplete')) {
      return const CommandClassification(
        type: CommandFailureType.terminalMissingData,
        isRetryable: false,
        terminalStatus: OutboxCommandStatus.failedRejected,
        userMessageEn:
            'Required repair data is missing (failure code, downtime or root cause). Open the work order and finish it again.',
        userMessageAr:
            'فيه بيانات ناقصة (كود العطل أو وقت التوقف أو السبب). افتح البلاغ وكمّلها.',
      );
    }

    // 3b. Illegal state transition (P0001)
    if (code == 'P0001' ||
        str.contains('p0001') ||
        str.contains('illegal state') ||
        str.contains('invalid state') ||
        str.contains('invalid_transition')) {
      return _wrongStep;
    }

    // 4. Not found (P0002)
    if (code == 'P0002' ||
        str.contains('p0002') ||
        str.contains('not found') ||
        str.contains('work order not found')) {
      return const CommandClassification(
        type: CommandFailureType.terminalNotFound,
        isRetryable: false,
        terminalStatus: OutboxCommandStatus.failedRejected,
        userMessageEn: 'This work order was not found on the server.',
        userMessageAr: 'البلاغ ده مش موجود على السيرفر.',
      );
    }

    // 5. Schema / constraint errors
    if ((code != null && _terminalCodes.contains(code)) ||
        str.contains('22p02') ||
        str.contains('23502') ||
        str.contains('23503') ||
        str.contains('23505') ||
        str.contains('23514')) {
      return const CommandClassification(
        type: CommandFailureType.terminalConstraint,
        isRetryable: false,
        terminalStatus: OutboxCommandStatus.failedRejected,
        userMessageEn: 'The server did not accept this data. Check it and try again.',
        userMessageAr: 'السيرفر مقبلش البيانات دي. راجعها وجرّب تاني.',
      );
    }

    // 6. Generic PostgrestException with application error code
    if (error is PostgrestException) {
      final c = error.code ?? '';
      if (c.isNotEmpty) {
        return _refused;
      }
    }

    // 7. Retryable transport errors
    if (error is SocketException ||
        error is TimeoutException ||
        error is HttpException ||
        str.contains('socketexception') ||
        str.contains('connection refused') ||
        str.contains('connection closed') ||
        str.contains('connection reset') ||
        str.contains('network is unreachable') ||
        str.contains('handshake failed') ||
        str.contains('failed host lookup') ||
        str.contains('500') ||
        str.contains('502') ||
        str.contains('503') ||
        str.contains('504')) {
      return _noAnswer;
    }

    if (code != null && code.isNotEmpty) {
      return _refused;
    }

    return _noAnswer;
  }

  /// A password reset by the admin: the work goes once the person has chosen the new one.
  static bool _passwordFirst(Object error) => RegExp(
        'password_change_required|block_until_password_changed',
        caseSensitive: false,
      ).hasMatch(error.toString());

  /// Nobody answered, or only the machine in front of a stopped server: nothing is wrong with the command.
  static bool serverAway(Object error) {
    if (_passwordFirst(error)) return true;
    if (error is PostgrestException) {
      return RegExp(r'^(PGRST00|08|57P0|50[234])').hasMatch(error.code ?? '');
    }
    final str = error.toString().toLowerCase();
    return error is SocketException ||
        str.contains('socketexception') ||
        str.contains('connection refused') ||
        str.contains('connection closed') ||
        str.contains('connection reset') ||
        str.contains('network is unreachable') ||
        str.contains('failed host lookup') ||
        RegExp(r'\b50[234]\b').hasMatch(str);
  }

  static String? extractErrorCode(Object error) {
    if (error is PostgrestException) {
      return error.code;
    }
    final match = RegExp(
      r'\b(40001|42501|P0001|P0002|22P02|23502|23503|23505|23514|P0429)\b',
      caseSensitive: false,
    ).firstMatch(error.toString());
    return match?.group(1)?.toUpperCase();
  }

  static bool isRateLimited(Object error) {
    if (error is PostgrestException) {
      final code = error.code ?? '';
      final msg = error.message.toUpperCase();
      return code == 'P0429' || code == '429' || msg.contains('RATE_LIMIT');
    }
    final str = error.toString().toUpperCase();
    return str.contains('P0429') ||
        str.contains('RATE_LIMIT') ||
        str.contains('429');
  }

  static bool isTerminal(Object error) => !classify(error).isRetryable;
  static bool isRetryable(Object error) => classify(error).isRetryable;
}

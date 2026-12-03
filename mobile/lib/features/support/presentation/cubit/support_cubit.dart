import 'dart:io';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/support_repository.dart';

class SupportState extends Equatable {
  final bool loading;
  final bool submitting;
  final bool offline;
  final List<SupportTicket> tickets;
  final String? errorKey;
  final String? successKey;

  const SupportState({
    this.loading = false,
    this.submitting = false,
    this.offline = false,
    this.tickets = const [],
    this.errorKey,
    this.successKey,
  });

  SupportState copyWith({
    bool? loading,
    bool? submitting,
    bool? offline,
    List<SupportTicket>? tickets,
    String? errorKey,
    bool clearError = false,
    String? successKey,
    bool clearSuccess = false,
  }) {
    return SupportState(
      loading: loading ?? this.loading,
      submitting: submitting ?? this.submitting,
      offline: offline ?? this.offline,
      tickets: tickets ?? this.tickets,
      errorKey: clearError ? null : (errorKey ?? this.errorKey),
      successKey: clearSuccess ? null : (successKey ?? this.successKey),
    );
  }

  @override
  List<Object?> get props => [
        loading,
        submitting,
        offline,
        tickets,
        errorKey,
        successKey,
      ];
}

class SupportCubit extends Cubit<SupportState> {
  final SupportRepository _repository;

  SupportCubit(this._repository) : super(const SupportState());

  Future<void> load() async {
    emit(state.copyWith(loading: true, clearError: true));
    try {
      final list = await _repository.myTickets();
      emit(
        state.copyWith(
          loading: false,
          offline: false,
          tickets: list,
          clearError: true,
        ),
      );
    } catch (e) {
      final isOffline = _looksOffline(e);
      emit(
        state.copyWith(
          loading: false,
          offline: isOffline,
          errorKey: isOffline ? 'support_offline_notice' : 'support_err_generic',
        ),
      );
    }
  }

  Future<bool> submit({
    required String kind,
    String? category,
    required String subject,
    required String body,
  }) async {
    final trimmedSubject = subject.trim();
    final trimmedBody = body.trim();

    if (trimmedSubject.length < 3 || trimmedSubject.length > 120) {
      emit(
        state.copyWith(
          errorKey: 'support_err_subject',
          clearSuccess: true,
        ),
      );
      return false;
    }
    if (trimmedBody.isEmpty || trimmedBody.length > 4000) {
      emit(
        state.copyWith(
          errorKey: 'support_err_body',
          clearSuccess: true,
        ),
      );
      return false;
    }
    if (kind == 'complaint' && (category == null || category.trim().isEmpty)) {
      emit(
        state.copyWith(
          errorKey: 'support_err_category',
          clearSuccess: true,
        ),
      );
      return false;
    }

    emit(
      state.copyWith(
        submitting: true,
        clearError: true,
        clearSuccess: true,
      ),
    );
    try {
      await _repository.submit(
        kind: kind,
        category: kind == 'complaint' ? category : null,
        subject: trimmedSubject,
        body: trimmedBody,
      );
      final list = await _repository.myTickets();
      emit(
        state.copyWith(
          submitting: false,
          offline: false,
          tickets: list,
          successKey: 'support_submitted',
          clearError: true,
        ),
      );
      return true;
    } catch (e) {
      final isOffline = _looksOffline(e);
      emit(
        state.copyWith(
          submitting: false,
          offline: isOffline,
          errorKey: isOffline ? 'support_offline_notice' : 'support_err_generic',
        ),
      );
      return false;
    }
  }

  bool _looksOffline(Object error) {
    if (error is SocketException) return true;
    final msg = error.toString().toLowerCase();
    return msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('clientexception') ||
        msg.contains('network') ||
        msg.contains('unavailable');
  }
}

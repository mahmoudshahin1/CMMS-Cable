import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;

import 'auth_state.dart';
import '../../../../core/config/app_config.dart';
import '../../domain/models/user_model.dart';
import '../../domain/enums/user_role.dart';
import '../../domain/enums/app_permission.dart';
import '../../domain/repositories/auth_repository.dart';
import '../../../../core/auth/shift_session.dart';
import '../../../../core/database/hive_boxes.dart';
import '../../../../core/errors/auth_exceptions.dart';
import '../../../../core/sync/manager/sync_manager.dart';
import '../../../../core/sync/outbox/outbox_local_data_source.dart';
import '../../../../core/notifications/push_notification_service.dart';

/// Manages authentication state using a [AuthRepository] backend.
///
/// The session stays open through a bad network and closes only when the server
/// refuses it, when the person signs out, or when the shift changes.
class AuthCubit extends Cubit<AuthState> {
  static const Duration _sessionCheckInterval = Duration(minutes: 2);

  static const String shiftMessageAr =
      'الوردية اتغيرت. سجّل الدخول مرة أخرى للمتابعة.';
  static const String shiftMessageEn =
      'The shift has changed. Sign in again to continue.';
  static const String revokedMessage =
      'تم تسجيل الدخول من جهاز آخر أو انتهت الجلسة. يرجى تسجيل الدخول مرة أخرى.';

  final AuthRepository _authRepository;
  final SyncManager? _syncManager;
  final Future<bool> Function() _serverReachable;

  Timer? _periodicCheckTimer;
  bool _validatingSession = false;
  bool _ending = false;
  DateTime? _holdingSince;

  /// A first password that was saved before the server lifted the lock.
  (String userId, String password)? _saved;

  AuthCubit(
    this._authRepository, {
    SyncManager? syncManager,
    Future<bool> Function()? serverReachable,
  })  : _syncManager = syncManager,
        _serverReachable = serverReachable ?? _probeServer,
        super(AuthInitial()) {
    _initAuth();
  }

  /// Queued work is put in this name even if the session drops mid-action.
  Future<void> _rememberUser(String userId) async {
    if (Hive.isBoxOpen(HiveBoxes.settingsBox)) {
      await Hive.box(HiveBoxes.settingsBox).put(HiveOutboxLocalDataSource.lastUserKey, userId);
    }
  }

  /// Any answer from the server counts, a refusal too.
  static Future<bool> _probeServer() async {
    try {
      await Supabase.instance.client.auth.getUser().timeout(const Duration(seconds: 4));
      return true;
    } on AuthException catch (e) {
      // A page from a captive portal or another device is not our server.
      return e is! AuthRetryableFetchException && e is! AuthUnknownException;
    } catch (_) {
      return false;
    }
  }

  /// An outage also restarts the wait for queued work.
  Future<bool> canReachServer() async {
    final reachable = await _serverReachable();
    if (!reachable) _holdingSince = null;
    return reachable;
  }

  bool _readIsArabic() {
    try {
      if (Hive.isBoxOpen(HiveBoxes.settingsBox)) {
        final raw = Hive.box(HiveBoxes.settingsBox).get('locale');
        if (raw is String) return raw.toLowerCase().startsWith('ar');
      }
    } catch (_) {}
    return true;
  }

  void _cancelSessionTimers() {
    _periodicCheckTimer?.cancel();
    _periodicCheckTimer = null;
  }

  void _startSessionWatchers() {
    _cancelSessionTimers();
    _periodicCheckTimer = Timer.periodic(_sessionCheckInterval, (_) {
      unawaited(validateSession());
    });
  }

  Future<void> _expireSession(String message) async {
    // The first reason given is the one the person reads.
    if (_ending) return;
    _ending = true;
    _holdingSince = null;
    _cancelSessionTimers();
    await _syncManager?.waitForIdle(timeout: const Duration(seconds: 10));
    _syncManager?.onUserLoggedOut();
    try {
      await PushNotificationService.instance.unregisterDevice();
    } catch (_) {}
    try {
      await _authRepository.signOut();
    } catch (_) {}
    await ShiftSession.instance.end();
    if (!isClosed) {
      emit(AuthError(message));
    }
    _ending = false;
  }

  /// How long it keeps trying to send queued work, once the server answers.
  static const Duration sendBeforeSignOut = Duration(minutes: 10);

  /// Signs out when the shift this person signed in for is over. With the server
  /// out of reach nobody could sign in again, so it waits until it answers, and
  /// for a while until this person's queued work has gone.
  /// Hive caches and the pending outbox queue are kept.
  Future<bool> endShiftIfOver({DateTime? now, bool? isArabic}) async {
    if (state is! Authenticated || !ShiftSession.instance.isOver(now: now)) return false;
    if (!await _serverReachable()) {
      _holdingSince = null;
      return false;
    }
    final unsent = await _syncManager?.sendQueuedWork() ?? 0;
    // Signed out by hand while sending.
    if (state is! Authenticated || !ShiftSession.instance.isOver(now: now)) return false;
    final since = _holdingSince ??= now ?? DateTime.now();
    if (unsent > 0 && (now ?? DateTime.now()).difference(since) < sendBeforeSignOut) return false;
    final ar = isArabic ?? _readIsArabic();
    await _expireSession(ar ? shiftMessageAr : shiftMessageEn);
    return true;
  }

  /// Validates that the current session has not been revoked by a login on
  /// another device.
  Future<void> validateSession() async {
    if (state is! Authenticated || _validatingSession || _ending) return;
    _validatingSession = true;
    try {
      try {
        final client = Supabase.instance.client;
        if (client.auth.currentSession == null) {
          await _expireSession(
            'انتهت الجلسة. يرجى تسجيل الدخول مرة أخرى.',
          );
          return;
        }
        await _checkWithServer(client);
      } catch (e) {
        // Signed out meanwhile (shift change or by hand): keep that message.
        if (state is Authenticated && endsSession(e)) await _expireSession(revokedMessage);
      }
    } finally {
      _validatingSession = false;
    }
  }

  /// An expired token is renewed first: after a long time offline the old one
  /// is refused although the session is still good.
  static Future<void> _checkWithServer(SupabaseClient client) async {
    if (client.auth.currentSession?.isExpired ?? false) {
      await client.auth.refreshSession().timeout(const Duration(seconds: 4));
    }
    try {
      await client.auth.getUser().timeout(const Duration(seconds: 4));
    } on AuthException catch (e) {
      if (e.statusCode != '401' && e.statusCode != '403') rethrow;
      // With a slow phone clock the token is old although it does not look it.
      await client.auth.refreshSession().timeout(const Duration(seconds: 4));
      await client.auth.getUser().timeout(const Duration(seconds: 4));
    }
  }

  /// Check for an existing session on app start.
  ///
  /// Gracefully handles cases where Supabase isn't initialized
  /// (e.g. in unit tests or when initialization fails).
  Future<void> _initAuth() async {
    try {
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      if (session != null) {
        // Work queued by the old version has no author; it is this person's.
        await _syncManager?.adoptQueuedWork(session.user.id);
        await _rememberUser(session.user.id);
        AppConfig.instance.loadCached(session.user.id);
        // A session saved by an older version counts from its own sign-in.
        if (ShiftSession.instance.signedIn == null) {
          final last = DateTime.tryParse(session.user.lastSignInAt ?? '');
          await ShiftSession.instance.begin(last?.toLocal());
        }
        if (ShiftSession.instance.isOver() &&
            await _serverReachable() &&
            await (_syncManager?.sendQueuedWork() ?? Future.value(0)) == 0) {
          await _expireSession(_readIsArabic() ? shiftMessageAr : shiftMessageEn);
          return;
        }

        emit(AuthLoading());
        try {
          await _checkWithServer(client);
        } catch (e) {
          if (endsSession(e)) {
            await _expireSession(revokedMessage);
            return;
          }
        }

        final userId = session.user.id;
        final profile = await _authRepository.getUserProfile(userId);
        emit(Authenticated(profile));
        _startSessionWatchers();
        unawaited(_syncManager?.onUserAuthenticated(profile));
        // Register FCM token and process any cold-start notification
        unawaited(PushNotificationService.instance.registerDevice(userId));
        PushNotificationService.instance.processPendingInitialMessage();
      } else {
        emit(Unauthenticated());
      }
    } catch (e) {
      // Supabase not initialized, or profile fetch failed -> force login
      emit(Unauthenticated());
    }
  }

  /// Authenticate with email and password via Supabase.
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    if (kDebugMode) {
      debugPrint('🔐 AuthCubit.signIn called');
    }
    emit(AuthLoading());
    try {
      final user = await _authRepository.signIn(
        email: email,
        password: password,
      );
      await ShiftSession.instance.begin();
      await _rememberUser(user.id);
      if (kDebugMode) {
        debugPrint('✅ AuthCubit.signIn success: ${user.name} (${user.role})');
      }
      emit(Authenticated(user));
      _startSessionWatchers();
      unawaited(_syncManager?.onUserAuthenticated(user, forceInitialSync: true));
      // Register FCM token for push notifications
      unawaited(PushNotificationService.instance.registerDevice(user.id));
    } on InvalidCredentialsException catch (e) {
      if (kDebugMode) {
        debugPrint('❌ AuthCubit.signIn InvalidCredentialsException: ${e.message}');
      }
      emit(AuthError(e.message));
    } on AccountLockedException catch (e) {
      emit(AuthLocked(e.message, minutes: e.minutes, tries: e.tries));
    } on NetworkException catch (e) {
      if (kDebugMode) {
        debugPrint('❌ AuthCubit.signIn NetworkException: ${e.message}');
      }
      emit(AuthError(e.message));
    } on ProfileNotFoundException catch (e) {
      if (kDebugMode) {
        debugPrint('❌ AuthCubit.signIn ProfileNotFoundException: ${e.message}');
      }
      emit(AuthError(e.message));
    } catch (e) {
      if (kDebugMode) {
        debugPrint('❌ AuthCubit.signIn Unexpected error: $e');
      }
      emit(AuthError('خطأ غير متوقع: $e'));
    }
  }

  /// Sign out and clear the session (keeping Hive caches and pending outbox).
  Future<void> signOut() async {
    // A second tap while queued work is being sent does nothing.
    if (_ending) return;
    _ending = true;
    try {
      await _signOut();
    } finally {
      _ending = false;
    }
  }

  Future<void> _signOut() async {
    // Queued work goes while this person is still signed in, if the server answers.
    if (await _serverReachable()) await _syncManager?.sendQueuedWork();
    _holdingSince = null;
    _cancelSessionTimers();
    await _syncManager?.waitForIdle(timeout: const Duration(seconds: 10));
    _syncManager?.onUserLoggedOut();
    // Remove device token before signing out (while session is still valid)
    try {
      await PushNotificationService.instance.unregisterDevice();
    } catch (e) {
      if (kDebugMode) {
        debugPrint('⚠️ Error during unregisterDevice: $e');
      }
    }
    try {
      await _authRepository.signOut();
    } catch (_) {
      // Always transition to unauthenticated even if network fails
    }
    await ShiftSession.instance.end();
    emit(Unauthenticated());
  }

  @override
  Future<void> close() {
    _cancelSessionTimers();
    return super.close();
  }

  /// Updates the user's password via Supabase Auth and clears the
  /// server-side `must_change_password` flag via `rpc_clear_must_change_password`.
  Future<void> changeInitialPassword(String newPassword) async {
    final user = currentUser;
    if (user == null) return;
    final client = Supabase.instance.client;
    // The first call may go through and the second fail. Trying again with the
    // same password then only repeats the second.
    const limit = Duration(seconds: 15);
    AuthException? same;
    if (_saved != (user.id, newPassword)) {
      try {
        await client.auth.updateUser(UserAttributes(password: newPassword)).timeout(limit);
      } on AuthException catch (e) {
        if (e.code != 'same_password') rethrow;
        // The old password typed again, or the new one whose answer was lost: the server knows which.
        same = e;
      }
      if (same == null) _saved = (user.id, newPassword);
    }
    try {
      await client.rpc('rpc_clear_must_change_password').timeout(limit);
    } on PostgrestException catch (e) {
      if (same != null && e.code == '42501') throw same;
      rethrow;
    }
    _saved = null;
    final updated = user.copyWith(mustChangePassword: false);
    // Also for a start without the server, or this screen would come back.
    if (Hive.isBoxOpen(HiveBoxes.usersBox)) {
      await Hive.box<UserModel>(HiveBoxes.usersBox).put(updated.id, updated);
    }
    emit(Authenticated(updated));
    unawaited(_syncManager?.onUserAuthenticated(updated, forceInitialSync: true));
  }

  /// For test fixtures only — allows switching authenticated user directly without network.
  @visibleForTesting
  void switchUser(UserModel user) {
    emit(Authenticated(user));
  }

  /// Returns the currently authenticated user, or `null`.
  UserModel? get currentUser {
    if (state is Authenticated) {
      return (state as Authenticated).user;
    }
    return null;
  }

  /// Check if the current user has one of the given [roles].
  bool hasRole(List<UserRole> roles) {
    if (state is Authenticated) {
      return roles.contains((state as Authenticated).user.role);
    }
    return false;
  }

  /// Check if the current user has a specific [permission].
  bool can(AppPermission permission) {
    if (state is! Authenticated) return false;
    final role = (state as Authenticated).user.role;
    final config = AppConfig.instance;

    switch (permission) {
      case AppPermission.logDowntime:
        return role.isProductionSide || role.isMaintenanceLead;
      case AppPermission.confirmTestRun:
        return config.can('order_test', orElse: role.isProductionSide);
      case AppPermission.recordProcessLogs:
        return role == UserRole.operator;
      case AppPermission.assignTechnician:
        return config.can('order_assign', orElse: role.isMaintenanceLead);
      case AppPermission.startRepair:
      case AppPermission.addSpareParts:
      case AppPermission.completeRepair:
        return config.can('order_execute', orElse: role == UserRole.maintenanceTech || role.isMaintenanceLead);
      case AppPermission.reclassifyDowntime:
        return role.isProductionLead || role.isMaintenanceLead;
      case AppPermission.approveAndClose:
        return config.can('order_close', orElse: role.isMaintenanceLead || role.isProductionLead || role == UserRole.plantManager);
      case AppPermission.viewAnalytics:
      case AppPermission.exportReports:
        return config.can('page_report', orElse: true);
    }
  }
}

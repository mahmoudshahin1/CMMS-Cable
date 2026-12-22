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
import '../../../../core/auth/idle_timeout_service.dart';
import '../../../../core/database/hive_boxes.dart';
import '../../../../core/errors/auth_exceptions.dart';
import '../../../../core/sync/manager/sync_manager.dart';
import '../../../../core/notifications/push_notification_service.dart';

/// Manages authentication state using a [AuthRepository] backend.
///
/// Enforces single-active-session validation against Supabase Auth and
/// dynamic inactivity auto sign-out via [IdleTimeoutService] (`app_settings.idle_timeout_minutes`).
class AuthCubit extends Cubit<AuthState> {
  static const Duration _sessionCheckInterval = Duration(minutes: 2);

  static const String inactivityMessageAr =
      'تم تسجيل خروجك تلقائيًا بسبب عدم الاستخدام. سجّل الدخول مرة أخرى للمتابعة.';
  static const String inactivityMessageEn =
      'You were signed out automatically because of inactivity. Sign in again to continue.';

  final AuthRepository _authRepository;
  final SyncManager? _syncManager;

  Timer? _periodicCheckTimer;
  bool _validatingSession = false;

  /// A first password that was saved before the server lifted the lock.
  (String userId, String password)? _saved;

  AuthCubit(
    this._authRepository, {
    SyncManager? syncManager,
  })  : _syncManager = syncManager,
        super(AuthInitial()) {
    _initAuth();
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
    _cancelSessionTimers();
    await _syncManager?.waitForIdle(timeout: const Duration(seconds: 10));
    _syncManager?.onUserLoggedOut();
    try {
      await PushNotificationService.instance.unregisterDevice();
    } catch (_) {}
    try {
      await _authRepository.signOut();
    } catch (_) {}
    if (!isClosed) {
      emit(AuthError(message));
    }
  }

  /// Signs out automatically due to inactivity while preserving Hive caches
  /// (machines, departments) and the pending outbox queue.
  Future<void> signOutForInactivity({bool? isArabic}) async {
    final ar = isArabic ?? _readIsArabic();
    await _expireSession(ar ? inactivityMessageAr : inactivityMessageEn);
  }

  /// Validates that the current session has not been revoked by a login on
  /// another device.
  Future<void> validateSession() async {
    if (state is! Authenticated || _validatingSession) return;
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
        await client.auth.getUser().timeout(const Duration(seconds: 4));
      } on AuthException {
        await _expireSession(
          'تم تسجيل الدخول من جهاز آخر أو انتهت الجلسة. يرجى تسجيل الدخول مرة أخرى.',
        );
      } catch (_) {
        // Ignore transient offline/timeout errors.
      }
    } finally {
      _validatingSession = false;
    }
  }

  /// Check for an existing session on app start.
  ///
  /// Gracefully handles cases where Supabase isn't initialized
  /// (e.g. in unit tests or when initialization fails).
  Future<void> _initAuth() async {
    try {
      IdleTimeoutService.instance.loadCached();
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      if (session != null) {
        if (IdleTimeoutService.instance.isExpired()) {
          await signOutForInactivity();
          return;
        }

        emit(AuthLoading());
        try {
          await client.auth.getUser().timeout(const Duration(seconds: 4));
        } on AuthException {
          await _expireSession(
            'تم تسجيل الدخول من جهاز آخر أو انتهت الجلسة. يرجى تسجيل الدخول مرة أخرى.',
          );
          return;
        } catch (_) {
          // Offline tolerance during startup
        }

        final userId = session.user.id;
        final profile = await _authRepository.getUserProfile(userId);
        emit(Authenticated(profile));
        _startSessionWatchers();
        unawaited(IdleTimeoutService.instance.refreshFromServer());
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
      IdleTimeoutService.instance.resetOnFreshLogin();
      if (kDebugMode) {
        debugPrint('✅ AuthCubit.signIn success: ${user.name} (${user.role})');
      }
      emit(Authenticated(user));
      _startSessionWatchers();
      unawaited(IdleTimeoutService.instance.refreshFromServer());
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
    if (_saved != (user.id, newPassword)) {
      await client.auth.updateUser(UserAttributes(password: newPassword));
      _saved = (user.id, newPassword);
    }
    await client.rpc('rpc_clear_must_change_password');
    _saved = null;
    final updated = user.copyWith(mustChangePassword: false);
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

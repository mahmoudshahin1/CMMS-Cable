import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;

import 'auth_state.dart';
import '../../domain/models/user_model.dart';
import '../../domain/enums/user_role.dart';
import '../../domain/enums/app_permission.dart';
import '../../domain/repositories/auth_repository.dart';
import '../../../../core/database/hive_boxes.dart';
import '../../../../core/errors/auth_exceptions.dart';
import '../../../../core/sync/manager/sync_manager.dart';
import '../../../../core/notifications/push_notification_service.dart';

/// Manages authentication state using a [AuthRepository] backend.
///
/// Enforces a strict 1-hour maximum session duration and single-active-session
/// validation against Supabase Auth.
class AuthCubit extends Cubit<AuthState> {
  static const Duration maxSessionDuration = Duration(hours: 1);
  static const Duration _sessionCheckInterval = Duration(minutes: 2);
  static const String _sessionStartedAtKey = 'auth_session_started_at';

  final AuthRepository _authRepository;
  final SyncManager? _syncManager;

  Timer? _expiryTimer;
  Timer? _periodicCheckTimer;
  bool _validatingSession = false;

  AuthCubit(
    this._authRepository, {
    SyncManager? syncManager,
  })  : _syncManager = syncManager,
        super(AuthInitial()) {
    _initAuth();
  }

  int? _readSessionStartedAtMs() {
    try {
      if (!Hive.isBoxOpen(HiveBoxes.settingsBox)) return null;
      final val = Hive.box(HiveBoxes.settingsBox).get(_sessionStartedAtKey);
      return val is int ? val : null;
    } catch (_) {
      return null;
    }
  }

  void _saveSessionStartedAtMs(int ms) {
    try {
      if (!Hive.isBoxOpen(HiveBoxes.settingsBox)) return;
      Hive.box(HiveBoxes.settingsBox).put(_sessionStartedAtKey, ms);
    } catch (_) {}
  }

  void _clearSessionStartedAt() {
    try {
      if (!Hive.isBoxOpen(HiveBoxes.settingsBox)) return;
      Hive.box(HiveBoxes.settingsBox).delete(_sessionStartedAtKey);
    } catch (_) {}
  }

  bool _isSessionExpiredLocally() {
    final startedAtMs = _readSessionStartedAtMs();
    if (startedAtMs == null) return false;
    final elapsed = DateTime.now().millisecondsSinceEpoch - startedAtMs;
    return elapsed >= maxSessionDuration.inMilliseconds;
  }

  Duration _remainingSessionDuration() {
    final startedAtMs = _readSessionStartedAtMs();
    if (startedAtMs == null) return maxSessionDuration;
    final elapsedMs = DateTime.now().millisecondsSinceEpoch - startedAtMs;
    final remainingMs = maxSessionDuration.inMilliseconds - elapsedMs;
    return remainingMs <= 0
        ? Duration.zero
        : Duration(milliseconds: remainingMs);
  }

  void _cancelSessionTimers() {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    _periodicCheckTimer?.cancel();
    _periodicCheckTimer = null;
  }

  void _startSessionWatchers() {
    _cancelSessionTimers();
    final remaining = _remainingSessionDuration();
    if (remaining <= Duration.zero) {
      unawaited(_expireSession(
        'انتهت صلاحية الجلسة (الحد الأقصى ساعة واحدة). يرجى تسجيل الدخول مرة أخرى.',
      ));
      return;
    }
    _expiryTimer = Timer(remaining, () {
      unawaited(_expireSession(
        'انتهت صلاحية الجلسة (الحد الأقصى ساعة واحدة). يرجى تسجيل الدخول مرة أخرى.',
      ));
    });
    _periodicCheckTimer = Timer.periodic(_sessionCheckInterval, (_) {
      unawaited(validateSession());
    });
  }

  Future<void> _expireSession(String message) async {
    _cancelSessionTimers();
    _clearSessionStartedAt();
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

  /// Validates that the current session has not exceeded the 1-hour limit and
  /// has not been revoked by a login on another device.
  Future<void> validateSession() async {
    if (state is! Authenticated || _validatingSession) return;
    _validatingSession = true;
    try {
      if (_isSessionExpiredLocally()) {
        await _expireSession(
          'انتهت صلاحية الجلسة (الحد الأقصى ساعة واحدة). يرجى تسجيل الدخول مرة أخرى.',
        );
        return;
      }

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
        // Ignore transient offline/timeout errors while within the 1-hour window.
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
      final client = Supabase.instance.client;
      final session = client.auth.currentSession;
      if (session != null) {
        if (_isSessionExpiredLocally()) {
          await _expireSession(
            'انتهت صلاحية الجلسة (الحد الأقصى ساعة واحدة). يرجى تسجيل الدخول مرة أخرى.',
          );
          return;
        }
        if (_readSessionStartedAtMs() == null) {
          _saveSessionStartedAtMs(DateTime.now().millisecondsSinceEpoch);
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
          // Offline tolerance during startup if within 1-hour window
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
        _clearSessionStartedAt();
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
      _saveSessionStartedAtMs(DateTime.now().millisecondsSinceEpoch);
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

  /// Sign out and clear the session.
  Future<void> signOut() async {
    _cancelSessionTimers();
    _clearSessionStartedAt();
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
    await client.auth.updateUser(UserAttributes(password: newPassword));
    await client.rpc('rpc_clear_must_change_password');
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

    switch (permission) {
      case AppPermission.logDowntime:
        return role.isProductionSide || role.isMaintenanceLead;
      case AppPermission.confirmTestRun:
        return role.isProductionSide;
      case AppPermission.recordProcessLogs:
        return role == UserRole.operator;
      case AppPermission.assignTechnician:
        return role.isMaintenanceLead;
      case AppPermission.startRepair:
      case AppPermission.addSpareParts:
      case AppPermission.completeRepair:
        return role == UserRole.maintenanceTech || role.isMaintenanceLead;
      case AppPermission.reclassifyDowntime:
        return role.isProductionLead || role.isMaintenanceLead;
      case AppPermission.approveAndClose:
        return role.isMaintenanceLead || role.isProductionLead;
      case AppPermission.viewAnalytics:
      case AppPermission.exportReports:
        return true;
    }
  }
}

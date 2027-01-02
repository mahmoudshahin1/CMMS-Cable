import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/config/app_config.dart';
import '../../../../core/database/hive_boxes.dart';
import '../../../../core/errors/auth_exceptions.dart';
import '../../../../core/auth/user_directory_helper.dart';
import '../../../../core/utils/digits.dart';
import '../../domain/models/user_model.dart';
import '../../domain/enums/user_role.dart';
import '../../domain/repositories/auth_repository.dart';
import '../mock_users.dart';
import '../device_login_guard.dart';

/// Supabase-backed implementation of [AuthRepository].
///
/// Uses `supabase.auth` for sign-in/sign-out and queries the
/// `public.user_profiles` table for role & profile data.
class SupabaseAuthRepository implements AuthRepository {
  final SupabaseClient _client;
  UserModel? _cachedUser;

  SupabaseAuthRepository({SupabaseClient? client})
      : _client = client ?? Supabase.instance.client;

  @override
  UserModel? get cachedUser => _cachedUser;

  final DeviceLoginGuard _guard = DeviceLoginGuard();

  /// The server finds the account behind the employee code and checks the
  /// password itself. A server from before 1.5 has no such door: there a code
  /// is the start of the internal address.
  Future<AuthResponse> _signInWithCode(String code, String password) async {
    try {
      final answer = await _client.functions.invoke('code-login', body: {'code': code, 'password': password});
      final token = (answer.data as Map?)?['refresh_token'] as String?;
      if (token != null) return await _client.auth.setSession(token);
    } on FunctionException catch (e) {
      final details = e.details;
      if (details is Map && details['error_code'] != null) {
        throw AuthApiException('${details['msg'] ?? 'Invalid login credentials'}', statusCode: '${e.status}', code: '${details['error_code']}');
      }
      if (kDebugMode) debugPrint('code-login is not there (${e.status}); using the address');
    }
    return _client.auth.signInWithPassword(email: '${code.toLowerCase()}@energya.local', password: password);
  }

  @override
  Future<UserModel> signIn({
    required String email,
    required String password,
  }) async {
    final wait = _guard.minutesLeft;
    if (wait > 0) {
      throw InvalidCredentialsException('محاولات دخول غلط كتير على الجهاز ده. استنى $wait دقيقة.');
    }
    try {
      if (kDebugMode) {
        debugPrint('📡 SupabaseAuthRepository: calling signInWithPassword for $email');
      }
      final response = email.contains('@')
          ? await _client.auth.signInWithPassword(email: email, password: password)
          : await _signInWithCode(normalizeDigits(email), password);

      final user = response.user;
      if (user == null) {
        if (kDebugMode) {
          debugPrint('⚠️ SupabaseAuthRepository: user is null in response');
        }
        throw const InvalidCredentialsException();
      }

      // The same account may stay open on the site and on the phone together.
      if (kDebugMode) {
        debugPrint('📡 SupabaseAuthRepository: auth successful (UID: ${user.id}), fetching profile...');
      }
      final UserModel profile;
      try {
        profile = await getUserProfile(user.id);
      } catch (_) {
        // Or the next one to open this shared phone would be inside as this person.
        await signOut();
        rethrow;
      }
      _cachedUser = profile;
      if (kDebugMode) {
        debugPrint('📡 SupabaseAuthRepository: profile retrieved: ${profile.name}');
      }
      return profile;
    } on AuthException catch (e) {
      debugPrint('❌ SupabaseAuthRepository AuthException: [${e.statusCode}] ${e.message}');
      // No answer, or a page that is not our server's.
      if (e is AuthRetryableFetchException) throw const NetworkException();
      final locked = AccountLockedException.parse(e.message);
      if (locked != null) throw locked;
      // Only a wrong password counts: one locked account must not stop a shared phone.
      if (e.message.toLowerCase().contains('invalid login credentials')) {
        await _guard.wrongPassword();
      }
      String friendlyMessage = 'بيانات الدخول غير صحيحة';
      final msg = e.message.toLowerCase();
      if (msg.contains('invalid login credentials') || msg.contains('invalid_credentials')) {
        friendlyMessage = 'كود الموظف أو كلمة السر غلط. لو اتكررت كذا مرة الحساب هيتقفل.';
      } else if (msg.contains('database error querying schema') || msg.contains('unexpected_failure')) {
        friendlyMessage = 'حسابات المستخدمين في Supabase تحتاج إلى تشغيل كود الإصلاح (SQL Fix) في SQL Editor لتفعيلها.';
      } else if (msg.contains('email not confirmed')) {
        friendlyMessage = 'البريد الإلكتروني لم يتم تأكيده بعد في Supabase';
      } else if (msg.contains('rate limit') || msg.contains('too many requests')) {
        friendlyMessage = 'تم تجاوز عدد المحاولات، يرجى الانتظار دقيقة والمحاولة ثانية';
      } else if (e.message.isNotEmpty) {
        friendlyMessage = e.message;
      }
      throw InvalidCredentialsException(friendlyMessage);
    } on SocketException catch (e) {
      debugPrint('❌ SupabaseAuthRepository SocketException: $e');
      throw const NetworkException();
    } on InvalidCredentialsException {
      rethrow;
    } on AccountLockedException {
      rethrow;
    } on ProfileNotFoundException catch (e) {
      debugPrint('❌ SupabaseAuthRepository ProfileNotFoundException: ${e.message}');
      rethrow;
    } on NetworkException {
      rethrow;
    } catch (e) {
      debugPrint('❌ SupabaseAuthRepository unexpected error: $e');
      // Catch-all for unexpected errors (e.g. DNS resolution failures)
      if (e.toString().contains('SocketException') ||
          e.toString().contains('NetworkException') ||
          e.toString().contains('Failed host lookup')) {
        throw const NetworkException();
      }
      throw InvalidCredentialsException('خطأ غير متوقع: $e');
    }
  }

  @override
  Future<UserModel> getUserProfile(String userId) async {
    final localProfile = _getLocalUserProfile(userId);
    Object? problem;
    // With a copy on the phone one short try is enough. Without one it is worth waiting: who somebody
    // is, is never guessed, or a technician would get the operator's screens.
    for (final seconds in localProfile != null ? const [4] : const [5, 10, 15]) {
      try {
        final profile = await _remoteProfile(userId, Duration(seconds: seconds));
        if (profile != null) return profile;
        problem = null;
        break;
      } catch (e) {
        debugPrint('⚠️ SupabaseAuthRepository: remote profile fetch failed: $e');
        problem = e;
      }
    }

    if (!AppConfig.instance.isLoaded) await AppConfig.instance.refresh(userId);
    if (localProfile != null) {
      debugPrint('📦 SupabaseAuthRepository: restored profile from Hive for $userId');
      _cachedUser = localProfile;
      UserDirectoryHelper.registerUser(localProfile);
      return localProfile;
    }
    if (problem != null) throw const NetworkException();
    throw ProfileNotFoundException(
      userId: userId,
      message: 'لم يتم العثور على الملف الشخصي للمستخدم $userId',
    );
  }

  /// Null when the server has no such person.
  Future<UserModel?> _remoteProfile(String userId, Duration limit) async {
    final response = await _client
        .from('user_profiles')
        .select()
        .eq('id', userId)
        .maybeSingle()
        .timeout(limit);
    if (response == null) return null;
    final enriched = Map<String, dynamic>.from(response);
    try {
      final factoryRows = await _client
          .from('user_factory_access')
          .select('factory_code')
          .eq('user_id', userId)
          .timeout(const Duration(seconds: 3));
      if (factoryRows.isNotEmpty) {
        enriched['factory_access'] = factoryRows
            .map((r) => (r as Map)['factory_code']?.toString() ?? '')
            .where((c) => c.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    try {
      final assignRows = await _client
          .from('user_machine_assignments')
          .select('machine_id, kind')
          .eq('user_id', userId)
          .timeout(const Duration(seconds: 3));
      if (assignRows.isNotEmpty) {
        enriched['assigned_machine_ids'] = assignRows
            .map((r) => (r as Map)['machine_id']?.toString() ?? '')
            .where((c) => c.isNotEmpty)
            .toList();
        final hasShift = assignRows.any(
          (r) => (r as Map)['kind']?.toString() == 'shift',
        );
        if (hasShift &&
            (enriched['scope_level'] == null ||
                enriched['scope_level'].toString().isEmpty ||
                enriched['scope_level'] == 'department')) {
          enriched['scope_level'] = 'machine';
        }
      }
    } catch (_) {}
    await AppConfig.instance.refresh(userId);
    // A role the admin added works like one of the built-in roles.
    enriched['role'] = AppConfig.instance.actsAs ?? enriched['role'];
    final authUser = _client.auth.currentUser;
    final email = authUser?.email ?? '';
    final profile = UserModel.fromSupabaseProfile(
      enriched,
      email: email,
    );
    _cachedUser = profile;
    UserDirectoryHelper.registerUser(profile);
    _persistUserLocally(profile);
    return profile;
  }

  @override
  Future<void> signOut() async {
    try {
      // The phone forgets the session first; telling the server must not keep the person waiting.
      await _client.auth.signOut().timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('⚠️ SupabaseAuthRepository: the server was not told of the sign-out: $e');
    }
    await AppConfig.instance.clear();
    _cachedUser = null;
  }

  @override
  Future<List<UserModel>> getUsersByRole(
    String role, {
    String? speciality,
  }) async {
    try {
      debugPrint('📡 SupabaseAuthRepository: fetching users with role=$role speciality=$speciality');

      // Normalize role names: TECHNICIAN and MAINTENANCE_TECH are synonymous
      final isTechRole = role.toUpperCase() == 'TECHNICIAN' ||
          role.toUpperCase() == 'MAINTENANCE_TECH';

      var query = _client.from('user_profiles').select();

      if (isTechRole) {
        final codes = {'TECHNICIAN', 'MAINTENANCE_TECH', ...AppConfig.instance.workerRoles};
        query = query.eq('is_active', true).inFilter('role', [for (final c in codes) ...[c, c.toLowerCase()]]);
      } else {
        query = query.inFilter('role', [role.toUpperCase(), role.toLowerCase()]);
      }

      // Column name in DB is 'specialty' (not 'speciality')
      if (speciality != null && speciality.isNotEmpty) {
        // Technicians with 'ALL' or matching speciality should appear
        query = query.or('specialty.ilike.%$speciality%,specialty.ilike.%ALL%,specialty.ilike.%BOTH%');
      }

      final response = await query.timeout(const Duration(seconds: 4));
      debugPrint('📡 SupabaseAuthRepository: got ${response.length} users for role=$role');

      final users = (response as List)
          .map((row) => UserModel.fromSupabaseProfile(row as Map<String, dynamic>, email: ''))
          .toList();

      UserDirectoryHelper.registerUsers(users);
      for (final u in users) {
        _persistUserLocally(u);
      }
      return users;
    } catch (e) {
      debugPrint('❌ SupabaseAuthRepository getUsersByRole error: $e');
      return getLocalUsersByRole(role, speciality: speciality);
    }
  }

  UserModel? _getLocalUserProfile(String userId) {
    try {
      if (Hive.isBoxOpen(HiveBoxes.usersBox)) {
        final box = Hive.box<UserModel>(HiveBoxes.usersBox);
        return box.get(userId);
      }
    } catch (e) {
      debugPrint('⚠️ SupabaseAuthRepository: Hive read error: $e');
    }
    return null;
  }

  void _persistUserLocally(UserModel user) {
    try {
      if (Hive.isBoxOpen(HiveBoxes.usersBox)) {
        final box = Hive.box<UserModel>(HiveBoxes.usersBox);
        box.put(user.id, user);
      }
    } catch (e) {
      debugPrint('⚠️ SupabaseAuthRepository: Hive write error: $e');
    }
  }

  @override
  List<UserModel> getLocalUsersByRole(String role, {String? speciality}) {
    final isTechRole = role.toUpperCase() == 'TECHNICIAN' ||
        role.toUpperCase() == 'MAINTENANCE_TECH';
    try {
      if (Hive.isBoxOpen(HiveBoxes.usersBox)) {
        final box = Hive.box<UserModel>(HiveBoxes.usersBox);
        final local = box.values.where((user) {
          final matchRole = isTechRole
              ? (user.role == UserRole.maintenanceTech)
              : (user.role.name.toUpperCase() == role.toUpperCase());
          if (!matchRole) return false;
          if (speciality != null && speciality.isNotEmpty && user.speciality != null) {
            final userSpec = user.speciality!.toLowerCase();
            final targetSpec = speciality.toLowerCase();
            return userSpec.contains(targetSpec) ||
                userSpec.contains('all') ||
                userSpec.contains('both') ||
                targetSpec == 'all';
          }
          return true;
        }).toList();

        if (local.isNotEmpty) {
          UserDirectoryHelper.registerUsers(local);
          return local;
        }
      }
    } catch (e) {
      debugPrint('⚠️ SupabaseAuthRepository: _getLocalUsersByRole error: $e');
    }

    // Made-up technicians are for working on the app, never for a real phone.
    if (isTechRole && !kReleaseMode) {
      final seedTechs = MockUsers.getTechnicians(speciality: speciality);
      UserDirectoryHelper.registerUsers(seedTechs);
      return seedTechs;
    }
    return [];
  }
}

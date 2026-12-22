/// Thrown when the user provides invalid email or password.
class InvalidCredentialsException implements Exception {
  final String message;

  const InvalidCredentialsException([
    this.message = 'بيانات الدخول غير صحيحة',
  ]);

  @override
  String toString() => 'InvalidCredentialsException: $message';
}

/// Thrown when the account is locked after too many wrong passwords.
class AccountLockedException implements Exception {
  /// How long until it opens by itself.
  final int minutes;

  /// How many wrong passwords in a row lock it.
  final int tries;

  const AccountLockedException({required this.minutes, required this.tries});

  /// The sign-in service answers "LOGIN_LOCKED:<minutes>:<tries> ..." for a locked account.
  static AccountLockedException? parse(String message) {
    final hit = RegExp(r'^LOGIN_LOCKED:(\d+):(\d+)').firstMatch(message);
    return hit == null
        ? null
        : AccountLockedException(minutes: int.parse(hit.group(1)!), tries: int.parse(hit.group(2)!));
  }

  String get message => 'الحساب مقفول. هيفتح لوحده بعد $minutes دقيقة.';

  @override
  String toString() => 'AccountLockedException($minutes min)';
}

/// Thrown when there is no internet connection or the server is unreachable.
class NetworkException implements Exception {
  final String message;

  const NetworkException([
    this.message = 'لا يوجد اتصال بالإنترنت',
  ]);

  @override
  String toString() => 'NetworkException: $message';
}

/// Thrown when a user is authenticated but has no profile row in
/// `public.user_profiles`.
class ProfileNotFoundException implements Exception {
  final String userId;
  final String message;

  const ProfileNotFoundException({
    required this.userId,
    this.message = 'لم يتم العثور على الملف الشخصي',
  });

  @override
  String toString() => 'ProfileNotFoundException($userId): $message';
}

/// The sign-in message in the language of the phone. Messages are made in
/// Arabic where the error happens; this knows each of them.
String loginErrorText(String message, bool isArabic) {
  for (final (part, ar, en) in const [
    ('لو اتكررت كذا مرة', null, 'Wrong code or password. After several tries the account locks.'),
    ('بيانات الدخول غير صحيحة', 'كود الموظف أو كلمة السر غلط', 'Wrong code or password'),
    ('banned', 'الحساب ده موقوف. كلّم مدير النظام', 'This account is stopped. Contact the admin'),
    ('SQL', 'الحساب مش شغال دلوقتي. كلّم مدير النظام', 'This account is not working. Contact the admin'),
    ('لم يتم تأكيده', 'الحساب لسه متفعلش. كلّم مدير النظام', 'This account is not active yet. Contact the admin'),
    ('عدد المحاولات', 'جربت كتير. استنى دقيقة وجرّب تاني', 'Too many tries. Wait a minute and try again'),
    ('لا يوجد اتصال', 'مفيش اتصال بالنت', 'No connection'),
    ('الملف الشخصي', 'الحساب ده ملوش بيانات. كلّم مدير النظام', 'This account has no profile. Contact the admin'),
    ('جهاز آخر', null, 'Signed in on another device, or the session ended. Sign in again.'),
    ('انتهت الجلسة', null, 'The session ended. Sign in again.'),
    ('عدم الاستخدام', null, 'You were signed out because the app was not used. Sign in again.'),
  ]) {
    if (message.contains(part)) return isArabic ? ar ?? message : en;
  }
  if (message.startsWith('خطأ غير متوقع')) {
    return isArabic ? 'حصلت مشكلة. جرّب تاني.' : 'Something went wrong. Try again.';
  }
  return message;
}

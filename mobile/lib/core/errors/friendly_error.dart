import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

/// What a person can do about [error], in plain words.
String friendlyError(Object error, bool isArabic) {
  String tx(String ar, String en) => isArabic ? ar : en;
  if (error is SocketException || '$error'.contains('SocketException') || '$error'.contains('TimeoutException')) {
    return tx('مفيش اتصال بالسيرفر. جرّب تاني.', 'No connection to the server. Try again.');
  }
  final text = error is PostgrestException ? '${error.message}, code: ${error.code}' : '$error';
  final rule = friendlyRule(text, isArabic);
  if (rule != null) return rule;
  for (final (pattern, ar, en) in [
    ('note_required', 'اكتب ملاحظة الأول', 'Write a note first'),
    ('route_required', 'اختار جوه ولا بره', 'Choose inside or outside'),
    ('department_required', 'اختار القسم', 'Choose a department'),
    ('not served by your workshop', 'القسم ده مش تبع ورشتك', 'Your workshop does not serve this department'),
    ('future_present', 'مينفعش تسجل حضور ليوم لسه مجاش', 'That day has not come yet'),
    ('first_step', 'دي أول خطوة', 'This is the first step'),
    ('has moved on', 'حد غيّر الطلب قبلك. جرّب تاني', 'Someone changed it before you. Try again'),
    ('FORBIDDEN', 'الصلاحية بتاعتك متسمحش بكده', 'You do not have permission for this'),
    ('42501', 'الصلاحية بتاعتك متسمحش بكده', 'You do not have permission for this'),
  ]) {
    if (text.contains(pattern)) return tx(ar, en);
  }
  return tx('حصلت مشكلة. جرّب تاني.', 'Something went wrong. Try again.');
}

/// The rule of the path that stopped [text], in plain words; null when it is something else.
String? friendlyRule(String text, bool isArabic) {
  String tx(String ar, String en) => isArabic ? ar : en;
  final named = RegExp(r'(FLOW_APPROVAL_REQUIRED|FIELD_REQUIRED|FIELD_INVALID): ([^,\n]+)').firstMatch(text);
  if (named != null) {
    final name = named.group(2)!.trim();
    return switch (named.group(1)) {
      'FLOW_APPROVAL_REQUIRED' => tx('لازم الأول: $name', 'First needed: $name'),
      'FIELD_REQUIRED' => tx('كمّل: $name', 'Fill in: $name'),
      _ => tx('راجع: $name', 'Check: $name'),
    };
  }
  if (!text.contains('FLOW: ')) return null;
  for (final (pattern, ar, en) in [
    ('photo_required', 'لازم صورة قبل ما تقفل التصليح', 'Add a photo before finishing the repair'),
    ('test_run_required', 'لازم الإنتاج يأكد تجربة التشغيل الأول', 'Production must confirm the test run first'),
    ('pending_parts_off', 'خطوة انتظار قطع الغيار مقفولة', 'Waiting for parts is switched off'),
  ]) {
    if (text.contains(pattern)) return tx(ar, en);
  }
  return null;
}

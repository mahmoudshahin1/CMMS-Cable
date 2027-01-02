import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../chronology/shift_clock.dart';

/// What a person can do about [error], in plain words.
String friendlyError(Object error, bool isArabic) {
  String tx(String ar, String en) => isArabic ? ar : en;
  if (error is SocketException || '$error'.contains('SocketException') || '$error'.contains('TimeoutException')) {
    return tx('مفيش اتصال بالسيرفر. جرّب تاني.', 'No connection to the server. Try again.');
  }
  final text = error is PostgrestException ? '${error.message}, code: ${error.code}' : '$error';
  final rule = friendlyRule(text, isArabic);
  if (rule != null) return rule;
  final room = int.tryParse(RegExp(r'shift_full (\d+)').firstMatch(text)?.group(1) ?? '') ?? 0;
  if (room > 0) {
    return tx('الوردية دي فاضل فيها ${lengthText(room, true)} ورا بعض بس. راجع المدة، أو اختار الوردية اللي قبلها لو كان فيها، أو قسمها على توقفين',
        'This shift has only ${lengthText(room, false)} in a row left. Check the length, choose the shift before if it was then, or log it as two stops');
  }
  for (final (pattern, ar, en) in [
    ('shift_full', 'مفيش وقت فاضي في الوردية دي. لو التوقف كان في الوردية اللي قبلها، اختارها', 'No time is left in this shift. If the stop was in the shift before, choose that one'),
    ('shift_not_started', 'الوردية دي لسه مبدأتش', 'This shift has not started yet'),
    ('VALIDATION: shift_day', 'راجع اليوم', 'Check the day'),
    ('VALIDATION: minutes', 'اكتب المدة', 'Type how long it took'),
    ('end time is in the future', 'النهاية لسه مجاتش', 'The end is still to come'),
    ('outside your departments', 'الماكينة دي مش في القسم بتاعك', 'This machine is not in your department'),
    ('TOO_MANY', 'بعت رسايل كتير. استنى ساعة أو ابعت إيميل', 'Too many messages. Wait an hour or send an e-mail'),
    ('VALIDATION: phone', 'رقم الموبايل مش مظبوط', 'The phone number is not valid'),
    ('contact_name', 'اكتب اسمك', 'Type your name'),
    ('contact_message', 'اكتب طلبك', 'Type your request'),
    ('pm_date', 'اختار يوم من النهارده وطالع', 'Choose today or later'),
    ('already_answered', 'حد رد قبلك على دي', 'Somebody has answered this already'),
    ('this step is not yours', 'الخطوة دي مش عليك', 'This step is not yours'),
    ('reason_required', 'اكتب السبب', 'Write a reason'),
    ('VALIDATION: reason', 'اختار السبب أو اكتبه', 'Choose the cause or write it'),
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
  final stock = RegExp(r'STOCK_NOT_ENOUGH: ([\d.]+)').firstMatch(text)?.group(1);
  if (stock != null) return tx('الموجود في المخزن $stock بس', 'Only $stock in the store');
  for (final (pattern, ar, en) in [
    ('incomplete_specialty_tracks', 'فيه شغل لسه مع فني تاني. لازم يخلص الأول', 'Another technician has not finished their part yet'),
    ('reviewer_must_differ', 'اللي صلّح مينفعش يقفل البلاغ بنفسه', 'Whoever did the repair cannot close it'),
    ('department_mismatch', 'الماكينة دي مش في القسم بتاعك', 'This machine is not in your department'),
    ('return_quantity', 'الكمية أكتر من اللي اتصرف', 'That is more than what was taken'),
    ('part_not_found', 'القطعة دي مش موجودة على السيرفر', 'This part is not on the server'),
    ('step_too_early', 'لسه دور الخطوة دي مجاش', 'It is too early for this step'),
    ('assignee_not_active', 'حساب الفني ده مقفول', 'This technician\'s account is switched off'),
  ]) {
    if (text.contains(pattern)) return tx(ar, en);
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

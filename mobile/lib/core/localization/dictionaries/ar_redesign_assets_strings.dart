const Map<String, String> arRedesignAssetsStrings = {
  // Concept C redesign strings (assets).

  // Machine status (shared pills / cards)
  'c_status_running': 'يعمل',
  'c_status_idle': 'خامل',
  'c_status_stopped': 'متوقف',
  'c_status_repair': 'قيد الإصلاح',
  'c_status_offline': 'غير متصل',

  // Plant floor
  'pf_title': 'أرضية المصنع',
  'pf_stat_running': 'تعمل',
  'pf_stat_idle': 'خامل',
  'pf_stat_stopped': 'متوقف',
  'pf_stat_repair': 'إصلاح',
  'pf_all': 'الكل',
  'pf_quick_report': 'بلاغ عطل سريع',
  'pf_report_issue': 'بلاغ عطل',
  'pf_view_downtime': 'عرض التوقف',

  // Analytics

  // QR scanner
  'qs_title': 'مسح الماكينة',
  'qs_manual_hint': 'إدخال يدوي للكود...',
  'qs_last_scanned': 'آخر مسح',
  'qs_no_scan_yet': 'لم يتم مسح أي ماكينة بعد',
  'qs_report_breakdown': 'بلاغ عطل',
  'qs_maint_log': 'سجل الصيانة',
  'qs_maint_today': 'آخر صيانة اليوم',
  'qs_maint_ago': 'آخر صيانة قبل {n} يوم',

  // Downtime report sheet
  'ds_title': 'تسجيل توقف',
  'ds_starts_now': 'يبدأ الآن',
  'ds_category': 'فئة التوقف',
  'ds_quick_reasons': 'أسباب سريعة',
  'ds_desc_hint': 'وصف السبب (اختياري)...',
  'ds_urgent': 'طلب صيانة فوري',
  'ds_detailed_wo': 'طلب إصلاح مفصّل',
  'ds_confirm': 'تأكيد التوقف',
  'ds_r_wire_break': 'قطع سلك',
  'ds_r_temp_high': 'حرارة الرأس عالية',
  'ds_r_overload': 'حمل زائد على الموتور',
  'ds_r_material': 'نقص خامة',
  'ds_r_pressure': 'هبوط ضغط',
  'ds_r_belt_slip': 'انزلاق سير',
  'ds_r_voltage': 'هبوط جهد الكهرباء',

  // Scanned machine sheet
  'sm_speed': 'السرعة الحالية',
  'sm_speed_value': '{val} م/د',
  'sm_last_maint': 'آخر صيانة',
  'sm_open_orders': 'أوامر مفتوحة',
  'sm_days': '{n} يوم',
  'sm_today': 'اليوم',
  'sm_log_downtime': 'تسجيل توقف',
  'sm_update_production': 'تحديث السرعة والإنتاج',

  // Production / speed update form
  'pu_title': 'تحديث السرعة والإنتاج',
  'pu_speed': 'السرعة الحالية (م/د)',
  'pu_meters': 'الأمتار المنتجة منذ آخر تسجيل',
  'pu_notes_hint': 'ملاحظات (اختياري)...',
  'pu_invalid': 'أدخل سرعة صحيحة وأمتارًا غير سالبة',
  'pu_saved_snack': 'تم تسجيل السرعة والإنتاج',
  'pu_failed_snack': 'تعذر حفظ القراءة',
  'pu_local_note':
      'تُحفظ القراءة على هذا الجهاز.',
  'pu_save': 'حفظ القراءة',
};

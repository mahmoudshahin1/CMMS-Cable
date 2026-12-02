const Map<String, String> arRedesignAssetsStrings = {
  // Concept C redesign strings (assets).

  // Machine status (shared pills / cards)
  'c_status_running': 'يعمل',
  'c_status_idle': 'خامل',
  'c_status_stopped': 'متوقف',
  'c_status_repair': 'تحت الإصلاح',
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
  'an_title': 'تحليلات OEE',
  'an_overall_oee': 'OEE الإجمالي',
  'an_basis_actual': 'الأداء مبني على السرعة الفعلية المسجلة',
  'an_basis_mixed':
      'الأداء: {actual} من {total} ماكينة بسرعة فعلية، والباقي بالسرعة التصميمية',
  'an_basis_design': 'الأداء مبني على السرعة التصميمية (لا توجد قراءات فعلية)',
  'an_performance_note_design':
      'الأداء تقديري حسب السرعة التصميمية، سجّل السرعة الفعلية من شاشة مسح الماكينة',
  'an_performance_note_actual': 'الأداء محسوب من السرعة الفعلية المسجلة',
  'an_min_short': '{val} د',
  'an_hour_short': '{val} س',
  'an_scrap': 'الهالك',
  'an_scrap_est': 'الهالك (تقديري)',
  'an_reliability_baseline':
      'لا توجد أوامر عمل مكتملة كافية، قيم MTTR / MTBF تقديرية',
  'an_downtime_reasons': 'أسباب التوقف',
  'an_downtime_baseline': 'لا توجد سجلات توقف، الأرقام المعروضة تقديرية',
  'an_dept_compare': 'مقارنة الأقسام',
  'an_production_summary': 'ملخص الإنتاج',
  'an_prod_output': 'الإنتاج',
  'an_total_downtime': 'إجمالي التوقف',
  'an_scrap_rate': 'الهالك',
  'an_parts_cost': 'قطع الغيار',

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
      'تُحفظ القراءة على هذا الجهاز وتُستخدم في حساب الأداء وOEE.',
  'pu_save': 'حفظ القراءة',
};

const Map<String, String> arRedesignWoStrings = {
  // Concept C redesign strings (wo).

  // Status labels (short)
  'cwo_st_open': 'جديد',
  'cwo_st_assigned': 'مسند',
  'cwo_st_inProgress': 'قيد الإصلاح',
  'cwo_st_pendingParts': 'بانتظار قطع',
  'cwo_st_completed': 'مكتمل',
  'cwo_st_verified': 'تم الاختبار',
  'cwo_st_verifiedClosed': 'مغلق',

  // Priority labels (short)
  'cwo_pr_low': 'منخفضة',
  'cwo_pr_medium': 'متوسطة',
  'cwo_pr_high': 'عالية',
  'cwo_pr_critical': 'حرجة',

  // Age
  'cwo_age_now': 'الآن',
  'cwo_age_min': 'منذ {n} د',
  'cwo_age_hour': 'منذ {n} س',
  'cwo_age_day': 'منذ {n} يوم',

  // List screen
  'cwo_stat_new': 'جديد',
  'cwo_stat_done': 'مكتمل',
  'cwo_machine_fallback': 'الماكينة: {id}',
  'cwo_open_forms': 'النماذج المفتوحة',

  // Detail screen
  'cwo_priority_pill': 'أولوية {p}',
  'cwo_downtime': 'التوقف',
  'cwo_repair_timer': 'عداد الإصلاح',
  'cwo_spare_parts_short': 'قطع الغيار',
  'cwo_step_report': 'بلاغ',
  'cwo_step_triage': 'إسناد',
  'cwo_step_repair': 'إصلاح',
  'cwo_step_fixed': 'تم الإصلاح',
  'cwo_step_test': 'اختبار',
  'cwo_step_closed': 'مغلق',
  'cwo_step_parts': 'قطع غيار',
  'cwo_swipe_complete': 'اسحب لإنهاء الإصلاح الميداني',
  'cwo_swipe_done': 'تم!',
  'cwo_snack_repair_done':
      'تم إنهاء الإصلاح الميداني! الأمر في انتظار تجربة التشغيل من المشغّل.',

  // Repair documentation
  'cwo_repair_doc': 'توثيق الإصلاح',
  'cwo_root_cause': 'السبب الجذري',
  'cwo_actions_taken': 'الإجراءات المتخذة',
  'cwo_spare_parts': 'قطع الغيار المستهلكة',
  'cwo_no_parts': 'لم تُسجّل قطع غيار لهذا الأمر.',
  'cwo_part_name_hint': 'اسم القطعة (مثال: رولمان بلي)',
  'cwo_qty_hint': 'الكمية',
  'cwo_steps_title': 'خطوات الإصلاح المنظمة',
  'cwo_steps_unit': 'خطوات',
  'cwo_no_steps': 'لا توجد خطوات إصلاح مسجلة لهذا الأمر.',
  'cwo_step_action_hint': 'الإجراء (مثال: استبدال فرش الكربون)',
  'cwo_step_part_hint': 'اسم القطعة (اختياري)',
  'cwo_part_prefix': 'القطعة:',
  'cwo_add': 'إضافة',
  'cwo_voice_fault_label': 'ملاحظة صوتية عن العطل (المشغّل)',
  'cwo_voice_repair_label': 'ملاحظة صوتية للإصلاح (الفني)',
  'cwo_voice_fault_optional': 'ملاحظة صوتية عن العطل (اختياري)',
  'cwo_voice_record': 'اضغط لتسجيل ملاحظة صوتية',

  // Handshake action card
  'cwo_handshake_title': 'مسار الصيانة (5 خطوات)',
  'cwo_hs_assign_prompt':
      'مطلوب منك: فرز العطل وإسناده إلى فني كهرباء أو ميكانيكا.',
  'cwo_hs_assign_btn': 'إسناد فني',
  'cwo_hs_start_prompt':
      'مطلوب منك: قبول التذكرة والبدء في الفحص والإصلاح الميداني.',
  'cwo_hs_start_btn': 'بدء الإصلاح',
  'cwo_hs_starting': 'جاري بدء الإصلاح...',
  'cwo_hs_rejected_title': 'تم رفض تجربة التشغيل — ملاحظات الإنتاج',
  'cwo_hs_complete_prompt':
      'مطلوب منك: سجّل قطع الغيار المستبدلة والسبب الجذري ثم أنهِ الإصلاح الميداني.',
  'cwo_hs_complete_btn': 'إنهاء الإصلاح الميداني',
  'cwo_hs_completing': 'جاري الإنهاء...',
  'cwo_hs_test_prompt':
      'مطلوب منك: إجراء تجربة تشغيل بخامة فعلية على الخط وتأكيد حالة الماكينة.',
  'cwo_hs_outcome_fixed': 'تم الإصلاح',
  'cwo_hs_outcome_followup': 'متابعة',
  'cwo_hs_outcome_notfixed': 'لم يُصلح',
  'cwo_hs_notes_label': 'ملاحظات الإنتاج / سبب الرفض *',
  'cwo_hs_notes_hint_followup': 'صِف ما لا يزال يحتاج إلى معالجة...',
  'cwo_hs_notes_hint_notfixed': 'اذكر سبب فشل الإصلاح...',
  'cwo_hs_notes_required': 'ملاحظات الرفض مطلوبة لهذه النتيجة.',
  'cwo_hs_submitting': 'جاري الإرسال...',
  'cwo_hs_btn_fixed': 'تأكيد تجربة التشغيل',
  'cwo_hs_btn_followup': 'تحتاج متابعة',
  'cwo_hs_btn_notfixed': 'رفض: لم يُصلح',
  'cwo_hs_close_prompt':
      'مطلوب منك: مراجعة زمن الإصلاح وقطع الغيار المستهلكة ثم إغلاق التذكرة رسمياً.',
  'cwo_hs_close_btn': 'اعتماد وإغلاق الأمر',
  'cwo_hs_closing': 'جاري الإغلاق...',
  'cwo_wait_open': 'اكتملت الخطوة 1. بانتظار مشرف الصيانة لإسناد فني.',
  'cwo_wait_assigned':
      'اكتملت الخطوة 2. بانتظار الفني المسند لقبول التذكرة وبدء الإصلاح.',
  'cwo_wait_inProgress': 'الخطوة 3 جارية. الفني يقوم بالفحص والإصلاح الميداني.',
  'cwo_wait_pendingParts': 'بانتظار وصول قطع الغيار قبل متابعة الإصلاح.',
  'cwo_wait_completed':
      'اكتملت الخطوة 3. بانتظار مشغّل الخط لإجراء تجربة التشغيل وتأكيد جاهزية الماكينة.',
  'cwo_wait_verified':
      'اكتملت الخطوة 4. بانتظار المشرف لمراجعة زمن التوقف وإغلاق الأمر.',
  'cwo_wait_closed': 'الأمر مغلق.',
  'cwo_closed_complete':
      'اكتمل مسار التذكرة: تم اعتماد التسليم وعادت الماكينة للعمل وأُغلق الأمر.',

  // Create request
  'cwo_which_machine': 'أي ماكينة؟',
  'cwo_type_priority_title': 'نوع الطلب وأولويته',
  'cwo_quick_presets': 'أعطال شائعة جاهزة',
  'cwo_details_title': 'التفاصيل',
  'cwo_add_description': '+ وصف',
  'cwo_step_progress': 'خطوة {n} من {total}',
  'cwo_qf_wire_break': 'قطع سلك في الكابستان',
  'cwo_qf_motor_overload': 'حمل زائد على المحرك',
  'cwo_qf_belt_slip': 'انزلاق سير الجر',
  'cwo_qf_heater_high': 'ارتفاع حرارة سخان المنطقة 3',
  'cwo_qf_spark_arc': 'قوس كهربي في جهاز اختبار الشرر',
  'cwo_qf_pressure_drop': 'انخفاض ضغط رأس البثق',
  'cwo_qf_dancer_limit': 'وصول ذراع الشد للحد الأقصى',
  'cwo_qf_traverse_jam': 'انحشار ميكانيزم التوزيع',
  'cwo_qf_pump_trip': 'فصل طلمبة مياه حوض التبريد',

  // Technician inbox
  'cwo_good_morning': 'صباح الخير يا {name}',
  'cwo_good_evening': 'مساء الخير يا {name}',
  'cwo_greeting_sub': 'إليك ملخص مهامك لهذه الوردية',
  'cwo_stat_new_tasks': 'جديدة',
  'cwo_stat_in_progress': 'قيد التنفيذ',
  'cwo_stat_completed': 'مكتملة',
  'cwo_accept_task': 'قبول المهمة',

  // Assign technician sheet
  'cwo_assign_title': 'إسناد الأمر {no}',
  'cwo_assign_sub': '{title} · أولوية {p}',
  'cwo_dept_all': 'الكل',
  'cwo_spec_electrical': 'كهرباء',
  'cwo_spec_mechanical': 'ميكانيكا',
  'cwo_tech_available': 'متاح الآن',
  'cwo_tech_active_tasks': '{n} مهام نشطة',
  'cwo_assign_notify': 'إسناد وإشعار الفني',
  'cwo_assign_snack': 'تم إسناد الأمر إلى {name}',
  'cwo_no_techs': 'لا يوجد فنيون متاحون',
  'cwo_show_all_techs': 'عرض جميع الفنيين',
  'notif_inbox_title': 'صندوق المهام',
  'notif_new_title': 'مهام جديدة لك',
  'notif_active_title': 'إصلاحات جارية',
  'notif_done_title': 'تم إصلاحها مؤخرًا',
  'notif_accept_start': 'قبول وبدء',
  'notif_load_error': 'تعذر تحميل مهامك',
  'notif_empty_title': 'لا توجد مهام مسندة لك الآن',
  'notif_empty_sub': 'ستظهر هنا أوامر الشغل فور إسنادها إليك',
};

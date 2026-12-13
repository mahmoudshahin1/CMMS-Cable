import 'package:flutter/material.dart';

/// Metadata for the 6 canonical breakdown failure categories.
class FailureCategoryMeta {
  final String code;
  final String labelAr;
  final String labelEn;
  final IconData icon;

  const FailureCategoryMeta({
    required this.code,
    required this.labelAr,
    required this.labelEn,
    required this.icon,
  });

  String label(bool isArabic) => isArabic ? labelAr : labelEn;
}

const List<FailureCategoryMeta> kFailureCategories = [
  FailureCategoryMeta(
    code: 'mechanical',
    labelAr: 'ميكانيكي',
    labelEn: 'Mechanical',
    icon: Icons.settings_rounded,
  ),
  FailureCategoryMeta(
    code: 'electrical',
    labelAr: 'كهربائي',
    labelEn: 'Electrical',
    icon: Icons.bolt_rounded,
  ),
  FailureCategoryMeta(
    code: 'hydraulic',
    labelAr: 'هيدروليك',
    labelEn: 'Hydraulic',
    icon: Icons.water_drop_rounded,
  ),
  FailureCategoryMeta(
    code: 'pneumatic',
    labelAr: 'نيوماتيك',
    labelEn: 'Pneumatic',
    icon: Icons.air_rounded,
  ),
  FailureCategoryMeta(
    code: 'process',
    labelAr: 'تشغيل / عملية',
    labelEn: 'Process',
    icon: Icons.precision_manufacturing_rounded,
  ),
  FailureCategoryMeta(
    code: 'other',
    labelAr: 'أخرى',
    labelEn: 'Other',
    icon: Icons.more_horiz_rounded,
  ),
];

  FailureCategoryMeta? failureCategoryByCode(String code) {
  for (final c in kFailureCategories) {
    if (c.code == code) return c;
  }
  return null;
}

/// Exact 3-option Breakdown Type for Milestone D parity.
class BreakdownTypeOption {
  final String code;
  final String labelAr;
  final String labelEn;
  final List<String> categories;

  const BreakdownTypeOption({
    required this.code,
    required this.labelAr,
    required this.labelEn,
    required this.categories,
  });

  String label(bool isArabic) => isArabic ? labelAr : labelEn;
}

const List<BreakdownTypeOption> kBreakdownTypes = [
  BreakdownTypeOption(
    code: 'mechanical',
    labelAr: 'ميكانيكي',
    labelEn: 'Mechanical',
    categories: ['mechanical'],
  ),
  BreakdownTypeOption(
    code: 'electrical',
    labelAr: 'كهربائي',
    labelEn: 'Electrical',
    categories: ['electrical'],
  ),
  BreakdownTypeOption(
    code: 'mechanical_electrical',
    labelAr: 'ميكانيكي وكهربائي',
    labelEn: 'Mechanical and Electrical',
    categories: ['mechanical', 'electrical'],
  ),
];

List<String> breakdownTypeToCategories(String? breakdownType) {
  for (final opt in kBreakdownTypes) {
    if (opt.code == breakdownType) return opt.categories;
  }
  return const [];
}

String? breakdownTypeFromCategories(List<String> categories) {
  final hasMech = categories.contains('mechanical');
  final hasElec = categories.contains('electrical');
  if (hasMech && hasElec) return 'mechanical_electrical';
  if (hasElec) return 'electrical';
  if (hasMech) return 'mechanical';
  return null;
}

/// Validates failure categories selection.
/// Production-side users creating a breakdown must pick at least one category.
String? validateFailureCategories({
  required List<String> categories,
  required bool required,
  required bool isArabic,
}) {
  if (required && categories.isEmpty) {
    return isArabic
        ? 'اختر نوع عطل واحد على الأقل'
        : 'Select at least one failure category';
  }
  return null;
}

class QuickPickPhrase {
  final String ar;
  final String en;
  const QuickPickPhrase(this.ar, this.en);
  String label(bool isArabic) => isArabic ? ar : en;
}

const Map<String, List<QuickPickPhrase>> kRootCauseQuickPicks = {
  'mechanical': [
    QuickPickPhrase('تلف رولمان بلي', 'Bearing failure'),
    QuickPickPhrase('تآكل أو ارتخاء سير', 'Belt worn or loose'),
    QuickPickPhrase('عدم استقامة أو اهتزاز', 'Misalignment or vibration'),
  ],
  'electrical': [
    QuickPickPhrase('أوفرلود أو فصل قاطع', 'Overload / breaker tripped'),
    QuickPickPhrase('عطل حساس أو نهاية شوط', 'Sensor / limit switch fault'),
    QuickPickPhrase('تلف كابل أو توصيلة', 'Loose or damaged wiring'),
  ],
  'hydraulic': [
    QuickPickPhrase('تسريب زيت هيدروليك', 'Hydraulic oil leak'),
    QuickPickPhrase('انخفاض ضغط الطلمبة', 'Low pump pressure'),
  ],
  'pneumatic': [
    QuickPickPhrase('تسريب هواء أو خرطوم', 'Air leak / damaged hose'),
    QuickPickPhrase('انخفاض ضغط الهواء', 'Low air pressure'),
  ],
  'process': [
    QuickPickPhrase('قطع سلك أثناء التشغيل', 'Wire break during run'),
    QuickPickPhrase('انحراف درجة الحرارة', 'Temperature out of range'),
  ],
  'other': [
    QuickPickPhrase('تآكل طبيعي بالتشغيل', 'Normal wear and tear'),
    QuickPickPhrase('عطل طارئ بالماكينة', 'Unexpected machine fault'),
  ],
};

const Map<String, List<QuickPickPhrase>> kActionsTakenQuickPicks = {
  'mechanical': [
    QuickPickPhrase('تغيير رولمان البلي', 'Replaced bearing'),
    QuickPickPhrase('شد أو تغيير السير', 'Tensioned / replaced belt'),
    QuickPickPhrase('ضبط الاستقامة والتشحيم', 'Aligned and lubricated'),
  ],
  'electrical': [
    QuickPickPhrase('إعادة ضبط الأوفرلود وفحص الأمبير', 'Reset overload & checked current'),
    QuickPickPhrase('تغيير الحساس ومعايرته', 'Replaced & calibrated sensor'),
    QuickPickPhrase('إصلاح التوصيلات الكهربائية', 'Repaired electrical connections'),
  ],
  'hydraulic': [
    QuickPickPhrase('تغيير أويل سيل / خرطوم', 'Replaced seal / hose'),
    QuickPickPhrase('تزويد زيت وضبط الضغط', 'Topped up oil & set pressure'),
  ],
  'pneumatic': [
    QuickPickPhrase('تغيير وصلة / خرطوم الهواء', 'Replaced air fitting / hose'),
    QuickPickPhrase('ضبط منظم ضغط الهواء', 'Adjusted air regulator'),
  ],
  'process': [
    QuickPickPhrase('إعادة لضم السلك وضبط الشد', 'Re-strung wire & set tension'),
    QuickPickPhrase('ضبط السخانات ومراقبة الحرارة', 'Adjusted heaters & temperature'),
  ],
  'other': [
    QuickPickPhrase('تنظيف وفحص وتشغيل تجريبي', 'Cleaned, inspected & test-ran'),
    QuickPickPhrase('إصلاح واستبدال الجزء التالف', 'Repaired & replaced faulty part'),
  ],
};

List<String> quickPicksForCategories(
  Map<String, List<QuickPickPhrase>> source,
  List<String> categories,
  bool isArabic,
) {
  final keys = categories.isNotEmpty
      ? categories
      : const ['mechanical', 'electrical', 'process'];
  final seen = <String>{};
  final result = <String>[];
  for (final k in keys) {
    final list = source[k];
    if (list == null) continue;
    for (final p in list) {
      final text = p.label(isArabic);
      if (seen.add(text)) result.add(text);
    }
  }
  return result;
}

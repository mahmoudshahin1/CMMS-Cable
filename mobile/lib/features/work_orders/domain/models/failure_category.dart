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

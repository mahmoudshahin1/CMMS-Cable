import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../features/assets/domain/enums/department_type.dart';
import '../database/hive_boxes.dart';

/// Dynamic factory department entry synced from `public.factory_departments`.
class FactoryDepartment {
  final String code;
  final String nameAr;
  final String nameEn;
  final String factoryCode;

  const FactoryDepartment({
    required this.code,
    required this.nameAr,
    required this.nameEn,
    this.factoryCode = 'power',
  });

  String localizedName(bool isArabic) {
    if (isArabic) {
      return nameAr.trim().isNotEmpty
          ? nameAr.trim()
          : (nameEn.trim().isNotEmpty ? nameEn.trim() : code);
    }
    return nameEn.trim().isNotEmpty
        ? nameEn.trim()
        : (nameAr.trim().isNotEmpty ? nameAr.trim() : code);
  }

  Map<String, dynamic> toMap() => {
        'code': code,
        'name_ar': nameAr,
        'name_en': nameEn,
        'factory_code': factoryCode,
      };

  factory FactoryDepartment.fromMap(Map<dynamic, dynamic> map) {
    final code = (map['code']?.toString() ?? '').trim();
    final rawFactory = (map['factory_code']?.toString() ?? '').trim().toLowerCase();
    return FactoryDepartment(
      code: code,
      nameAr: (map['name_ar']?.toString() ?? '').trim(),
      nameEn: (map['name_en']?.toString() ?? '').trim(),
      factoryCode: rawFactory.isNotEmpty
          ? rawFactory
          : ((code.toLowerCase().startsWith('tel_') ||
                  code.toLowerCase().startsWith('telecom_'))
              ? 'telecom'
              : 'power'),
    );
  }
}

/// Offline-first catalog for `public.factory_departments` backed by Hive.
///
/// Falls back to [DepartmentType] labels only when the Hive box is closed,
/// empty, or missing a department code.
class DepartmentCatalog {
  DepartmentCatalog._();

  static Box<dynamic>? _boxOrNull() {
    try {
      if (Hive.isBoxOpen(HiveBoxes.departmentsBox)) {
        return Hive.box(HiveBoxes.departmentsBox);
      }
    } catch (_) {}
    return null;
  }

  /// Listenable for live UI updates when departments are added, renamed, or deleted.
  static ValueListenable<Box<dynamic>>? listenable() {
    return _boxOrNull()?.listenable();
  }

  /// Returns all synced departments, or [DepartmentType.values] fallback if empty.
  static List<FactoryDepartment> getAll() {
    final box = _boxOrNull();
    if (box != null && box.isNotEmpty) {
      final list = <FactoryDepartment>[];
      for (final raw in box.values) {
        if (raw is Map) {
          final dept = FactoryDepartment.fromMap(raw);
          if (dept.code.isNotEmpty) list.add(dept);
        }
      }
      if (list.isNotEmpty) {
        list.sort((a, b) => a.code.compareTo(b.code));
        return list;
      }
    }
    return DepartmentType.values
        .map(
          (d) => FactoryDepartment(
            code: d.code,
            nameAr: d.displayNameAr,
            nameEn: d.displayName,
          ),
        )
        .toList();
  }

  /// Returns departments belonging to [factoryCode], or all if null / 'all'.
  static List<FactoryDepartment> getAllForFactory(String? factoryCode) {
    final all = getAll();
    final clean = (factoryCode ?? '').trim().toLowerCase();
    if (clean.isEmpty || clean == 'all') return all;
    return all.where((d) => d.factoryCode.toLowerCase() == clean).toList();
  }

  /// Resolves localized department label for [code], falling back to [DepartmentType].
  static String labelFor(String? code, {required bool isArabic}) {
    final trimmed = code?.trim() ?? '';
    if (trimmed.isEmpty) return '';
    final key = trimmed.toLowerCase();

    final box = _boxOrNull();
    if (box != null) {
      final raw = box.get(key);
      if (raw is Map) {
        final dept = FactoryDepartment.fromMap(raw);
        final label = dept.localizedName(isArabic);
        if (label.isNotEmpty) return label;
      }
    }

    final enumMatch = DepartmentTypeExtension.fromString(trimmed);
    if (enumMatch != null && enumMatch.code.toLowerCase() == key) {
      return enumMatch.localizedName(isArabic);
    }
    return trimmed;
  }

  /// Replaces cached departments with [rows] from Supabase full/delta pull.
  static Future<void> replaceAll(List<Map<String, dynamic>> rows) async {
    final box = _boxOrNull();
    if (box == null) return;

    final incomingKeys = <String>{};
    for (final row in rows) {
      final dept = FactoryDepartment.fromMap(row);
      if (dept.code.isEmpty) continue;
      final key = dept.code.toLowerCase();
      incomingKeys.add(key);
      await box.put(key, dept.toMap());
    }

    // Reconcile deleted departments when server returned a valid list.
    final staleKeys = box.keys
        .where((k) => k is String && !incomingKeys.contains(k))
        .toList();
    for (final key in staleKeys) {
      await box.delete(key);
    }
  }

  /// Upserts a single department row from Supabase Realtime INSERT/UPDATE.
  static Future<void> upsertRow(Map<String, dynamic> row) async {
    final box = _boxOrNull();
    if (box == null) return;
    final dept = FactoryDepartment.fromMap(row);
    if (dept.code.isEmpty) return;
    await box.put(dept.code.toLowerCase(), dept.toMap());
  }

  /// Removes a department from Hive on Supabase Realtime DELETE.
  static Future<void> deleteByCode(String code) async {
    final box = _boxOrNull();
    if (box == null) return;
    final key = code.trim().toLowerCase();
    if (key.isEmpty) return;
    await box.delete(key);
  }
}

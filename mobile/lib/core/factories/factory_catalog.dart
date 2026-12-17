import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../database/hive_boxes.dart';

/// Factory record synced from `public.factories`.
class FactoryModel {
  final String code;
  final String nameAr;
  final String nameEn;
  final bool isActive;
  final int sortOrder;

  const FactoryModel({
    required this.code,
    required this.nameAr,
    required this.nameEn,
    this.isActive = true,
    this.sortOrder = 0,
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
        'is_active': isActive,
        'sort_order': sortOrder,
      };

  factory FactoryModel.fromMap(Map<dynamic, dynamic> map) {
    return FactoryModel(
      code: (map['code']?.toString() ?? '').trim().toLowerCase(),
      nameAr: (map['name_ar']?.toString() ?? '').trim(),
      nameEn: (map['name_en']?.toString() ?? '').trim(),
      isActive: map['is_active'] != false,
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Offline-first catalog for `public.factories` backed by Hive.
class FactoryCatalog {
  FactoryCatalog._();

  static const List<FactoryModel> defaults = [
    FactoryModel(
      code: 'power',
      nameAr: 'مصنع كابلات القدرة',
      nameEn: 'Power Cable Factory',
      sortOrder: 1,
    ),
    FactoryModel(
      code: 'telecom',
      nameAr: 'مصنع كابلات الاتصالات',
      nameEn: 'Telecom Factory',
      sortOrder: 2,
    ),
  ];

  static Box<dynamic>? _boxOrNull() {
    try {
      if (Hive.isBoxOpen(HiveBoxes.factoriesBox)) {
        return Hive.box(HiveBoxes.factoriesBox);
      }
    } catch (_) {}
    return null;
  }

  static ValueListenable<Box<dynamic>>? listenable() =>
      _boxOrNull()?.listenable();

  static List<FactoryModel> getAll() {
    final box = _boxOrNull();
    if (box != null && box.isNotEmpty) {
      final list = <FactoryModel>[];
      for (final raw in box.values) {
        if (raw is Map) {
          final f = FactoryModel.fromMap(raw);
          if (f.code.isNotEmpty && f.isActive) list.add(f);
        }
      }
      if (list.isNotEmpty) {
        list.sort((a, b) {
          final cmp = a.sortOrder.compareTo(b.sortOrder);
          return cmp != 0 ? cmp : a.code.compareTo(b.code);
        });
        return list;
      }
    }
    return defaults;
  }

  static String labelFor(String? code, {required bool isArabic}) {
    final clean = (code ?? '').trim().toLowerCase();
    if (clean.isEmpty) return '';
    for (final f in getAll()) {
      if (f.code == clean) return f.localizedName(isArabic);
    }
    for (final f in defaults) {
      if (f.code == clean) return f.localizedName(isArabic);
    }
    return code!.trim();
  }

  static Future<void> replaceAll(List<Map<String, dynamic>> rows) async {
    final box = _boxOrNull();
    if (box == null) return;
    final incomingKeys = <String>{};
    for (final row in rows) {
      final f = FactoryModel.fromMap(row);
      if (f.code.isEmpty) continue;
      incomingKeys.add(f.code);
      await box.put(f.code, f.toMap());
    }
    final staleKeys = box.keys
        .where((k) => k is String && !incomingKeys.contains(k))
        .toList();
    for (final key in staleKeys) {
      await box.delete(key);
    }
  }

  static Future<void> upsertRow(Map<String, dynamic> row) async {
    final box = _boxOrNull();
    if (box == null) return;
    final f = FactoryModel.fromMap(row);
    if (f.code.isEmpty) return;
    await box.put(f.code, f.toMap());
  }

  static Future<void> deleteByCode(String code) async {
    final box = _boxOrNull();
    if (box == null) return;
    final clean = code.trim().toLowerCase();
    if (clean.isNotEmpty) await box.delete(clean);
  }
}

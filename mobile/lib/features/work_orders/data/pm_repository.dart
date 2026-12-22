import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/di/service_locator.dart';
import '../../../core/sync/outbox/outbox_local_data_source.dart';
import '../../../core/sync/outbox/outbox_sync_engine.dart';
import '../../../core/utils/digits.dart';
import 'datasources/work_order_outbox_factory.dart';

enum PmItemType { numeric, passFail }

class PmItem {
  final String id;
  final String templateId;
  final int position;
  final String labelAr;
  final String labelEn;
  final PmItemType itemType;
  final String? unit;
  final double? minValue;
  final double? maxValue;
  final bool isRequired;

  /// Taken off the plan later. Orders that already answered it still show it.
  final bool isArchived;

  const PmItem({
    required this.id,
    required this.templateId,
    required this.position,
    required this.labelAr,
    required this.labelEn,
    required this.itemType,
    this.unit,
    this.minValue,
    this.maxValue,
    this.isRequired = true,
    this.isArchived = false,
  });

  String label(bool isArabic) => isArabic ? labelAr : labelEn;

  factory PmItem.fromJson(Map<String, dynamic> json) {
    final rawType = (json['item_type'] ?? 'pass_fail').toString();
    return PmItem(
      id: (json['id'] ?? '').toString(),
      templateId: (json['template_id'] ?? '').toString(),
      position: (json['position'] as num?)?.toInt() ?? 0,
      labelAr: (json['label_ar'] ?? '').toString(),
      labelEn: (json['label_en'] ?? '').toString(),
      itemType: rawType == 'numeric' ? PmItemType.numeric : PmItemType.passFail,
      unit: json['unit'] as String?,
      minValue: (json['min_value'] as num?)?.toDouble(),
      maxValue: (json['max_value'] as num?)?.toDouble(),
      isRequired: json['is_required'] as bool? ?? true,
      isArchived: json['archived_at'] != null || json['is_archived'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'template_id': templateId,
    'position': position,
    'label_ar': labelAr,
    'label_en': labelEn,
    'item_type': itemType == PmItemType.numeric ? 'numeric' : 'pass_fail',
    'unit': unit,
    'min_value': minValue,
    'max_value': maxValue,
    'is_required': isRequired,
    'is_archived': isArchived,
  };
}

class PmReading {
  final String workOrderId;
  final String itemId;
  final double? numericValue;
  final bool? pass;
  final String? comment;
  final bool isException;
  final DateTime? recordedAt;

  const PmReading({
    required this.workOrderId,
    required this.itemId,
    this.numericValue,
    this.pass,
    this.comment,
    required this.isException,
    this.recordedAt,
  });

  factory PmReading.fromJson(Map<String, dynamic> json) {
    return PmReading(
      workOrderId: (json['work_order_id'] ?? '').toString(),
      itemId: (json['item_id'] ?? '').toString(),
      numericValue: (json['numeric_value'] as num?)?.toDouble(),
      pass: json['pass'] as bool?,
      comment: json['comment'] as String?,
      isException: json['is_exception'] as bool? ?? false,
      recordedAt: json['recorded_at'] != null
          ? DateTime.tryParse(json['recorded_at'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'work_order_id': workOrderId,
    'item_id': itemId,
    'numeric_value': numericValue,
    'pass': pass,
    'comment': comment,
    'is_exception': isException,
    'recorded_at': recordedAt?.toIso8601String(),
  };
}

/// Normalizes Arabic-Indic (`٠-٩`), Eastern Arabic (`۰-۹`) digits and
/// Arabic decimal separator (`٫`) or comma (`,`) into standard ASCII numeric text.
String normalizeNumericInput(String raw) =>
    normalizeDigits(raw).replaceAll(',', '.');

/// Returns true if the given reading value/pass is an exception for [item].
/// Inclusive bounds `[minValue, maxValue]` are NOT exceptions.
bool isPmException(PmItem item, {double? value, bool? pass}) {
  if (item.itemType == PmItemType.numeric) {
    if (value == null) return false;
    final min = item.minValue;
    final max = item.maxValue;
    if (min != null && value < min) return true;
    if (max != null && value > max) return true;
    return false;
  }
  return pass == false;
}

/// The checks this order asks for: those on the plan now, and those taken off
/// it that were already answered here.
List<PmItem> pmItemsFor(List<PmItem> items, Map<String, PmReading> readings) =>
    items.where((i) => !i.isArchived || readings.containsKey(i.id)).toList();

/// Counts recorded items vs total items in a PM checklist.
({int done, int total}) pmProgress(
  List<PmItem> items,
  Map<String, PmReading> readings,
) {
  final done = items.where((i) => readings.containsKey(i.id)).length;
  return (done: done, total: items.length);
}

/// True when every required item has a valid reading (and any exception has a comment).
bool isPmChecklistComplete(
  List<PmItem> items,
  Map<String, PmReading> readings,
) {
  if (items.isEmpty) return true;
  for (final item in items) {
    if (!item.isRequired) continue;
    final r = readings[item.id];
    if (r == null) return false;
    if (r.isException && (r.comment == null || r.comment!.trim().isEmpty)) {
      return false;
    }
  }
  return true;
}

class PmRepository {
  static const String boxName = 'pm_checklist_cache';

  Future<Box<dynamic>> _openBox() async {
    if (Hive.isBoxOpen(boxName)) return Hive.box<dynamic>(boxName);
    return Hive.openBox<dynamic>(boxName);
  }

  Future<List<PmItem>> getCachedItems(String templateId) async {
    try {
      final box = await _openBox();
      final raw = box.get('tpl_$templateId');
      if (raw is List) {
        return raw
            .map((e) => PmItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList()
          ..sort((a, b) => a.position.compareTo(b.position));
      }
    } catch (e) {
      debugPrint('⚠️ PM cache read failed: $e');
    }
    return const [];
  }

  Future<Map<String, PmReading>> getCachedReadings(String workOrderId) async {
    try {
      final box = await _openBox();
      final raw = box.get('wo_$workOrderId');
      if (raw is List) {
        final list = raw
            .map((e) => PmReading.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
        return {for (final r in list) r.itemId: r};
      }
    } catch (e) {
      debugPrint('⚠️ PM readings cache read failed: $e');
    }
    return {};
  }

  Future<void> _saveCachedItems(String templateId, List<PmItem> items) async {
    try {
      final box = await _openBox();
      await box.put('tpl_$templateId', items.map((e) => e.toJson()).toList());
    } catch (_) {}
  }

  Future<void> _saveCachedReadings(
    String workOrderId,
    Map<String, PmReading> readings,
  ) async {
    try {
      final box = await _openBox();
      await box.put(
        'wo_$workOrderId',
        readings.values.map((e) => e.toJson()).toList(),
      );
    } catch (_) {}
  }

  Future<List<PmItem>> fetchTemplateItems(String templateId) async {
    try {
      final rows = await Supabase.instance.client
          .from('pm_template_items')
          .select('*')
          .eq('template_id', templateId)
          .order('position', ascending: true);
      final items = (rows as List)
          .map((e) => PmItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      await _saveCachedItems(templateId, items);
      return items;
    } catch (e) {
      debugPrint('⚠️ PM items remote fetch failed, using cache: $e');
      return getCachedItems(templateId);
    }
  }

  Future<Map<String, PmReading>> fetchReadings(String workOrderId) async {
    try {
      final rows = await Supabase.instance.client
          .from('pm_readings')
          .select('*')
          .eq('work_order_id', workOrderId);
      final map = <String, PmReading>{};
      for (final row in rows as List) {
        final r = PmReading.fromJson(Map<String, dynamic>.from(row as Map));
        map[r.itemId] = r;
      }
      await _saveCachedReadings(workOrderId, map);
      return map;
    } catch (e) {
      debugPrint('⚠️ PM readings remote fetch failed, using cache: $e');
      return getCachedReadings(workOrderId);
    }
  }

  Future<void> saveReading(
    PmReading reading,
    Map<String, PmReading> allReadings,
  ) async {
    final next = Map<String, PmReading>.from(allReadings)
      ..[reading.itemId] = reading;
    await _saveCachedReadings(reading.workOrderId, next);

    final cmd = WorkOrderOutboxFactory.recordPmReading(
      reading.workOrderId,
      itemId: reading.itemId,
      numericValue: reading.numericValue,
      pass: reading.pass,
      comment: reading.comment,
    );

    if (getIt.isRegistered<OutboxLocalDataSource>()) {
      await getIt<OutboxLocalDataSource>().enqueue(cmd);
      if (getIt.isRegistered<OutboxSyncEngine>()) {
        unawaited(getIt<OutboxSyncEngine>().syncNow());
      }
    }
  }
}

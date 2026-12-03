import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/di/service_locator.dart';
import '../../../core/sync/outbox/outbox_local_data_source.dart';

class RepeatFailureAlert {
  final String machineId;
  final String code;
  final String name;
  final String department;
  final String failureCode;
  final String failureNameAr;
  final int occurrences;
  final DateTime? lastAt;

  const RepeatFailureAlert({
    required this.machineId,
    required this.code,
    required this.name,
    required this.department,
    required this.failureCode,
    required this.failureNameAr,
    required this.occurrences,
    this.lastAt,
  });

  factory RepeatFailureAlert.fromJson(Map<String, dynamic> json) {
    return RepeatFailureAlert(
      machineId: (json['machine_id'] ?? '').toString(),
      code: (json['code'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      department: (json['department'] ?? '').toString(),
      failureCode: (json['failure_code'] ?? '').toString(),
      failureNameAr: (json['failure_name_ar'] ?? json['failure_code'] ?? '')
          .toString(),
      occurrences: (json['occurrences'] as num?)?.toInt() ?? 0,
      lastAt: json['last_at'] != null
          ? DateTime.tryParse(json['last_at'].toString())
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'machine_id': machineId,
    'code': code,
    'name': name,
    'department': department,
    'failure_code': failureCode,
    'failure_name_ar': failureNameAr,
    'occurrences': occurrences,
    'last_at': lastAt?.toIso8601String(),
  };
}

class MachineReliability {
  final String machineId;
  final String code;
  final int failures;
  final double downtimeMinutes;
  final double? mtbfHours;
  final double? mttrMinutes;

  const MachineReliability({
    required this.machineId,
    required this.code,
    required this.failures,
    required this.downtimeMinutes,
    this.mtbfHours,
    this.mttrMinutes,
  });

  factory MachineReliability.fromJson(Map<String, dynamic> json) {
    return MachineReliability(
      machineId: (json['machine_id'] ?? '').toString(),
      code: (json['code'] ?? '').toString(),
      failures: (json['failures'] as num?)?.toInt() ?? 0,
      downtimeMinutes: (json['downtime_minutes'] as num?)?.toDouble() ?? 0,
      mtbfHours: (json['mtbf_hours'] as num?)?.toDouble(),
      mttrMinutes: (json['mttr_minutes'] as num?)?.toDouble(),
    );
  }

  Map<String, dynamic> toJson() => {
    'machine_id': machineId,
    'code': code,
    'failures': failures,
    'downtime_minutes': downtimeMinutes,
    'mtbf_hours': mtbfHours,
    'mttr_minutes': mttrMinutes,
  };
}

String formatMobileMtbf(double? hours, {required bool isArabic}) {
  if (hours == null || hours.isNaN) return '—';
  final formatted = hours.toStringAsFixed(1);
  return isArabic ? '$formatted ساعة' : '$formatted h';
}

String formatMobileMttr(double? minutes, {required bool isArabic}) {
  if (minutes == null || minutes.isNaN) return '—';
  final formatted = minutes.round().toString();
  return isArabic ? '$formatted دقيقة' : '$formatted min';
}

class ReliabilityRepository {
  static const String boxName = 'reliability_cache';

  Future<Box<dynamic>?> _openBox() async {
    try {
      if (Hive.isBoxOpen(boxName)) return Hive.box<dynamic>(boxName);
      // Avoid calling Hive.openBox in widget tests where Hive was never initialized.
      if (!getIt.isRegistered<OutboxLocalDataSource>()) return null;
      return await Hive.openBox<dynamic>(boxName);
    } catch (_) {
      return null;
    }
  }

  Future<List<RepeatFailureAlert>> getCachedRepeatFailures() async {
    try {
      final box = await _openBox();
      final raw = box?.get('repeat_failures');
      if (raw is List) {
        return raw
            .map(
              (e) =>
                  RepeatFailureAlert.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList();
      }
    } catch (e) {
      debugPrint('⚠️ Repeat failures cache read failed: $e');
    }
    return const [];
  }

  Future<List<RepeatFailureAlert>> fetchRepeatFailures() async {
    try {
      final rows = await Supabase.instance.client
          .from('v_repeat_failures')
          .select('*');
      final alerts = (rows as List)
          .map(
            (e) =>
                RepeatFailureAlert.fromJson(Map<String, dynamic>.from(e as Map)),
          )
          .toList();
      final box = await _openBox();
      await box?.put('repeat_failures', alerts.map((e) => e.toJson()).toList());
      return alerts;
    } catch (e) {
      debugPrint('⚠️ Repeat failures remote fetch failed, using cache: $e');
      return getCachedRepeatFailures();
    }
  }

  Future<MachineReliability?> getCachedMachineReliability(
    String machineId,
  ) async {
    try {
      final box = await _openBox();
      final raw = box?.get('rel_$machineId');
      if (raw is Map) {
        return MachineReliability.fromJson(Map<String, dynamic>.from(raw));
      }
    } catch (e) {
      debugPrint('⚠️ Machine reliability cache read failed: $e');
    }
    return null;
  }

  Future<MachineReliability?> fetchMachineReliability(String machineId) async {
    try {
      final row = await Supabase.instance.client
          .from('v_reliability_machine_90d')
          .select('*')
          .eq('machine_id', machineId)
          .maybeSingle();
      if (row == null) return null;
      final rel = MachineReliability.fromJson(Map<String, dynamic>.from(row));
      final box = await _openBox();
      await box?.put('rel_$machineId', rel.toJson());
      return rel;
    } catch (e) {
      debugPrint('⚠️ Machine reliability remote fetch failed, using cache: $e');
      return getCachedMachineReliability(machineId);
    }
  }
}

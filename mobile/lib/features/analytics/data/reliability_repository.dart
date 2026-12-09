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

  Future<MachinePeriodReport?> fetchMachinePeriodReport(
    String machineId, {
    required DateTime from,
    required DateTime to,
  }) async {
    try {
      final raw = await Supabase.instance.client.rpc(
        'rpc_machine_period_report',
        params: {
          'p_machine_id': machineId,
          'p_from': from.toUtc().toIso8601String(),
          'p_to': to.toUtc().toIso8601String(),
        },
      );
      if (raw == null) return null;
      final map = raw is List
          ? (raw.isNotEmpty
                ? Map<String, dynamic>.from(raw.first as Map)
                : null)
          : Map<String, dynamic>.from(raw as Map);
      if (map == null) return null;
      return MachinePeriodReport.fromJson(map);
    } catch (e) {
      debugPrint('⚠️ Machine period report fetch failed: $e');
      return null;
    }
  }
}

class MachinePeriodWorkOrder {
  final String id;
  final String title;
  final String status;
  final String priority;
  final DateTime? createdAt;
  final DateTime? closedAt;
  final int? downtimeMinutes;
  final String? rootCause;
  final String? actionsTaken;

  const MachinePeriodWorkOrder({
    required this.id,
    required this.title,
    required this.status,
    required this.priority,
    this.createdAt,
    this.closedAt,
    this.downtimeMinutes,
    this.rootCause,
    this.actionsTaken,
  });

  factory MachinePeriodWorkOrder.fromJson(Map<String, dynamic> json) {
    return MachinePeriodWorkOrder(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      priority: (json['priority'] ?? '').toString(),
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : null,
      closedAt: json['closed_at'] != null
          ? DateTime.tryParse(json['closed_at'].toString())
          : null,
      downtimeMinutes: (json['downtime_minutes'] as num?)?.toInt(),
      rootCause: json['root_cause']?.toString(),
      actionsTaken: json['actions_taken']?.toString(),
    );
  }
}

class MachinePeriodReport {
  final int totalWorkOrders;
  final int closedWorkOrders;
  final int breakdownCount;
  final int totalDowntimeMinutes;
  final double? mtbfHours;
  final double? mttrMinutes;
  final List<MachinePeriodWorkOrder> workOrders;

  const MachinePeriodReport({
    required this.totalWorkOrders,
    required this.closedWorkOrders,
    required this.breakdownCount,
    required this.totalDowntimeMinutes,
    required this.mtbfHours,
    required this.mttrMinutes,
    required this.workOrders,
  });

  factory MachinePeriodReport.fromJson(Map<String, dynamic> json) {
    final summary = json['summary'] is Map
        ? Map<String, dynamic>.from(json['summary'] as Map)
        : json;
    final rawWos = json['work_orders'] is List
        ? (json['work_orders'] as List)
        : const [];
    return MachinePeriodReport(
      totalWorkOrders: (summary['total_work_orders'] as num?)?.toInt() ?? 0,
      closedWorkOrders: (summary['closed_work_orders'] as num?)?.toInt() ?? 0,
      breakdownCount: (summary['breakdown_count'] as num?)?.toInt() ?? 0,
      totalDowntimeMinutes:
          (summary['total_downtime_minutes'] as num?)?.toInt() ?? 0,
      mtbfHours: (summary['mtbf_hours'] as num?)?.toDouble(),
      mttrMinutes: (summary['mttr_minutes'] as num?)?.toDouble(),
      workOrders: rawWos
          .whereType<Map>()
          .map((e) => MachinePeriodWorkOrder.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }
}

import 'package:flutter/material.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/localization/app_strings.dart';

/// Helper utilities for timeline step icons, colors, localized titles, and field keys.
class TimelineStepHelper {
  const TimelineStepHelper._();

  static Color getStepColor(String stepName) {
    switch (stepName) {
      case 'REPORTED':
        return CmmsColors.light.accent;
      case 'ASSIGNED':
        return CmmsColors.light.brand;
      case 'REPAIR_STARTED':
        return const Color(0xFF6D28D9);
      case 'SPARE_PART_ADDED':
        return CmmsColors.light.warning;
      case 'REPAIR_COMPLETED':
        return CmmsColors.light.success;
      case 'TEST_RUN_PASSED':
        return CmmsColors.light.info;
      case 'CLOSED':
        return CmmsColors.light.success;
      default:
        return CmmsColors.light.inkMuted;
    }
  }

  static IconData getStepIcon(String stepName) {
    switch (stepName) {
      case 'REPORTED':
        return Icons.report_problem_rounded;
      case 'ASSIGNED':
        return Icons.assignment_ind_rounded;
      case 'REPAIR_STARTED':
        return Icons.build_circle_rounded;
      case 'SPARE_PART_ADDED':
        return Icons.inventory_2_rounded;
      case 'REPAIR_COMPLETED':
        return Icons.check_circle_outline_rounded;
      case 'TEST_RUN_PASSED':
        return Icons.fact_check_rounded;
      case 'CLOSED':
        return Icons.verified_rounded;
      default:
        return Icons.history_rounded;
    }
  }

  static String getLocalizedStepTitle(BuildContext context, String stepName) {
    switch (stepName) {
      case 'REPORTED':
        return context.tr('timeline_reported');
      case 'ASSIGNED':
        return context.tr('timeline_assigned');
      case 'REPAIR_STARTED':
        return context.tr('timeline_started');
      case 'SPARE_PART_ADDED':
        return context.tr('timeline_spare_part');
      case 'REPAIR_COMPLETED':
        return context.tr('timeline_completed');
      case 'TEST_RUN_PASSED':
        return context.tr('timeline_test_run');
      case 'CLOSED':
        return context.tr('timeline_closed');
      default:
        return stepName;
    }
  }

  static Color getRoleBadgeColor(String role) {
    if (role.contains('OPERATOR')) return CmmsColors.light.accent;
    if (role.contains('TECH')) return CmmsColors.light.brand;
    if (role.contains('SUPERVISOR')) return const Color(0xFF6D28D9);
    if (role.contains('MANAGER')) return CmmsColors.light.success;
    return CmmsColors.light.inkMuted;
  }

  static String formatDetailKey(BuildContext context, String key) {
    switch (key) {
      case 'machineId':
        return context.tr('field_machine_code');
      case 'priority':
        return context.tr('field_priority');
      case 'type':
        return context.tr('field_type');
      case 'technicianId':
        return context.tr('field_technician');
      case 'supervisorId':
        return context.tr('field_supervisor');
      case 'startedAt':
        return context.tr('field_start_time');
      case 'rootCause':
        return context.tr('field_root_cause');
      case 'actionsTaken':
        return context.tr('field_actions_taken');
      case 'partNumber':
        return context.tr('field_part_no');
      case 'name':
        return context.tr('field_part_name');
      case 'quantity':
        return context.tr('field_qty');
      case 'unitCost':
        return context.tr('field_unit_price');
      case 'totalSparePartsUsed':
        return context.tr('field_spare_parts');
      case 'testRunResult':
        return context.tr('field_test_run');
      case 'closedAt':
        return context.tr('field_close_date');
      default:
        return key;
    }
  }
}

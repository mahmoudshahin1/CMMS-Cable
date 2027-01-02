import '../../../domain/field_facts.dart';
import 'package:flutter/material.dart';

import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/localization/app_strings.dart';

/// The words, colour and picture of each step in an order's history.
class TimelineStepHelper {
  const TimelineStepHelper._();

  static Color getStepColor(String stepName) => switch (stepName) {
        'REPORTED' || 'WORK_ORDER_CREATED' || 'REOPENED' => CmmsColors.light.accent,
        'ASSIGNED' || 'TRACK_ASSIGNED' || 'TRACK_REASSIGNED' => CmmsColors.light.brand,
        'REPAIR_STARTED' || 'TRACK_STARTED' || 'PARTS_RECEIVED' => const Color(0xFF6D28D9),
        'SPARE_PART_ADDED' || 'SPARE_PART_RETURNED' || 'WAITING_FOR_PARTS' => CmmsColors.light.warning,
        'REPAIR_COMPLETED' || 'TRACK_COMPLETED' || 'CLOSED' || 'AUTO_CLOSED' || 'STEP_APPROVED' => CmmsColors.light.success,
        'TEST_RUN_REJECTED' || 'COMPLETION_REJECTED' || 'REVIEW_REJECTED' || 'STEP_REFUSED' || 'FLOW_REFUSED' => CmmsColors.light.danger,
        'TEST_RUN_PASSED' || 'ACKNOWLEDGED' => CmmsColors.light.info,
        _ => CmmsColors.light.inkMuted,
      };

  static IconData getStepIcon(String stepName) => switch (stepName) {
        'REPORTED' || 'WORK_ORDER_CREATED' => Icons.report_problem_rounded,
        'ACKNOWLEDGED' => Icons.visibility_rounded,
        'ASSIGNED' || 'TRACK_ASSIGNED' || 'TRACK_REASSIGNED' => Icons.assignment_ind_rounded,
        'REPAIR_STARTED' || 'TRACK_STARTED' || 'PARTS_RECEIVED' => Icons.build_circle_rounded,
        'SPARE_PART_ADDED' || 'WAITING_FOR_PARTS' => Icons.inventory_2_rounded,
        'SPARE_PART_RETURNED' => Icons.assignment_return_rounded,
        'REPAIR_COMPLETED' || 'TRACK_COMPLETED' => Icons.check_circle_outline_rounded,
        'TEST_RUN_PASSED' => Icons.fact_check_rounded,
        'TEST_RUN_REJECTED' || 'COMPLETION_REJECTED' || 'REVIEW_REJECTED' => Icons.undo_rounded,
        'CLOSED' || 'AUTO_CLOSED' || 'STEP_APPROVED' => Icons.verified_rounded,
        'STEP_REFUSED' || 'FLOW_REFUSED' => Icons.cancel_rounded,
        'REOPENED' => Icons.replay_rounded,
        'ADMIN_EDITED' => Icons.edit_rounded,
        'PHOTO_ATTACHED' => Icons.photo_camera_rounded,
        'VOICE_NOTE_ATTACHED' => Icons.mic_rounded,
        _ => Icons.history_rounded,
      };

  static String getLocalizedStepTitle(BuildContext context, String stepName) {
    final (ar, en) = switch (stepName) {
      'REPORTED' => ('اتبلّغ عن العطل', 'Reported'),
      'WORK_ORDER_CREATED' => ('الأمر اتعمل', 'Order created'),
      'ACKNOWLEDGED' => ('الصيانة شافت البلاغ', 'Seen by maintenance'),
      'ASSIGNED' => ('اتوزع على فني', 'Given to a technician'),
      'REPAIR_STARTED' => ('التصليح بدأ', 'Repair started'),
      'SPARE_PART_ADDED' => ('اتصرفت قطعة غيار', 'Spare part used'),
      'SPARE_PART_RETURNED' => ('قطعة غيار رجعت المخزن', 'Spare part returned'),
      'WAITING_FOR_PARTS' => ('الشغل اتعلّق', 'Work put on hold'),
      'PARTS_RECEIVED' => ('القطع وصلت والتصليح كمل', 'Parts arrived, repair resumed'),
      'REPAIR_COMPLETED' => ('التصليح خلص', 'Repair finished'),
      'TEST_RUN_PASSED' => ('التجربة نجحت', 'Test passed'),
      'TEST_RUN_REJECTED' => ('التجربة منجحتش ورجع للفني', 'Test failed, sent back'),
      'COMPLETION_REJECTED' || 'REVIEW_REJECTED' => ('المراجعة رجّعته للفني', 'Review sent it back'),
      'CLOSED' => ('اتقفل', 'Closed'),
      'AUTO_CLOSED' => ('اتقفل لوحده', 'Closed automatically'),
      'REOPENED' => ('اتفتح تاني', 'Opened again'),
      'TRADE_CHANGED' => ('اتحوّل للتخصص التاني', 'Handed to the other trade'),
      'STEP_APPROVED' => ('خطوة اتوافق عليها', 'Step approved'),
      'STEP_REFUSED' => ('خطوة اترفضت', 'Step refused'),
      'FLOW_REFUSED' => ('البلاغ اترفض واتقفل', 'The report was refused and closed'),
      'ADMIN_EDITED' => ('مدير النظام عدّله', 'Edited by the admin'),
      'TRACK_ASSIGNED' => ('نص الشغل اتوزع على فني', 'One trade given to a technician'),
      'TRACK_REASSIGNED' => ('نص الشغل اتنقل لفني تاني', 'One trade moved to another technician'),
      'TRACK_STARTED' => ('تخصص بدأ شغله', 'One trade started'),
      'TRACK_COMPLETED' => ('تخصص خلّص شغله', 'One trade finished'),
      'PHOTO_ATTACHED' => ('صورة اتضافت', 'Photo added'),
      'PARTIAL_RUN' => ('الماكينة رجعت تشتغل جزئي', 'The machine runs in part'),
      'STOPPED_AGAIN' => ('الماكينة وقفت تاني', 'The machine stopped again'),
      'HELPERS_CHANGED' => ('فنيين معاه على البلاغ', 'More technicians on the order'),
      'KIND_SET' => ('اتحدد نوع الشغل', 'Kind of work chosen'),
      'VOICE_NOTE_ATTACHED' => ('تسجيل صوت اتضاف', 'Voice note added'),
      _ => ('تحديث', 'Update'),
    };
    return context.isArabic ? ar : en;
  }

  /// The name of a detail people understand, or null for what only the system needs.
  static String? detailLabel(BuildContext context, String key) {
    final isAr = context.isArabic;
    return switch (key) {
      'priority' => context.tr('field_priority'),
      'technician' || 'technicianId' || 'technician_id' || 'assignee_id' => context.tr('field_technician'),
      'supervisor' || 'supervisorId' || 'supervisor_id' => context.tr('field_supervisor'),
      'specialty' => isAr ? 'التخصص' : 'Trade',
      'percent' => isAr ? 'شغالة بنسبة %' : 'Runs at %',
      'names' => isAr ? 'معاه' : 'With',
      'work_kind' => isAr ? 'نوع الشغل' : 'Kind of work',
      'rootCause' || 'root_cause' => context.tr('field_root_cause'),
      'actionsTaken' || 'actions_taken' => context.tr('field_actions_taken'),
      'failureCode' || 'failure_code' => isAr ? 'كود العطل' : 'Failure code',
      'partNumber' || 'part_code' => context.tr('field_part_no'),
      'name' || 'part_name' => context.tr('field_part_name'),
      'quantity' => context.tr('field_qty'),
      'totalSparePartsUsed' => context.tr('field_spare_parts'),
      'outcome' => context.tr('field_test_run'),
      'duration_minutes' || 'confirmedDowntimeMinutes' || 'confirmed_downtime_minutes' || 'downtimeMinutes' =>
        isAr ? 'مدة التوقف (دقيقة)' : 'Stopped (minutes)',
      _ => null,
    };
  }

  static String detailValue(BuildContext context, String value) {
    final isAr = context.isArabic;
    return switch (value) {
      'mechanical' => isAr ? 'ميكانيكا' : 'Mechanical',
      'electrical' => isAr ? 'كهرباء' : 'Electrical',
      'repair' || 'machining' || 'welding' || 'other' => workKindLabel(value, isAr: isAr) ?? value,
      'fixed' => isAr ? 'اتصلحت' : 'Fixed',
      'needs_followup' => isAr ? 'محتاجة متابعة' : 'Needs follow-up',
      'not_fixed' => isAr ? 'متصلحتش' : 'Not fixed',
      'low' || 'medium' || 'high' || 'critical' => context.tr('cwo_pr_$value'),
      _ => value,
    };
  }
}

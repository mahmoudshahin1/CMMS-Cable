import '../../../domain/models/work_order_model.dart';

/// Computes completion progress for a work order repair form.
///
/// Returns the number of completed required items, total required items,
/// and the localization keys for any missing required fields.
({int done, int total, List<String> missingKeys}) repairProgress(
  WorkOrderModel wo, {
  required bool isPreventive,
  String? rootCauseOverride,
  String? actionsTakenOverride,
  String? failureCodeOverride,
  bool requireFailureCode = true,
  bool pmChecklistComplete = false,
}) {
  final missing = <String>[];
  var total = 0;

  // Failure code (required for breakdown / corrective WOs)
  if (!isPreventive && requireFailureCode) {
    total++;
    final fc = (failureCodeOverride ?? wo.failureCode ?? '').trim();
    if (fc.isEmpty) {
      missing.add('repair_missing_failure_code');
    }
  }

  // Root cause
  total++;
  final rc = (rootCauseOverride ?? wo.rootCause ?? '').trim();
  if (rc.isEmpty) {
    missing.add('repair_missing_root_cause');
  }

  // Actions taken
  total++;
  final act = (actionsTakenOverride ?? wo.actionsTaken ?? '').trim();
  if (act.isEmpty) {
    missing.add('repair_missing_actions');
  }

  // Preventive checklist
  if (isPreventive) {
    total++;
    if (!pmChecklistComplete) {
      missing.add('repair_missing_checklist');
    }
  }

  return (done: total - missing.length, total: total, missingKeys: missing);
}

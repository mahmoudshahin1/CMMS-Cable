import 'package:flutter/material.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/auth/user_directory_helper.dart';
import 'timeline_step_helper.dart';

/// Table displaying operational key-value details of an audit log entry.
class TimelineDetailsTable extends StatelessWidget {
  final Map<String, dynamic>? details;

  const TimelineDetailsTable({super.key, required this.details});

  @override
  Widget build(BuildContext context) {
    final rawDetails = details ?? {};
    final operationalEntries = rawDetails.entries.where((entry) {
      final k = entry.key.toLowerCase();
      if (k.contains('time') ||
          k.contains('date') ||
          k == 'closedat' ||
          k == 'startedat' ||
          k == 'createdat') {
        return false;
      }
      final valStr = entry.value.toString();
      if (valStr.length >= 19 &&
          valStr.contains('T') &&
          DateTime.tryParse(valStr) != null) {
        return false;
      }
      if ((k == 'technicianid' || k == 'technician_id') &&
          (rawDetails.containsKey('technician') ||
              rawDetails.containsKey('technicianName'))) {
        return false;
      }
      if ((k == 'supervisorid' || k == 'supervisor_id') &&
          (rawDetails.containsKey('supervisor') ||
              rawDetails.containsKey('supervisorName'))) {
        return false;
      }
      return true;
    }).toList();

    if (operationalEntries.isEmpty) return const SizedBox.shrink();

    final isDark = (Theme.of(context).brightness == Brightness.dark);

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: isDark ? CmmsColors.of(context).surface : Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: CmmsColors.of(context).border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: operationalEntries.map((entry) {
            String displayValue = '${entry.value}';
            final kLower = entry.key.toLowerCase();
            if (kLower.contains('technician') ||
                kLower.contains('supervisor') ||
                kLower.contains('user')) {
              final resolved = UserDirectoryHelper.resolveName(displayValue);
              if (resolved != null) {
                displayValue = resolved;
              }
            }

            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${TimelineStepHelper.formatDetailKey(context, entry.key)}: ',
                    style: TextStyle(
                      color: CmmsColors.of(context).inkMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      displayValue,
                      style: TextStyle(
                        color: CmmsColors.of(context).ink,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

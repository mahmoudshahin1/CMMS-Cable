import 'package:flutter/material.dart';
import '../../../../../core/design/cmms_colors.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../../analytics/data/reliability_repository.dart';
import '../../../../assets/presentation/screens/machine_detail_screen.dart';

/// Supervisor home alert card showing machines with >= 3 occurrences of the
/// same failure code in the last 30 days (from `v_repeat_failures`, cached).
class RepeatFailureAlertCard extends StatefulWidget {
  final List<RepeatFailureAlert>? initialAlerts;
  final ReliabilityRepository? repository;

  const RepeatFailureAlertCard({
    super.key,
    this.initialAlerts,
    this.repository,
  });

  @override
  State<RepeatFailureAlertCard> createState() => _RepeatFailureAlertCardState();
}

class _RepeatFailureAlertCardState extends State<RepeatFailureAlertCard> {
  late final ReliabilityRepository _repo;
  List<RepeatFailureAlert> _alerts = const [];

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? ReliabilityRepository();
    if (widget.initialAlerts != null) {
      _alerts = widget.initialAlerts!;
    } else {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant RepeatFailureAlertCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialAlerts != null &&
        widget.initialAlerts != oldWidget.initialAlerts) {
      _alerts = widget.initialAlerts!;
    }
  }

  Future<void> _load() async {
    final cached = await _repo.getCachedRepeatFailures();
    if (mounted && cached.isNotEmpty) {
      setState(() => _alerts = cached);
    }
    final fresh = await _repo.fetchRepeatFailures();
    if (mounted) {
      setState(() => _alerts = fresh);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_alerts.isEmpty) return const SizedBox.shrink();
    final isAr = context.isArabic;

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
        key: const Key('repeat_failure_alert_card'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        decoration: BoxDecoration(
          color: CmmsColors.of(context).danger.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: CmmsColors.of(context).danger.withValues(alpha: 0.45),
            width: 1.2,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: CmmsColors.of(context).danger,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isAr
                        ? 'تنبيه أعطال متكررة (≥ 3 خلال 30 يوماً)'
                        : 'Repeat Failure Alerts (≥ 3 in 30d)',
                    style: TextStyle(
                      color: CmmsColors.of(context).danger,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                CStatusPill(
                  label: '${_alerts.length}',
                  color: CmmsColors.of(context).danger,
                ),
              ],
            ),
            const SizedBox(height: 10),
            for (final alert in _alerts.take(5))
              InkWell(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          MachineDetailScreen(machineCode: alert.code),
                    ),
                  );
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: cCardColor(context),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: CmmsColors.of(context).danger.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          alert.code,
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            color: CmmsColors.of(context).danger,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              alert.failureNameAr,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: cTitleColor(context),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              alert.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: cMutedColor(context),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: CStatusPill(
                          label: '× ${alert.occurrences}',
                          color: CmmsColors.of(context).danger,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

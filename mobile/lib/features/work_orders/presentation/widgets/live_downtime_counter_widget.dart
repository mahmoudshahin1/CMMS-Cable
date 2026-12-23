import 'dart:async';
import '../../../../core/design/cmms_colors.dart';
import 'package:flutter/material.dart';
import '../../../../core/localization/app_strings.dart';
import '../../domain/enums/work_order_status.dart';
import '../../domain/models/work_order_model.dart';
import 'wo_visuals.dart';

enum LiveDowntimeStyle { badge, banner, tile }

/// Periodic-tick widget showing elapsed downtime since work order [createdAt]
/// for any active work order (not completed, verified, or closed).
class LiveDowntimeCounterWidget extends StatefulWidget {
  final DateTime createdAt;
  final WorkOrderStatus status;
  final LiveDowntimeStyle style;

  /// Nothing to count while the machine runs in part.
  final bool runsInPart;

  const LiveDowntimeCounterWidget({
    super.key,
    required this.createdAt,
    required this.status,
    this.style = LiveDowntimeStyle.badge,
    this.runsInPart = false,
  });

  factory LiveDowntimeCounterWidget.fromWorkOrder(
    WorkOrderModel workOrder, {
    LiveDowntimeStyle style = LiveDowntimeStyle.badge,
  }) {
    return LiveDowntimeCounterWidget(
      createdAt: workOrder.downSince ?? workOrder.createdAt,
      status: workOrder.status,
      style: style,
      runsInPart: workOrder.runningPercent != null,
    );
  }

  @override
  State<LiveDowntimeCounterWidget> createState() =>
      _LiveDowntimeCounterWidgetState();
}

class _LiveDowntimeCounterWidgetState extends State<LiveDowntimeCounterWidget> {
  Timer? _timer;
  late Duration _elapsed;

  @override
  void initState() {
    super.initState();
    _calculateElapsed();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(_calculateElapsed);
      }
    });
  }

  @override
  void didUpdateWidget(covariant LiveDowntimeCounterWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.createdAt != widget.createdAt) {
      _calculateElapsed();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _calculateElapsed() {
    final now = DateTime.now();
    _elapsed = now.isAfter(widget.createdAt)
        ? now.difference(widget.createdAt)
        : Duration.zero;
  }

  bool get _isActive {
    return widget.status != WorkOrderStatus.completed &&
        widget.status != WorkOrderStatus.verified &&
        widget.status != WorkOrderStatus.verifiedClosed;
  }

  String _formatClock() {
    final h = _elapsed.inHours.toString().padLeft(2, '0');
    final m = _elapsed.inMinutes.remainder(60).toString().padLeft(2, '0');
    final sec = _elapsed.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$h:$m:$sec';
  }

  String _formatElapsed(bool isArabic) {
    final hours = _elapsed.inHours;
    final minutes = _elapsed.inMinutes.remainder(60);
    final seconds = _elapsed.inSeconds.remainder(60);

    if (isArabic) {
      if (hours > 0) {
        return 'متوقف منذ $hours س و $minutes د';
      }
      return 'متوقف منذ $minutes د و $seconds ث';
    } else {
      if (hours > 0) {
        return 'Down ${hours}h ${minutes}m so far';
      }
      return 'Down ${minutes}m ${seconds}s so far';
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.runsInPart) return const SizedBox.shrink();
    if (!_isActive) return const SizedBox.shrink();

    final isArabic = context.isArabic;
    final label = _formatElapsed(isArabic);

    if (widget.style == LiveDowntimeStyle.tile) {
      return WoMetricTile(
        label: context.tr('cwo_downtime'),
        value: _formatClock(),
        valueColor: CmmsColors.of(context).danger,
      );
    }

    if (widget.style == LiveDowntimeStyle.banner) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: CmmsColors.of(context).danger.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: CmmsColors.of(context).danger.withValues(alpha: 0.2),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.hourglass_bottom_rounded,
                color: CmmsColors.of(context).danger,
                size: 16,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isArabic
                        ? 'زمن التوقف الكلي للماكينة'
                        : 'Total Machine Downtime Elapsed',
                    style: TextStyle(
                      color: CmmsColors.of(context).inkMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    style: TextStyle(
                      color: CmmsColors.of(context).danger,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.3,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // Default: compact Badge/Chip
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: CmmsColors.of(context).danger.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.timer_outlined,
            size: 12,
            color: CmmsColors.of(context).danger,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: CmmsColors.of(context).danger,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }
}

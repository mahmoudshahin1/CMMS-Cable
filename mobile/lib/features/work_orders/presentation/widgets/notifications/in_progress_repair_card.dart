import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../domain/models/work_order_model.dart';
import '../../screens/work_order_detail_screen.dart';
import '../wo_visuals.dart';

/// Card showing an actively serviced work order with a live repair timer.
/// Tapping it opens the work order detail.
class InProgressRepairCard extends StatelessWidget {
  final WorkOrderModel workOrder;

  const InProgressRepairCard({super.key, required this.workOrder});

  @override
  Widget build(BuildContext context) {
    final machine = woFindMachine(context, workOrder.machineId);
    final machineLabel = machine != null
        ? '${machine.name} ${machine.code}'
        : workOrder.machineId;

    return CAccentCard(
      accent: CPalette.fixing,
      sideStrip: true,
      margin: const EdgeInsets.only(bottom: 12),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => WorkOrderDetailScreen(workOrder: workOrder),
          ),
        );
      },
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  workOrder.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: cTitleColor(context),
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${woNumber(workOrder.id)} · $machineLabel · '
                  '${context.tr('cwo_st_inProgress')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: cMutedColor(context),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _LiveElapsed(since: workOrder.startedAt ?? workOrder.createdAt),
        ],
      ),
    );
  }
}

/// Ticking HH:MM:SS elapsed timer in the "fixing" purple.
class _LiveElapsed extends StatefulWidget {
  final DateTime since;
  const _LiveElapsed({required this.since});

  @override
  State<_LiveElapsed> createState() => _LiveElapsedState();
}

class _LiveElapsedState extends State<_LiveElapsed> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final d = now.isAfter(widget.since)
        ? now.difference(widget.since)
        : Duration.zero;
    String two(int n) => n.toString().padLeft(2, '0');
    return Text(
      '${two(d.inHours)}:${two(d.inMinutes.remainder(60))}:'
      '${two(d.inSeconds.remainder(60))}',
      textDirection: TextDirection.ltr,
      style: const TextStyle(
        color: CPalette.fixing,
        fontSize: 15,
        fontWeight: FontWeight.w900,
      ),
    );
  }
}

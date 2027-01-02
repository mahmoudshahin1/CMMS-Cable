import 'package:flutter/material.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/errors/friendly_error.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../machine_reports/data/machine_report_repository.dart';
import '../../../machine_reports/domain/models/stop_event.dart';
import '../../../machine_reports/presentation/report_format.dart';
import '../../../machine_reports/presentation/widgets/stop_event_widgets.dart';

/// One machine's internal stops of a month: each with its cause, shift and length.
class MachineStopsTab extends StatefulWidget {
  final String machineId;
  final DateTime month;

  /// A new number reads the list again.
  final int version;
  final MachineReportRepository repository;

  /// The month switcher, shared with the monthly report.
  final Widget header;
  const MachineStopsTab({
    super.key,
    required this.machineId,
    required this.month,
    required this.version,
    required this.repository,
    required this.header,
  });

  @override
  State<MachineStopsTab> createState() => _MachineStopsTabState();
}

class _MachineStopsTabState extends State<MachineStopsTab> {
  List<StopEvent>? _stops;
  Object? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MachineStopsTab old) {
    super.didUpdateWidget(old);
    if (old.machineId != widget.machineId || old.month != widget.month || old.version != widget.version) _load();
  }

  DateTime get _end => DateTime(widget.month.year, widget.month.month + 1);

  Future<void> _load() async {
    final mine = ++_request;
    setState(() => (_stops = null, _error = null));
    try {
      final all = await widget.repository.stopEvents(widget.month, _end, machineId: widget.machineId);
      if (!mounted || mine != _request) return;
      setState(() => _stops = [for (final e in all) if (e.kind == StopKind.internal) e]);
    } catch (e) {
      if (mounted && mine == _request) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = context.isArabic;
    final stops = _stops;
    final error = _error;
    return ListView(
      padding: const EdgeInsets.fromLTRB(AppSpace.md, AppSpace.sm + 4, AppSpace.md, AppSpace.xl),
      children: [
        widget.header,
        const SizedBox(height: AppSpace.sm),
        if (error != null)
          ErrorView(message: friendlyError(error, isAr), onRetry: _load)
        else if (stops == null)
          const Padding(
            padding: EdgeInsets.all(AppSpace.lg),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (stops.isEmpty)
          EmptyView(
            icon: Icons.timer_outlined,
            title: isAr ? 'مفيش توقفات داخلية في الشهر ده' : 'No internal stops this month',
          )
        else ...[
          SectionHeader(
            title: isAr ? 'عدد التوقفات: ${stops.length}' : 'Stops: ${stops.length}',
            trailing: Text(
              context.duration(mergedStopHours(stops, widget.month, _end)),
              key: const Key('machine_stops_total'),
              style: AppText.label(context).copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          for (final e in stops)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: StopEventRow(event: e, opens: false),
            ),
        ],
      ],
    );
  }
}

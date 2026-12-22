import 'dart:async';

import 'package:flutter/material.dart';

/// Hours, minutes and seconds since the repair started. Always counted from
/// [startedAt], so it is right however the page was opened.
class RepairTimer extends StatefulWidget {
  final DateTime startedAt;
  final Widget Function(BuildContext context, String elapsed) builder;
  const RepairTimer({super.key, required this.startedAt, required this.builder});

  @override
  State<RepairTimer> createState() => _RepairTimerState();
}

class _RepairTimerState extends State<RepairTimer> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final passed = DateTime.now().difference(widget.startedAt);
    final elapsed = passed.isNegative ? Duration.zero : passed;
    String two(int n) => n.toString().padLeft(2, '0');
    return widget.builder(
      context,
      '${two(elapsed.inHours)}:${two(elapsed.inMinutes % 60)}:${two(elapsed.inSeconds % 60)}',
    );
  }
}

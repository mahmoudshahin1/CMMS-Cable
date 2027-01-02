import 'dart:async';

import 'package:flutter/material.dart';

import '../../design/app_typography.dart';
import '../../design/cmms_colors.dart';
import '../../design/tokens.dart';
import '../../di/service_locator.dart';
import '../../localization/app_strings.dart';
import '../outbox/outbox_sync_engine.dart';

/// Says on every page that some work did not reach the server, with a button that sends it again.
/// Signed out ([everybody]) it says that somebody's work is waiting on this phone for them to sign in.
class UnsentStrip extends StatefulWidget {
  final OutboxSyncEngine? engine;
  final bool everybody;
  const UnsentStrip({super.key, this.engine, this.everybody = false});

  @override
  State<UnsentStrip> createState() => _UnsentStripState();
}

class _UnsentStripState extends State<UnsentStrip> {
  StreamSubscription<int>? _sub;
  int _count = 0;

  OutboxSyncEngine? get _engine =>
      widget.engine ?? (getIt.isRegistered<OutboxSyncEngine>() ? getIt<OutboxSyncEngine>() : null);

  @override
  void initState() {
    super.initState();
    _sub = _engine?.pendingCountStream.listen((_) => _read());
    unawaited(_read());
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _read() async {
    final engine = _engine;
    if (engine == null) return;
    try {
      final count = widget.everybody
          ? await engine.unsentCount(everybody: true)
          : (await engine.givenUp()).length;
      if (mounted && count != _count) setState(() => _count = count);
    } catch (_) {
      // The queue is not open yet; the next change tells.
    }
  }

  Future<void> _again() async {
    await _engine?.requeueGivenUp();
    unawaited(_engine?.syncNow());
  }

  @override
  Widget build(BuildContext context) {
    if (_count == 0) return const SizedBox.shrink();
    final ar = context.isArabic;
    final colors = CmmsColors.of(context);
    final text = widget.everybody
        ? (ar
            ? 'على الموبايل ده شغل لسه متبعتش ($_count). هيتبعت لما صاحبه يسجّل دخول هنا.'
            : 'This phone holds work that is not sent yet ($_count). It goes when its owner signs in here.')
        : (ar ? 'فيه شغل متبعتش للسيرفر ($_count)' : 'Some work did not reach the server ($_count)');
    return Container(
      key: const Key('unsent_strip'),
      color: colors.danger.withValues(alpha: 0.10),
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm, vertical: AppSpace.xs),
      child: Row(children: [
        Icon(Icons.cloud_upload_outlined, size: 18, color: colors.danger),
        const SizedBox(width: AppSpace.xs),
        Expanded(child: Text(text, style: AppText.caption(context).copyWith(color: colors.ink))),
        if (!widget.everybody)
          TextButton(key: const Key('unsent_again'), onPressed: _again, child: Text(ar ? 'ابعته تاني' : 'Send again')),
      ]),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/errors/friendly_error.dart';
import '../../../../core/localization/app_strings.dart';

/// The extra approval steps the admin added to the order's path. Takes no room
/// when there are none, or while the server is out of reach.
class OrderApprovalsCard extends StatefulWidget {
  final String workOrderId;

  /// Changes whenever the order does, so the list is read again.
  final Object revision;
  final VoidCallback onApproved;
  const OrderApprovalsCard({super.key, required this.workOrderId, required this.revision, required this.onApproved});

  @override
  State<OrderApprovalsCard> createState() => _OrderApprovalsCardState();
}

class _OrderApprovalsCardState extends State<OrderApprovalsCard> {
  List<Map<String, dynamic>> _steps = const [];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(OrderApprovalsCard old) {
    super.didUpdateWidget(old);
    if (old.revision != widget.revision) _load();
  }

  Future<void> _load() async {
    try {
      final rows = await Supabase.instance.client
          .rpc('rpc_order_approvals', params: {'p_wo_id': widget.workOrderId}).timeout(const Duration(seconds: 6));
      if (mounted) setState(() => _steps = [for (final r in rows as List) Map<String, dynamic>.from(r as Map)]);
    } catch (e) {
      debugPrint('OrderApprovalsCard: $e');
    }
  }

  Future<void> _approve(Map<String, dynamic> step) async {
    final isAr = context.isArabic;
    final note = TextEditingController();
    final ok = await showAppSheet<bool>(
      context,
      title: '${isAr ? step['name_ar'] : step['name_en']}',
      body: (sheet) => TextField(
        controller: note,
        autofocus: step['note_required'] == true,
        maxLength: 1000,
        decoration: InputDecoration(
          counterText: '',
          hintText: step['note_required'] == true ? (isAr ? 'ملاحظة (مطلوبة)' : 'Note (required)') : (isAr ? 'ملاحظة' : 'Note'),
        ),
      ),
      actions: [
        AppButton.primary(
          label: isAr ? 'موافق' : 'Approve',
          expanded: true,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
    if (ok != true || !mounted) return;
    setState(() => (_busy = true, _error = null));
    try {
      await Supabase.instance.client.rpc('rpc_approve_order_step', params: {
        'p_wo_id': widget.workOrderId,
        'p_step_id': step['step_id'],
        'p_note': note.text,
      });
      await _load();
      widget.onApproved();
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e, isAr));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_steps.isEmpty) return const SizedBox.shrink();
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(isAr ? 'موافقات مطلوبة' : 'Approvals needed', style: AppText.heading(context)),
          for (final s in _steps)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: Row(children: [
                Icon(
                  s['approved_at'] == null ? Icons.hourglass_top_rounded : Icons.check_circle_rounded,
                  size: AppIconSize.md,
                  color: s['approved_at'] == null ? colors.warning : colors.success,
                ),
                const SizedBox(width: AppSpace.xs),
                Expanded(
                  child: Text(
                    [isAr ? s['name_ar'] : s['name_en'], if (s['approved_by_name'] != null) s['approved_by_name']].join(' · '),
                    style: AppText.body(context),
                  ),
                ),
                if (s['can_approve'] == true)
                  AppButton.tonal(label: isAr ? 'موافق' : 'Approve', loading: _busy, onPressed: _busy ? null : () => _approve(s)),
              ]),
            ),
          if (_error != null) Text(_error!, style: AppText.caption(context, color: colors.danger)),
        ]),
      ),
    );
  }
}

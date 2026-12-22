import 'package:flutter/material.dart';

import '../../../../core/departments/department_catalog.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/errors/friendly_error.dart';
import '../../../../core/localization/app_strings.dart';
import '../../data/request_repository.dart';
import '../../domain/models/request_models.dart';
import '../widgets/request_fields.dart';
import 'new_request_screen.dart';
import 'request_detail_screen.dart';

/// Every request this person sent or has a step on; what waits for them first.
class RequestsScreen extends StatefulWidget {
  final RequestRepository repository;
  const RequestsScreen({super.key, this.repository = const RequestRepository()});

  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends State<RequestsScreen> {
  RequestOverview? _data;
  Object? _error;
  String? _tab;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await widget.repository.overview();
      if (mounted) setState(() => (_data = data, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final data = _data;
    final flowById = {for (final f in data?.flows ?? const <RequestFlow>[]) f.id: f};
    final lists = {
      'mine': [for (final r in data?.items ?? const <RequestItem>[]) if (data!.waitingForMe.contains(r.id)) r],
      'open': [for (final r in data?.items ?? const <RequestItem>[]) if (r.isOpen) r],
      'done': [for (final r in data?.items ?? const <RequestItem>[]) if (!r.isOpen) r],
    };
    final tab = _tab ?? (lists['mine']!.isNotEmpty ? 'mine' : 'open');

    Widget row(RequestItem r) {
      final flow = flowById[r.flowId];
      final step = flow?.steps.where((s) => s.id == r.stepId).firstOrNull;
      final late = r.isLate(step);
      final (text, tone) = switch (r.status) {
        'open' => (step?.name(isAr) ?? '', late ? colors.danger : colors.warning),
        'done' => (isAr ? 'خلص' : 'Done', colors.success),
        'rejected' => (isAr ? 'اترفض' : 'Rejected', colors.danger),
        _ => (isAr ? 'اتلغى' : 'Cancelled', colors.inkMuted),
      };
      return Padding(
        padding: const EdgeInsets.only(top: AppSpace.xs),
        child: RecordRow(
          key: Key('request_${r.code}'),
          code: r.code,
          icon: isoForIcon(requestIcon(flow?.icon ?? '')) ?? IsoIcons.hammer,
          title: r.title,
          titleMaxLines: 1,
          accentColor: r.urgent ? colors.danger : colors.brand,
          subtitle: [
            if (r.machineId != null) r.machineId!,
            if (r.department != null) DepartmentCatalog.labelFor(r.department!, isArabic: isAr),
            if (r.urgent) isAr ? 'مستعجل' : 'Urgent',
          ].join(' · '),
          badges: [
            StatusChip(label: text, fg: tone, bg: tone.withValues(alpha: 0.12), icon: r.isOpen ? Icons.schedule_rounded : Icons.flag_rounded, compact: true),
          ],
          onTap: () => _open(RequestDetailScreen(requestId: r.id, repository: widget.repository)),
        ),
      );
    }

    return Scaffold(
      backgroundColor: colors.bg,
      body: Column(children: [
        ScreenHeader.compact(title: isAr ? 'الطلبات' : 'Requests', subtitle: isAr ? 'ورش وغيرها، غير الأعطال' : 'Workshops and more'),
        Expanded(
          child: data == null
              ? (_error == null
                  ? const LoadingView(itemCount: 4)
                  : ErrorView(message: friendlyError(_error!, isAr), onRetry: _load))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.all(AppSpace.sm), children: [
                    for (final f in data.flows)
                      if (data.sendable.contains(f.id) || f.status == 'soon')
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpace.xs),
                          child: AppCard(
                            key: Key('flow_${f.code}'),
                            onTap: f.status == 'soon' ? null : () => _open(NewRequestScreen(flow: f, repository: widget.repository)),
                            child: Row(children: [
                              IsoIcon(isoForIcon(requestIcon(f.icon)) ?? IsoIcons.report, tone: f.status == 'soon' ? colors.inkMuted : colors.brand, size: 42),
                              const SizedBox(width: AppSpace.sm),
                              Expanded(child: Text(f.name(isAr), style: AppText.heading(context).copyWith(fontSize: 15))),
                              Text(
                                f.status == 'soon' ? (isAr ? 'قريباً' : 'Soon') : (isAr ? 'طلب جديد +' : 'New +'),
                                style: AppText.label(context, color: f.status == 'soon' ? colors.inkMuted : colors.brand),
                              ),
                            ]),
                          ),
                        ),
                    const SizedBox(height: AppSpace.xs),
                    SegmentedTabs<String>(
                      items: [
                        SegmentedTabItem(value: 'mine', label: isAr ? 'عليك' : 'For me', count: lists['mine']!.length),
                        SegmentedTabItem(value: 'open', label: isAr ? 'شغالة' : 'Open', count: lists['open']!.length),
                        SegmentedTabItem(value: 'done', label: isAr ? 'خلصت' : 'Finished', count: lists['done']!.length),
                      ],
                      selected: tab,
                      onChanged: (t) => setState(() => _tab = t),
                    ),
                    if (lists[tab]!.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpace.md),
                        child: EmptyView(compact: true, icon: Icons.inbox_outlined, title: isAr ? 'مفيش طلبات هنا' : 'No requests here'),
                      ),
                    for (final r in lists[tab]!) row(r),
                  ]),
                ),
        ),
      ]),
    );
  }
}

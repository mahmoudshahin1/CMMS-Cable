import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../auth/domain/enums/user_role.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../data/facility_repository.dart';

/// Report a problem on a forklift or an air-conditioning unit, and follow the
/// requests already sent. Maintenance staff can also move a request along.
class FacilityRequestScreen extends StatefulWidget {
  final FacilityKind kind;
  final FacilityRepository? repository;
  const FacilityRequestScreen({super.key, required this.kind, this.repository});

  @override
  State<FacilityRequestScreen> createState() => _FacilityRequestScreenState();
}

class _FacilityRequestScreenState extends State<FacilityRequestScreen> {
  late final FacilityRepository _repo = widget.repository ?? FacilityRepository();
  final _desc = TextEditingController();
  final _loc = TextEditingController();
  List<FacilityUnit> _units = const [];
  List<FacilityRequest> _requests = const [];
  String? _unitId;
  bool _urgent = false;
  bool _saving = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _desc.dispose();
    _loc.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([_repo.units(widget.kind), _repo.requests(widget.kind)]);
      if (!mounted) return;
      setState(() {
        _units = r[0] as List<FacilityUnit>;
        _requests = r[1] as List<FacilityRequest>;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    final isAr = context.isArabic;
    if (_unitId == null && _desc.text.trim().isEmpty) {
      setState(() => _error = isAr ? 'اختار الوحدة أو اكتب المشكلة' : 'Choose a unit or describe the problem');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _repo.create(kind: widget.kind, unitId: _unitId, location: _loc.text, description: _desc.text, urgent: _urgent);
      _desc.clear();
      _loc.clear();
      _unitId = null;
      _urgent = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(isAr ? 'تم إرسال الطلب' : 'Request sent')));
      }
      await _load();
    } catch (_) {
      if (mounted) setState(() => _error = isAr ? 'مفيش اتصال. حاول تاني.' : 'No connection. Try again.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _move(FacilityRequest r, String status) async {
    try {
      await _repo.setStatus(r.id, status);
      await _load();
    } catch (_) {}
  }

  String _statusLabel(String s, bool isAr) => switch (s) {
        'done' => isAr ? 'تم' : 'Done',
        'in_progress' => isAr ? 'جاري' : 'In progress',
        _ => isAr ? 'جديد' : 'New',
      };

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final isForklift = widget.kind == FacilityKind.forklift;
    final user = context.read<AuthCubit>().currentUser;
    final canHandle = user != null &&
        (user.role.isMaintenanceLead || user.role == UserRole.maintenanceTech || user.role == UserRole.plantManager);
    final title = isForklift ? (isAr ? 'طلب فورك ليفت' : 'Forklift request') : (isAr ? 'صيانة تكييف' : 'AC maintenance');

    return Scaffold(
      backgroundColor: colors.bg,
      bottomNavigationBar: StickyActionBar(
        primary: AppButton.primary(
          key: const Key('facility_send'),
          label: isAr ? 'إرسال' : 'Send',
          icon: Icons.send_rounded,
          large: true,
          expanded: true,
          loading: _saving,
          onPressed: _saving ? null : _send,
        ),
      ),
      body: Column(children: [
        ScreenHeader.compact(title: title),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(AppSpace.sm), children: [
            SectionHeader(
                title: isForklift ? (isAr ? 'أنهي فورك ليفت؟' : 'Which forklift?') : (isAr ? 'أنهي تكييف؟' : 'Which AC unit?')),
            const SizedBox(height: AppSpace.xs),
            DropdownButtonFormField<String>(
              key: const Key('facility_unit'),
              initialValue: _unitId,
              isExpanded: true,
              hint: Text(isAr ? 'اختار من القائمة' : 'Choose from the list'),
              items: [for (final u in _units) DropdownMenuItem(value: u.id, child: Text(u.label, overflow: TextOverflow.ellipsis))],
              onChanged: _saving ? null : (v) => setState(() => _unitId = v),
            ),
            const SizedBox(height: AppSpace.sm),
            TextField(
              controller: _loc,
              enabled: !_saving,
              decoration: InputDecoration(hintText: isAr ? 'المكان (لو مش في القائمة)' : 'Place (if not in the list)'),
            ),
            const SizedBox(height: AppSpace.sm),
            SectionHeader(title: isAr ? 'المشكلة' : 'Problem'),
            const SizedBox(height: AppSpace.xs),
            TextField(
              key: const Key('facility_desc'),
              controller: _desc,
              enabled: !_saving,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(hintText: isAr ? 'اكتب باختصار' : 'Write a few words'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(isAr ? 'مستعجل' : 'Urgent', style: AppText.label(context)),
              value: _urgent,
              onChanged: _saving ? null : (v) => setState(() => _urgent = v),
            ),
            if (_error != null) Text(_error!, style: AppText.caption(context, color: colors.danger)),
            const SizedBox(height: AppSpace.sm),
            SectionHeader(title: isAr ? 'الطلبات السابقة' : 'Previous requests'),
            const SizedBox(height: AppSpace.xs),
            if (_loading)
              const LoadingView(itemCount: 2)
            else if (_requests.isEmpty)
              AppCard(child: EmptyView(compact: true, icon: Icons.inbox_outlined, title: isAr ? 'مفيش طلبات' : 'No requests'))
            else
              for (final r in _requests) ...[
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: Text(
                          _units.where((u) => u.id == r.unitId).map((u) => u.label).firstOrNull ??
                              (r.locationText.isEmpty ? '—' : r.locationText),
                          style: AppText.label(context),
                        ),
                      ),
                      if (r.urgent) Icon(Icons.priority_high_rounded, color: colors.danger),
                      StatusChip(
                        label: _statusLabel(r.status, isAr),
                        fg: r.status == 'done' ? colors.success : colors.warning,
                        bg: (r.status == 'done' ? colors.success : colors.warning).withValues(alpha: 0.12),
                        icon: r.status == 'done' ? Icons.check_rounded : Icons.schedule_rounded,
                        compact: true,
                      ),
                    ]),
                    if (r.description.isNotEmpty) Text(r.description, style: AppText.caption(context, color: colors.inkMuted)),
                    if (canHandle && r.status != 'done')
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Wrap(spacing: AppSpace.sm, children: [
                          if (r.status == 'open')
                            AppButton.tonal(label: isAr ? 'ابدأ' : 'Start', onPressed: () => _move(r, 'in_progress')),
                          AppButton.tonal(label: isAr ? 'تم' : 'Done', onPressed: () => _move(r, 'done')),
                        ]),
                      ),
                  ]),
                ),
                const SizedBox(height: AppSpace.xs),
              ],
          ]),
        ),
      ]),
    );
  }
}

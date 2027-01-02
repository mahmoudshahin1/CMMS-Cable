import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../core/auth/people_names.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/departments/department_catalog.dart';
import '../../../../core/design/app_typography.dart';
import '../../../../core/design/cmms_colors.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../../../core/errors/friendly_error.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../auth/presentation/cubit/auth_cubit.dart';
import '../../../flows/flow_trail_card.dart';
import '../../data/request_repository.dart';
import '../../domain/models/request_models.dart';
import '../widgets/request_fields.dart';

/// Where one request stands, the step that is waiting, and what happened so far.
class RequestDetailScreen extends StatefulWidget {
  final String requestId;
  final RequestRepository repository;
  const RequestDetailScreen({super.key, required this.requestId, this.repository = const RequestRepository()});

  @override
  State<RequestDetailScreen> createState() => _RequestDetailScreenState();
}

class _RequestDetailScreenState extends State<RequestDetailScreen> {
  RequestItem? _item;
  RequestFlow? _flow;
  List<RequestEvent> _events = const [];
  List<String> _files = const [];
  bool _mine = false;
  bool _busy = false;

  /// A flow's answer changes nothing in the request itself.
  int _loads = 0;
  Object? _loadError;
  String? _error;
  String? _route;
  final _note = TextEditingController();
  final _comment = TextEditingController();
  Map<String, String> _data = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    _comment.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final (detail, flows) = await (widget.repository.detail(widget.requestId), widget.repository.flows()).wait;
      if (!mounted) return;
      if (detail == null) return Navigator.of(context).pop();
      setState(() {
        _loads++;
        _item = detail.item;
        _events = detail.events;
        _files = detail.files;
        _mine = detail.mine;
        _flow = flows.where((f) => f.id == detail.item.flowId).firstOrNull;
        _loadError = null;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  Future<void> _run(Future<void> Function() work) async {
    setState(() => (_busy = true, _error = null));
    try {
      await work();
      _note.clear();
      _route = null;
      _data = {};
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e, context.isArabic));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _act(String action, List<RequestField> asked, RequestStep step) {
    final isAr = context.isArabic;
    if (action == 'next') {
      final gap = firstUnanswered(asked, _data);
      if (step.asksRoute && _route == null) {
        return setState(() => _error = isAr ? 'اختار: جوه ولا بره؟' : 'Choose inside or outside');
      }
      if (gap != null) return setState(() => _error = '${isAr ? 'كمّل' : 'Fill in'}: ${gap.label(isAr)}');
    } else if (_note.text.trim().isEmpty) {
      return setState(() => _error = isAr ? 'اكتب السبب في الملاحظة الأول' : 'Write the reason in the note first');
    }
    _run(() => widget.repository.act(_item!, action, note: _note.text, route: _route, data: _data));
  }

  Future<void> _sendComment() async {
    final text = _comment.text.trim();
    if (text.isEmpty) return;
    await _run(() async {
      await widget.repository.act(_item!, 'comment', note: text);
      _comment.clear();
    });
  }

  Future<void> _cancel() async {
    final isAr = context.isArabic;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isAr ? 'تلغي الطلب؟' : 'Cancel this request?'),
        content: Text(isAr ? 'مش هينفع يرجع تاني.' : 'It cannot be brought back.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(isAr ? 'لأ' : 'No')),
          TextButton(
            key: const Key('request_cancel_yes'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isAr ? 'أيوه، الغيه' : 'Yes, cancel it'),
          ),
        ],
      ),
    );
    if (sure == true) await _run(() => widget.repository.act(_item!, 'cancel'));
  }

  Future<void> _addPhoto() async {
    final photo = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 70, maxWidth: 1600);
    if (photo != null) await _run(() => widget.repository.addPhoto(_item!.id, photo.path));
  }

  void _showFile(String path) => showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          child: FutureBuilder<List<int>>(
            future: widget.repository.file(path),
            builder: (context, s) => s.hasData
                ? InteractiveViewer(child: Image.memory(Uint8List.fromList(s.data!)))
                : SizedBox(
                    height: 160,
                    child: Center(
                      child: s.hasError ? Text(friendlyError(s.error!, context.isArabic)) : const CircularProgressIndicator(),
                    ),
                  ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isAr = context.isArabic;
    final item = _item, flow = _flow;
    if (item == null || flow == null) {
      return Scaffold(
        backgroundColor: colors.bg,
        body: Column(children: [
          ScreenHeader.compact(title: isAr ? 'الطلب' : 'Request'),
          Expanded(
            child: _loadError == null
                ? const LoadingView(itemCount: 3)
                : ErrorView(message: friendlyError(_loadError!, isAr), onRetry: _load),
          ),
        ]),
      );
    }
    final steps = flow.stepsFor(item.route);
    final at = item.status == 'done' ? steps.length : steps.indexWhere((s) => s.id == item.stepId);
    final step = item.isOpen && at >= 0 ? steps[at] : null;
    final sender = item.createdBy;
    final canCancel = item.isOpen &&
        (AppConfig.instance.isAdmin || (sender != null && sender == context.read<AuthCubit>().currentUser?.id));
    final asked = [for (final f in flow.fields) if (step != null && f.step == step.code) f];
    String when(DateTime t) => '${t.day}/${t.month}  ${TimeOfDay.fromDateTime(t).format(context)}';
    String actionText(RequestEvent e) => switch (e.action) {
          'created' => isAr ? 'بعت الطلب' : 'sent the request',
          'next' => isAr ? 'خلّص: ${e.stepName}' : 'finished: ${e.stepName}',
          'back' => isAr ? 'رجّع من: ${e.stepName}' : 'sent back: ${e.stepName}',
          'reject' => isAr ? 'رفض' : 'rejected',
          'cancel' => isAr ? 'لغى الطلب' : 'cancelled',
          _ => isAr ? 'كتب' : 'wrote',
        };

    return Scaffold(
      backgroundColor: colors.bg,
      bottomNavigationBar: _mine && step != null
          ? StickyActionBar(
              secondary: AppButton.tonal(
                label: isAr ? 'ارفض' : 'Reject',
                large: true,
                expanded: true,
                onPressed: _busy ? null : () => _act('reject', asked, step),
              ),
              primary: AppButton.primary(
                key: const Key('request_next'),
                label: step.actor == 'department_engineer' ? (isAr ? 'موافق' : 'Approve') : (isAr ? 'تم، كمّل' : 'Done'),
                icon: Icons.check_rounded,
                large: true,
                expanded: true,
                loading: _busy,
                onPressed: _busy ? null : () => _act('next', asked, step),
              ),
            )
          : null,
      body: Column(children: [
        ScreenHeader.compact(title: item.title, subtitle: '${item.code} · ${flow.name(isAr)}'),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(padding: const EdgeInsets.all(AppSpace.sm), children: [
              AppCard(
                child: Column(children: [
                  for (var i = 0; i < steps.length; i++)
                    _StepRow(name: steps[i].name(isAr), number: i + 1, done: i < at, current: i == at, last: i == steps.length - 1),
                  if (!item.isOpen && item.status != 'done')
                    Text(
                      item.status == 'rejected' ? (isAr ? 'الطلب اترفض' : 'Rejected') : (isAr ? 'الطلب اتلغى' : 'Cancelled'),
                      style: AppText.heading(context, color: colors.danger),
                    ),
                ]),
              ),
              const SizedBox(height: AppSpace.sm),
              FlowTrailCard(subject: 'request', subjectId: item.id, revision: _loads, onAnswered: _load),
              if (_mine && step != null) ...[
                const SizedBox(height: AppSpace.sm),
                SectionHeader(title: isAr ? 'الخطوة دي عليك' : 'Your turn'),
                const SizedBox(height: AppSpace.xs),
                if (step.asksRoute)
                  IntrinsicHeight(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      for (final (value, icon, label) in [
                        ('inside', Icons.precision_manufacturing_rounded, isAr ? 'هيتعمل جوه' : 'Make inside'),
                        ('outside', Icons.shopping_cart_rounded, isAr ? 'طلب من بره' : 'Order outside'),
                      ]) ...[
                        if (value == 'outside') const SizedBox(width: AppSpace.xs),
                        Expanded(
                          child: ChoiceTile(
                            key: Key('route_$value'),
                            icon: icon,
                            label: label,
                            selected: _route == value,
                            onTap: () => setState(() => _route = value),
                          ),
                        ),
                      ],
                    ]),
                  ),
                RequestFieldInputs(fields: asked, values: _data, onChanged: (k, v) => setState(() => _data[k] = v)),
                const SizedBox(height: AppSpace.sm),
                TextField(
                  controller: _note,
                  decoration: InputDecoration(
                    hintText: step.noteRequired ? (isAr ? 'ملاحظة (مطلوبة)' : 'Note (required)') : (isAr ? 'ملاحظة' : 'Note'),
                  ),
                ),
                if (at > 0)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: AppButton.text(
                      label: isAr ? 'رجّعه خطوة' : 'Send back a step',
                      icon: Icons.undo_rounded,
                      onPressed: _busy ? null : () => _act('back', asked, step),
                    ),
                  ),
              ],
              if (_error != null) Text(_error!, style: AppText.body(context, color: colors.danger)),
              const SizedBox(height: AppSpace.sm),
              SectionHeader(title: isAr ? 'بيانات الطلب' : 'Details'),
              const SizedBox(height: AppSpace.xs),
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (item.machineId != null) KeyValueRow(label: isAr ? 'الماكينة' : 'Machine', value: item.machineId!),
                  if (item.department != null)
                    KeyValueRow(label: isAr ? 'القسم' : 'Department', value: DepartmentCatalog.labelFor(item.department!, isArabic: isAr)),
                  if (item.route != null)
                    KeyValueRow(label: isAr ? 'هيتعمل فين' : 'Made where',
                        value: item.route == 'inside' ? (isAr ? 'جوه في الورشة' : 'Workshop') : (isAr ? 'طلب خارجي' : 'Outside')),
                  for (final f in flow.fields)
                    if ('${item.data[f.key] ?? ''}'.isNotEmpty) KeyValueRow(label: f.label(isAr), value: '${item.data[f.key]}'),
                  if (item.description.isNotEmpty) Text(item.description, style: AppText.body(context)),
                  Wrap(spacing: AppSpace.xs, children: [
                    for (var i = 0; i < _files.length; i++)
                      ActionChip(
                        avatar: const Icon(Icons.image_rounded, size: AppIconSize.sm),
                        label: Text('${isAr ? 'صورة' : 'File'} ${i + 1}'),
                        onPressed: _files[i].endsWith('.pdf') ? null : () => _showFile(_files[i]),
                      ),
                    ActionChip(
                      avatar: const Icon(Icons.add_a_photo_rounded, size: AppIconSize.sm),
                      label: Text(isAr ? 'صورة جديدة' : 'Add a photo'),
                      onPressed: _busy ? null : _addPhoto,
                    ),
                  ]),
                ]),
              ),
              const SizedBox(height: AppSpace.sm),
              SectionHeader(title: isAr ? 'اللي حصل' : 'History'),
              const SizedBox(height: AppSpace.xs),
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final e in _events)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: AppSpace.xxs),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${e.actor.isEmpty ? PeopleNames.unknown(isAr) : e.actor} ${actionText(e)}', style: AppText.label(context)),
                        Text(when(e.at), style: AppText.caption(context, color: colors.inkMuted)),
                        if (e.note.isNotEmpty) Text(e.note, style: AppText.body(context)),
                      ]),
                    ),
                  Row(children: [
                    Expanded(
                      child: TextField(
                        key: const Key('request_comment'),
                        controller: _comment,
                        minLines: 1,
                        maxLines: 3,
                        decoration: InputDecoration(hintText: isAr ? 'اكتب رد' : 'Write a comment'),
                      ),
                    ),
                    IconButton(
                      key: const Key('request_comment_send'),
                      tooltip: isAr ? 'ابعت' : 'Send',
                      onPressed: _busy ? null : _sendComment,
                      icon: Icon(Icons.send_rounded, color: colors.brand),
                    ),
                  ]),
                ]),
              ),
              if (canCancel)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AppButton.text(
                    key: const Key('request_cancel'),
                    label: isAr ? 'الغي الطلب' : 'Cancel the request',
                    icon: Icons.close_rounded,
                    onPressed: _busy ? null : _cancel,
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _StepRow extends StatelessWidget {
  final String name;
  final int number;
  final bool done;
  final bool current;
  final bool last;
  const _StepRow({required this.name, required this.number, required this.done, required this.current, required this.last});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final tone = done ? colors.success : (current ? colors.brand : colors.inkMuted);
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Column(children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done || current ? tone : null,
              border: Border.all(color: tone, width: 1.5),
            ),
            child: done
                ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                : Text('$number', style: AppText.caption(context, color: current ? Colors.white : tone)),
          ),
          if (!last) Expanded(child: Container(width: 2, color: done ? colors.success : colors.border)),
        ]),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 3, bottom: AppSpace.sm),
            child: Text(name, style: AppText.label(context, color: done || current ? colors.ink : colors.inkMuted)),
          ),
        ),
      ]),
    );
  }
}

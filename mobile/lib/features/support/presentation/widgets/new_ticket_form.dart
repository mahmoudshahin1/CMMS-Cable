import 'package:flutter/material.dart';
import '../../../../core/design/cmms_colors.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/widgets/c_kit.dart';
import '../cubit/support_cubit.dart';

class NewTicketForm extends StatefulWidget {
  final VoidCallback? onSubmitted;

  const NewTicketForm({super.key, this.onSubmitted});

  @override
  State<NewTicketForm> createState() => _NewTicketFormState();
}

class _NewTicketFormState extends State<NewTicketForm> {
  static const _categories = [
    ('app', 'support_cat_app'),
    ('equipment', 'support_cat_equipment'),
    ('safety', 'support_cat_safety'),
    ('work_environment', 'support_cat_work_environment'),
    ('colleague', 'support_cat_colleague'),
    ('other', 'support_cat_other'),
  ];

  String _kind = 'message';
  String? _category;
  final _subjectController = TextEditingController();
  final _bodyController = TextEditingController();

  @override
  void dispose() {
    _subjectController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final ok = await context.read<SupportCubit>().submit(
      kind: _kind,
      category: _kind == 'complaint' ? _category : null,
      subject: _subjectController.text,
      body: _bodyController.text,
    );
    if (ok && mounted) {
      _subjectController.clear();
      _bodyController.clear();
      setState(() => _category = null);
      widget.onSubmitted?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SupportCubit, SupportState>(
      builder: (context, state) {
        return CCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (state.offline) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: CmmsColors.of(context).info.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.wifi_off_rounded,
                        color: CmmsColors.of(context).info,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          context.tr('support_offline_notice'),
                          style: TextStyle(
                            color: cTitleColor(context),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              CSectionTitle(context.tr('support_kind_label')),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                children: [
                  CChip(
                    label: context.tr('support_kind_message'),
                    icon: Icons.mail_outline_rounded,
                    selected: _kind == 'message',
                    onTap: () => setState(() {
                      _kind = 'message';
                      _category = null;
                    }),
                  ),
                  CChip(
                    label: context.tr('support_kind_complaint'),
                    icon: Icons.report_problem_outlined,
                    selected: _kind == 'complaint',
                    selectedColor: CmmsColors.of(context).danger,
                    onTap: () => setState(() => _kind = 'complaint'),
                  ),
                ],
              ),
              if (_kind == 'complaint') ...[
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _category,
                  decoration: cInputDecoration(
                    context,
                    label: context.tr('support_category_label'),
                    hint: context.tr('support_category_hint'),
                    prefixIcon: Icons.category_outlined,
                  ),
                  items: _categories
                      .map(
                        (e) => DropdownMenuItem(
                          value: e.$1,
                          child: Text(context.tr(e.$2)),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _category = v),
                ),
              ],
              const SizedBox(height: 14),
              TextField(
                controller: _subjectController,
                maxLength: 120,
                decoration: cInputDecoration(
                  context,
                  label: context.tr('support_subject_label'),
                  hint: context.tr('support_subject_hint'),
                  prefixIcon: Icons.subject_rounded,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _bodyController,
                maxLines: 5,
                maxLength: 4000,
                decoration: cInputDecoration(
                  context,
                  label: context.tr('support_body_label'),
                  hint: context.tr('support_body_hint'),
                ),
              ),
              if (state.errorKey != null && !state.offline) ...[
                const SizedBox(height: 8),
                Text(
                  context.tr(state.errorKey!),
                  style: TextStyle(
                    color: CmmsColors.of(context).danger,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              CGradientButton(
                label: context.tr('support_submit'),
                icon: Icons.send_rounded,
                loading: state.submitting,
                onPressed: (state.offline || state.submitting) ? null : _submit,
              ),
            ],
          ),
        );
      },
    );
  }
}

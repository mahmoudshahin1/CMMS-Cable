import 'package:flutter/material.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';

/// Action card section for Line Operator or Production Supervisor to execute
/// the test run check phase with 3 outcomes: Fixed, Needs Follow-up, or Not Fixed.
class ActionCardOperatorTestRunSection extends StatefulWidget {
  final bool isProcessing;
  final bool hideActionButtons;
  final String? selectedOutcome;
  final ValueChanged<String>? onOutcomeChanged;
  final TextEditingController? notesController;
  final bool showValidationError;
  final void Function(String outcome, String? comments) onConfirmTestRun;

  const ActionCardOperatorTestRunSection({
    super.key,
    required this.isProcessing,
    this.hideActionButtons = false,
    this.selectedOutcome,
    this.onOutcomeChanged,
    this.notesController,
    this.showValidationError = false,
    required this.onConfirmTestRun,
  });

  @override
  State<ActionCardOperatorTestRunSection> createState() =>
      _ActionCardOperatorTestRunSectionState();
}

class _ActionCardOperatorTestRunSectionState
    extends State<ActionCardOperatorTestRunSection> {
  String _localOutcome = 'fixed';
  final _localNotesController = TextEditingController();
  bool _localValidationError = false;

  String get _selectedOutcome => widget.selectedOutcome ?? _localOutcome;
  TextEditingController get _notesController =>
      widget.notesController ?? _localNotesController;
  bool get _showValidationError =>
      widget.hideActionButtons ? widget.showValidationError : _localValidationError;

  @override
  void dispose() {
    _localNotesController.dispose();
    super.dispose();
  }

  void _submit() {
    final notes = _notesController.text.trim();
    if (_selectedOutcome != 'fixed' && notes.isEmpty) {
      setState(() => _localValidationError = true);
      return;
    }
    setState(() => _localValidationError = false);
    widget.onConfirmTestRun(_selectedOutcome, notes.isNotEmpty ? notes : null);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppButton.danger(
          key: const Key('fault_back_btn'),
          label: context.isArabic ? 'العطل رجع' : 'The fault is back',
          icon: Icons.replay_rounded,
          expanded: true,
          onPressed: widget.isProcessing
              ? null
              : () {
                  final typed = _notesController.text.trim();
                  widget.onConfirmTestRun(
                    'not_fixed',
                    typed.isNotEmpty ? typed : (context.isArabic ? 'العطل رجع' : 'The fault is back'),
                  );
                },
        ),
        const SizedBox(height: 12),
        Text(
          context.tr('cwo_hs_test_prompt'),
          style: TextStyle(color: cMutedColor(context), fontSize: 12.5),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _buildOutcomeOption(
              label: context.tr('cwo_hs_outcome_fixed'),
              outcomeKey: 'fixed',
              color: CmmsColors.of(context).success,
              icon: Icons.check_circle_outline_rounded,
            ),
            const SizedBox(width: 8),
            _buildOutcomeOption(
              label: context.tr('cwo_hs_outcome_followup'),
              outcomeKey: 'needs_followup',
              color: CmmsColors.of(context).warning,
              icon: Icons.sync_problem_rounded,
            ),
            const SizedBox(width: 8),
            _buildOutcomeOption(
              label: context.tr('cwo_hs_outcome_notfixed'),
              outcomeKey: 'not_fixed',
              color: CmmsColors.of(context).danger,
              icon: Icons.cancel_outlined,
            ),
          ],
        ),
        if (_selectedOutcome != 'fixed') ...[
          const SizedBox(height: 12),
          TextFormField(
            controller: _notesController,
            maxLines: 2,
            enabled: !widget.isProcessing,
            style: TextStyle(color: cTitleColor(context), fontSize: 13),
            decoration:
                cInputDecoration(
                  context,
                  label: context.tr('cwo_hs_notes_label'),
                  hint: _selectedOutcome == 'needs_followup'
                      ? context.tr('cwo_hs_notes_hint_followup')
                      : context.tr('cwo_hs_notes_hint_notfixed'),
                ).copyWith(
                  errorText: _showValidationError
                      ? context.tr('cwo_hs_notes_required')
                      : null,
                  labelStyle: TextStyle(
                    color: _showValidationError
                        ? CmmsColors.of(context).danger
                        : cMutedColor(context),
                    fontSize: 12,
                  ),
                ),
          ),
        ],
        if (!widget.hideActionButtons) ...[
          const SizedBox(height: 14),
          CGradientButton(
            label: widget.isProcessing
                ? context.tr('cwo_hs_submitting')
                : _buttonLabel(context),
            icon: _buttonIcon,
            solidColor: _selectedOutcome == 'fixed' ? null : _buttonColor,
            loading: widget.isProcessing,
            onPressed: _submit,
          ),
        ],
      ],
    );
  }

  Color get _buttonColor {
    switch (_selectedOutcome) {
      case 'needs_followup':
        return CmmsColors.of(context).warning;
      case 'not_fixed':
        return CmmsColors.of(context).danger;
      case 'fixed':
      default:
        return CmmsColors.of(context).success;
    }
  }

  IconData get _buttonIcon {
    switch (_selectedOutcome) {
      case 'needs_followup':
        return Icons.reply_rounded;
      case 'not_fixed':
        return Icons.close_rounded;
      case 'fixed':
      default:
        return Icons.fact_check_rounded;
    }
  }

  String _buttonLabel(BuildContext context) {
    switch (_selectedOutcome) {
      case 'needs_followup':
        return context.tr('cwo_hs_btn_followup');
      case 'not_fixed':
        return context.tr('cwo_hs_btn_notfixed');
      case 'fixed':
      default:
        return context.tr('cwo_hs_btn_fixed');
    }
  }

  Widget _buildOutcomeOption({
    required String label,
    required String outcomeKey,
    required Color color,
    required IconData icon,
  }) {
    final isSelected = _selectedOutcome == outcomeKey;
    return Expanded(
      child: Material(
        color: isSelected ? color : cFieldColor(context),
        borderRadius: BorderRadius.circular(30),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.isProcessing
              ? null
              : () {
                  if (widget.onOutcomeChanged != null) {
                    widget.onOutcomeChanged!(outcomeKey);
                  } else {
                    setState(() {
                      _localOutcome = outcomeKey;
                      _localValidationError = false;
                    });
                  }
                },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 16, color: isSelected ? Colors.white : color),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: isSelected ? Colors.white : cTitleColor(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

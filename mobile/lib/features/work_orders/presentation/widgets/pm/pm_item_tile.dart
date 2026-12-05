import 'package:flutter/material.dart';
import '../../../../../core/design/cmms_colors.dart';

import '../../../../../core/utils/bidi_text.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../data/pm_repository.dart';

class PmItemTile extends StatefulWidget {
  final PmItem item;
  final PmReading? reading;
  final String workOrderId;
  final bool enabled;
  final ValueChanged<PmReading> onSaved;

  const PmItemTile({
    super.key,
    required this.item,
    required this.reading,
    required this.workOrderId,
    required this.enabled,
    required this.onSaved,
  });

  @override
  State<PmItemTile> createState() => _PmItemTileState();
}

class _PmItemTileState extends State<PmItemTile> {
  late final TextEditingController _numController;
  late final TextEditingController _commentController;
  final FocusNode _commentFocus = FocusNode();

  bool? _localPass;
  double? _localNumeric;
  bool _isException = false;
  bool _needsCommentError = false;

  @override
  void initState() {
    super.initState();
    _localNumeric = widget.reading?.numericValue;
    _localPass = widget.reading?.pass;
    _isException = widget.reading?.isException ?? false;
    _numController = TextEditingController(
      text: _localNumeric != null ? _formatNum(_localNumeric!) : '',
    );
    _commentController = TextEditingController(
      text: widget.reading?.comment ?? '',
    );
  }

  @override
  void didUpdateWidget(covariant PmItemTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reading != widget.reading && widget.reading != null) {
      _localNumeric = widget.reading!.numericValue;
      _localPass = widget.reading!.pass;
      _isException = widget.reading!.isException;
      final numText = _localNumeric != null ? _formatNum(_localNumeric!) : '';
      if (_numController.text != numText) {
        _numController.text = numText;
      }
      final cText = widget.reading!.comment ?? '';
      if (_commentController.text != cText) {
        _commentController.text = cText;
      }
    }
  }

  @override
  void dispose() {
    _numController.dispose();
    _commentController.dispose();
    _commentFocus.dispose();
    super.dispose();
  }

  String _formatNum(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  String _limitRangeText() {
    final min = widget.item.minValue;
    final max = widget.item.maxValue;
    if (min == null || max == null) return '';
    final unit = widget.item.unit?.isNotEmpty == true
        ? ' ${widget.item.unit}'
        : '';
    return '${_formatNum(min)}–${_formatNum(max)}$unit';
  }

  void _emitIfValid({bool requestCommentFocusIfException = false}) {
    final comment = _commentController.text.trim();
    if (widget.item.itemType == PmItemType.numeric) {
      if (_localNumeric == null) return;
      final exc = isPmException(widget.item, value: _localNumeric);
      setState(() {
        _isException = exc;
        _needsCommentError = exc && comment.isEmpty;
      });
      if (exc && comment.isEmpty) {
        if (requestCommentFocusIfException) {
          _commentFocus.requestFocus();
        }
        return;
      }
      widget.onSaved(
        PmReading(
          workOrderId: widget.workOrderId,
          itemId: widget.item.id,
          numericValue: _localNumeric,
          comment: comment.isEmpty ? null : comment,
          isException: exc,
          recordedAt: DateTime.now(),
        ),
      );
    } else {
      if (_localPass == null) return;
      final exc = isPmException(widget.item, pass: _localPass);
      setState(() {
        _isException = exc;
        _needsCommentError = exc && comment.isEmpty;
      });
      if (exc && comment.isEmpty) {
        if (requestCommentFocusIfException) {
          _commentFocus.requestFocus();
        }
        return;
      }
      widget.onSaved(
        PmReading(
          workOrderId: widget.workOrderId,
          itemId: widget.item.id,
          pass: _localPass,
          comment: comment.isEmpty ? null : comment,
          isException: exc,
          recordedAt: DateTime.now(),
        ),
      );
    }
  }

  void _onNumericChanged(String raw) {
    final normalized = normalizeNumericInput(raw);
    final parsed = double.tryParse(normalized);
    setState(() {
      _localNumeric = parsed;
      _isException = parsed != null && isPmException(widget.item, value: parsed);
    });
    if (parsed != null) {
      _emitIfValid(requestCommentFocusIfException: _isException);
    }
  }

  void _onPassSelected(bool pass) {
    if (!widget.enabled) return;
    setState(() {
      _localPass = pass;
      _isException = !pass;
    });
    _emitIfValid(requestCommentFocusIfException: !pass);
  }

  @override
  Widget build(BuildContext context) {
    final isArabic = Directionality.of(context) == TextDirection.rtl;
    final hasReading = widget.reading != null;
    final borderColor = _isException
        ? CmmsColors.of(context).danger
        : hasReading
        ? CmmsColors.of(context).success.withValues(alpha: 0.45)
        : cMutedColor(context).withValues(alpha: 0.25);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _isException
            ? CmmsColors.of(context).danger.withValues(alpha: 0.06)
            : cFieldColor(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: borderColor,
          width: _isException ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        widget.item.label(isArabic),
                        style: TextStyle(
                          color: cTitleColor(context),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (widget.item.isRequired)
                      Text(
                        ' *',
                        style: TextStyle(
                          color: CmmsColors.of(context).danger,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                  ],
                ),
              ),
              if (_isException)
                CStatusPill(label: 'استثناء', color: CmmsColors.of(context).danger)
              else if (hasReading)
                Icon(
                  Icons.check_circle_rounded,
                  size: 18,
                  color: CmmsColors.of(context).success,
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (widget.item.itemType == PmItemType.numeric) ...[
            Directionality(
              textDirection: TextDirection.ltr,
              child: TextField(
                key: Key('pm_num_${widget.item.id}'),
                controller: _numController,
                enabled: widget.enabled,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                textDirection: TextDirection.ltr,
                textAlign: isArabic ? TextAlign.end : TextAlign.start,
                onChanged: _onNumericChanged,
                style: TextStyle(
                  color: _isException ? CmmsColors.of(context).danger : cTitleColor(context),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
                decoration: cInputDecoration(context, hint: '0').copyWith(
                  suffixText: widget.item.unit?.isNotEmpty == true
                      ? ' ${widget.item.unit}'
                      : null,
                  suffixStyle: TextStyle(
                    color: cMutedColor(context),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            if (_limitRangeText().isNotEmpty) ...[
              const SizedBox(height: 5),
              Row(
                children: [
                  Text(
                    isArabic ? 'الحد: ' : 'Limit: ',
                    style: TextStyle(
                      color: cMutedColor(context),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    _limitRangeText(),
                    key: Key('pm_limit_${widget.item.id}'),
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      color: cMutedColor(context),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ] else ...[
            Row(
              children: [
                Expanded(
                  child: _PassFailButton(
                    key: Key('pm_pass_${widget.item.id}'),
                    label: 'سليم',
                    icon: Icons.check_circle_outline_rounded,
                    selected: _localPass == true,
                    activeColor: CmmsColors.of(context).success,
                    enabled: widget.enabled,
                    onTap: () => _onPassSelected(true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _PassFailButton(
                    key: Key('pm_fail_${widget.item.id}'),
                    label: 'عيب',
                    icon: Icons.warning_amber_rounded,
                    selected: _localPass == false,
                    activeColor: CmmsColors.of(context).danger,
                    enabled: widget.enabled,
                    onTap: () => _onPassSelected(false),
                  ),
                ),
              ],
            ),
          ],
          if (_isException || _commentController.text.isNotEmpty) ...[
            const SizedBox(height: 8),
            TextField(
              key: Key('pm_comment_${widget.item.id}'),
              controller: _commentController,
              focusNode: _commentFocus,
              enabled: widget.enabled,
              textDirection: textDirectionFor(_commentController.text),
              minLines: 1,
              maxLines: 3,
              onChanged: (_) => _emitIfValid(),
              style: TextStyle(color: cTitleColor(context), fontSize: 13),
              decoration: cInputDecoration(
                context,
                label: _isException ? 'ملاحظة الاستثناء (إجباري)' : 'ملاحظة',
                hint: 'اشرح سبب الخروج عن الحد المسموح…',
              ).copyWith(
                errorText: _needsCommentError
                    ? 'الملاحظة مطلوبة لتسجيل الاستثناء'
                    : null,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PassFailButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final Color activeColor;
  final bool enabled;
  final VoidCallback onTap;

  const _PassFailButton({
    super.key,
    required this.label,
    required this.icon,
    required this.selected,
    required this.activeColor,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: selected
              ? activeColor.withValues(alpha: 0.14)
              : cCardColor(context),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? activeColor
                : cMutedColor(context).withValues(alpha: 0.25),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 17,
              color: selected ? activeColor : cMutedColor(context),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: selected ? activeColor : cTitleColor(context),
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

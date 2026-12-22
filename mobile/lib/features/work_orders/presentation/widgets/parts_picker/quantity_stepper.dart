import 'package:flutter/material.dart';
import '../../../../../core/design/cmms_colors.dart';
import 'package:flutter/services.dart';

import '../../../../../core/utils/digits.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../domain/models/spare_part_model.dart';

class QuantityStepper extends StatefulWidget {
  final double value;
  final bool isPiece;
  final ValueChanged<double> onChanged;

  const QuantityStepper({
    super.key,
    required this.value,
    required this.isPiece,
    required this.onChanged,
  });

  @override
  State<QuantityStepper> createState() => _QuantityStepperState();
}

class _QuantityStepperState extends State<QuantityStepper> {
  late final TextEditingController _controller;

  String _format(double v) => v.isNaN ? '' : formatQuantity(v);

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _format(widget.value));
  }

  @override
  void didUpdateWidget(covariant QuantityStepper oldWidget) {
    super.didUpdateWidget(oldWidget);
    final parsed = double.tryParse(normalizeDigits(_controller.text));
    if (parsed != widget.value && !widget.value.isNaN) {
      _controller.text = _format(widget.value);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _step(double delta) {
    final base = widget.value.isNaN ? 0.0 : widget.value;
    final next = (base + delta).clamp(1.0, 99999.0);
    final normalized = widget.isPiece ? next.roundToDouble() : next;
    _controller.text = _format(normalized);
    widget.onChanged(normalized);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _StepBtn(
          icon: Icons.remove_rounded,
          onTap: () => _step(-1),
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: 64,
          height: 36,
          child: TextField(
            controller: _controller,
            textAlign: TextAlign.center,
            keyboardType: TextInputType.numberWithOptions(
              decimal: !widget.isPiece,
            ),
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                widget.isPiece
                    ? RegExp(r'[0-9٠-٩۰-۹]')
                    : RegExp(r'[0-9٠-٩۰-۹.٫]'),
              ),
            ],
            style: TextStyle(
              color: cTitleColor(context),
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
            decoration: InputDecoration(
              filled: true,
              fillColor: cFieldColor(context),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 6,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (raw) {
              final trimmed = normalizeDigits(raw);
              if (trimmed.isEmpty) {
                widget.onChanged(0);
                return;
              }
              final parsed = double.tryParse(trimmed);
              widget.onChanged(parsed ?? 0);
            },
          ),
        ),
        const SizedBox(width: 6),
        _StepBtn(
          icon: Icons.add_rounded,
          onTap: () => _step(1),
        ),
      ],
    );
  }
}

class _StepBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _StepBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: cFieldColor(context),
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Icon(icon, size: 18, color: CmmsColors.of(context).brand),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/c_palette.dart';

/// Concept C swipe-to-confirm primary action: a large sky->blue gradient pill
/// with a white knob that is dragged along the reading direction (works in
/// both RTL and LTR). Fires [onSwipeCompleted] once the knob passes ~80%.
class WoSwipeGradientButton extends StatefulWidget {
  final String label;
  final VoidCallback onSwipeCompleted;
  final IconData icon;
  final Gradient gradient;

  const WoSwipeGradientButton({
    super.key,
    required this.label,
    required this.onSwipeCompleted,
    this.icon = Icons.arrow_forward_rounded,
    this.gradient = CPalette.buttonGradient,
  });

  @override
  State<WoSwipeGradientButton> createState() => _WoSwipeGradientButtonState();
}

class _WoSwipeGradientButtonState extends State<WoSwipeGradientButton> {
  static const double _height = 62;
  static const double _knob = 52;
  static const double _pad = 5;

  double _drag = 0;
  bool _completed = false;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxDrag = constraints.maxWidth - _knob - _pad * 2;
        return Container(
          height: _height,
          decoration: BoxDecoration(
            gradient: widget.gradient,
            borderRadius: BorderRadius.circular(_height),
            boxShadow: [
              BoxShadow(
                color: CPalette.sky.withValues(alpha: 0.30),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: _knob + 18),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Opacity(
                    opacity: _completed
                        ? 1
                        : (1 - (_drag / (maxDrag <= 0 ? 1 : maxDrag)) * 0.7)
                              .clamp(0.3, 1.0),
                    child: Text(
                      _completed ? context.tr('cwo_swipe_done') : widget.label,
                      maxLines: 1,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                start: _pad + _drag,
                top: _pad,
                child: GestureDetector(
                  onHorizontalDragUpdate: (details) {
                    if (_completed) return;
                    setState(() {
                      final delta = rtl ? -details.delta.dx : details.delta.dx;
                      _drag = (_drag + delta).clamp(0.0, maxDrag);
                    });
                  },
                  onHorizontalDragEnd: (_) {
                    if (_completed) return;
                    if (_drag >= maxDrag * 0.8) {
                      setState(() {
                        _drag = maxDrag;
                        _completed = true;
                      });
                      widget.onSwipeCompleted();
                    } else {
                      setState(() => _drag = 0);
                    }
                  },
                  child: Container(
                    width: _knob,
                    height: _knob,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.18),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Icon(
                      _completed ? Icons.check_rounded : widget.icon,
                      color: CPalette.blue,
                      size: 26,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

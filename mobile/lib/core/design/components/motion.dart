import 'package:flutter/material.dart';

/// Gentle fade + slide-up used once when a card first appears on a page.
///
/// [index] staggers cards that appear together. The motion is purely visual:
/// children are laid out and tappable from the first frame, and nothing moves
/// when the system asks for reduced motion.
class AppEntrance extends StatelessWidget {
  static const int _maxStagger = 6;
  static const int _stepMs = 35;
  static const int _moveMs = 280;

  final int index;
  final Widget child;

  const AppEntrance({super.key, this.index = 0, required this.child});

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final delay = index.clamp(0, _maxStagger) * _stepMs;
    final total = delay + _moveMs;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, 14 * (1 - t)), child: child),
      ),
    );
  }
}

/// Small "alive" response of a tappable card: it dips slightly while pressed
/// and lifts slightly under a mouse pointer.
class PressableScale extends StatefulWidget {
  final bool enabled;
  final Widget child;

  const PressableScale({super.key, this.enabled = true, required this.child});

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _down = false;
  bool _hover = false;

  void _set({bool? down, bool? hover}) {
    if (!mounted) return;
    setState(() {
      _down = down ?? _down;
      _hover = hover ?? _hover;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return MouseRegion(
      onEnter: (_) => _set(hover: true),
      onExit: (_) => _set(hover: false),
      child: Listener(
        onPointerDown: (_) => _set(down: true),
        onPointerUp: (_) => _set(down: false),
        onPointerCancel: (_) => _set(down: false),
        child: AnimatedScale(
          scale: _down ? 0.975 : (_hover ? 1.012 : 1),
          duration: const Duration(milliseconds: 130),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Thin progress bar that fills in when it appears.
class AnimatedShareBar extends StatelessWidget {
  /// Share of the bar that is filled, 0..1.
  final double value;
  final Color color;
  final Color background;
  final double height;

  const AnimatedShareBar({
    super.key,
    required this.value,
    required this.color,
    required this.background,
    this.height = 5,
  });

  @override
  Widget build(BuildContext context) {
    final target = value.isFinite ? value.clamp(0.0, 1.0) : 0.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: target),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 600),
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => LinearProgressIndicator(
          value: v,
          minHeight: height,
          color: color,
          backgroundColor: background,
        ),
      ),
    );
  }
}

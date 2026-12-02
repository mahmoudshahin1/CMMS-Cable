import 'package:flutter/material.dart';

import '../theme/c_palette.dart';

/// Concept C "Modern Sky" shared header pieces: a sky→blue gradient block
/// with the real Energya logo as a faint white watermark behind the content.
class CBrandHeader extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const CBrandHeader({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(18, 12, 18, 30),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        gradient: CPalette.headerGradient,
        borderRadius: CPalette.headerRadius,
      ),
      child: Stack(
        children: [
          const Positioned.fill(child: CLogoWatermark()),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// The real Energya logo (assets/images/energya_logo.png) rendered as a
/// faint white ghost mark. Never rebuild the logo as text.
class CLogoWatermark extends StatelessWidget {
  final double width;
  final double opacity;

  const CLogoWatermark({
    super.key,
    this.width = 180,
    this.opacity = 0.12,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ColorFiltered(
        colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
        child: Opacity(
          opacity: opacity,
          child: Image.asset(
            'assets/images/energya_logo.png',
            width: width,
          ),
        ),
      ),
    );
  }
}

/// Concept C app bar: the same gradient + watermark while keeping standard
/// [AppBar] behavior (automatic leading/back button, actions, bottom).
class CAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final bool showWatermark;

  const CAppBar({
    super.key,
    required this.title,
    this.actions,
    this.bottom,
    this.showWatermark = true,
  });

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    return AppBar(
      elevation: 0,
      foregroundColor: Colors.white,
      backgroundColor: CPalette.blue,
      shape: const RoundedRectangleBorder(
        borderRadius: CPalette.headerRadius,
      ),
      flexibleSpace: Container(
        clipBehavior: Clip.antiAlias,
        decoration: const BoxDecoration(
          gradient: CPalette.headerGradient,
          borderRadius: CPalette.headerRadius,
        ),
        child: showWatermark
            ? const Stack(
                children: [
                  Positioned.fill(child: CLogoWatermark(width: 150)),
                ],
              )
            : null,
      ),
      title: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        overflow: TextOverflow.ellipsis,
      ),
      actions: actions,
      bottom: bottom,
    );
  }
}

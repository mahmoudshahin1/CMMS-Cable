import 'package:flutter/material.dart';

import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import 'login_header_logo.dart';
import 'login_top_bar.dart';

/// Navy-to-brand gradient header with subtle industrial grid, logo plate,
/// language/theme controls, and a diagonal bottom edge (mirrored in RTL).
class LoginBrandHeader extends StatelessWidget {
  final bool isDark;
  final bool isArabic;
  final bool isLandscape;
  final bool compact;

  /// When true the header fills the height its parent gives it (logo on top,
  /// platform line + status chip anchored to the bottom of the hero).
  final bool expand;
  final VoidCallback onToggleLanguage;
  final VoidCallback onToggleTheme;

  const LoginBrandHeader({
    super.key,
    required this.isDark,
    required this.isArabic,
    required this.isLandscape,
    this.compact = false,
    this.expand = false,
    required this.onToggleLanguage,
    required this.onToggleTheme,
  });

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final taglineBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: AppSpace.md),
        Text(
          context.tr('c_login_platform_line'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AppText.heading(
            context,
          ).copyWith(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: AppSpace.xs),
        const _ConnectedWebChip(),
      ],
    );
    final headerContent = Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [Color(0xFF082957), Color(0xFF0C4595)],
        ),
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: IgnorePointer(child: CustomPaint(painter: _GridPainter())),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpace.md,
                compact ? AppSpace.xs : AppSpace.sm,
                AppSpace.md,
                isLandscape
                    ? AppSpace.lg
                    : (compact ? AppSpace.md : AppSpace.xl + AppSpace.md),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: (isLandscape || expand)
                    ? MainAxisSize.max
                    : MainAxisSize.min,
                mainAxisAlignment: isLandscape
                    ? MainAxisAlignment.spaceBetween
                    : MainAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: LoginHeaderLogo(isDark: isDark),
                        ),
                      ),
                      const SizedBox(width: AppSpace.xs),
                      LoginTopBar(
                        isDark: isDark,
                        isArabic: isArabic,
                        onToggleLanguage: onToggleLanguage,
                        onToggleTheme: onToggleTheme,
                      ),
                    ],
                  ),
                  if (!compact)
                    if (expand)
                      // Hero fills the height: tagline sits in the middle of it.
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: taglineBlock,
                        ),
                      )
                    else
                      taglineBlock,
                ],
              ),
            ),
          ),
        ],
      ),
    );

    if (isLandscape) {
      return headerContent;
    }

    return ClipPath(
      clipper: _DiagonalBottomClipper(isRtl: isRtl),
      child: headerContent,
    );
  }
}

class _ConnectedWebChip extends StatefulWidget {
  const _ConnectedWebChip();

  @override
  State<_ConnectedWebChip> createState() => _ConnectedWebChipState();
}

class _ConnectedWebChipState extends State<_ConnectedWebChip>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnim =
        MediaQuery.disableAnimationsOf(context) ||
        WidgetsBinding.instance.runtimeType.toString().contains(
          'TestWidgetsFlutterBinding',
        );
    if (disableAnim) {
      _controller?.dispose();
      _controller = null;
    } else if (_controller == null) {
      _controller = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1600),
      )..repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: 8,
      height: 8,
      decoration: const BoxDecoration(
        color: Color(0xFF34D399),
        shape: BoxShape.circle,
      ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm,
        vertical: AppSpace.xxs + 2,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: AppRadius.pillAll,
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_controller != null)
            FadeTransition(
              opacity: Tween<double>(
                begin: 0.45,
                end: 1.0,
              ).animate(_controller!),
              child: dot,
            )
          else
            dot,
          const SizedBox(width: AppSpace.xs),
          Flexible(
            child: Text(
              context.tr('c_login_connected_chip'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption(context).copyWith(
                color: Colors.white.withValues(alpha: 0.92),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DiagonalBottomClipper extends CustomClipper<Path> {
  final bool isRtl;
  const _DiagonalBottomClipper({required this.isRtl});

  @override
  Path getClip(Size size) {
    const drop = 24.0;
    final path = Path()..lineTo(0, isRtl ? size.height - drop : size.height);
    if (isRtl) {
      path
        ..lineTo(size.width, size.height)
        ..lineTo(size.width, 0);
    } else {
      path
        ..lineTo(size.width, size.height - drop)
        ..lineTo(size.width, 0);
    }
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant _DiagonalBottomClipper oldClipper) =>
      oldClipper.isRtl != isRtl;
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    const step = 32.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) => false;
}

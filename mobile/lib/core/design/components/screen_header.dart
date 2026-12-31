import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../features/notifications/notification_bell.dart';
import '../app_typography.dart';
import '../cmms_colors.dart';
import '../tokens.dart';

/// Header style for [ScreenHeader].
enum ScreenHeaderVariant {
  /// Clean surface header with hairline bottom border (lists, forms, settings).
  compact,

  /// Brand navy-to-blue header band with the Energya logo watermark
  /// (homes, work-order detail, machine detail, login).
  hero,
}

/// Unified screen header supporting both [ScreenHeaderVariant.compact] and
/// [ScreenHeaderVariant.hero] layouts.
class ScreenHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final ScreenHeaderVariant variant;
  final Widget? leading;
  final List<Widget>? actions;
  final Widget? bottom;
  final bool showWatermark;
  final bool includeTopSafeArea;

  /// The notification bell; off on the notifications page itself.
  final bool showBell;

  const ScreenHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.variant = ScreenHeaderVariant.compact,
    this.leading,
    this.actions,
    this.bottom,
    this.showWatermark = true,
    this.includeTopSafeArea = true,
    this.showBell = true,
  });

  const ScreenHeader.compact({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.actions,
    this.bottom,
    this.includeTopSafeArea = true,
    this.showBell = true,
  })  : variant = ScreenHeaderVariant.compact,
        showWatermark = false;

  const ScreenHeader.hero({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.actions,
    this.bottom,
    this.showWatermark = true,
    this.includeTopSafeArea = true,
    this.showBell = true,
  }) : variant = ScreenHeaderVariant.hero;

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isHero = variant == ScreenHeaderVariant.hero;

    final fg = isHero ? Colors.white : colors.ink;
    final subFg =
        isHero ? Colors.white.withValues(alpha: 0.82) : colors.inkMuted;

    final overlayStyle = isHero
        ? SystemUiOverlayStyle.light
        : (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark);

    // Ask whether THIS screen's route can be dismissed, not whether the
    // navigator has anything to pop: a dialog or sheet shown over a tab root
    // (e.g. the onboarding tour) must not give the root a back arrow.
    final canPop = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    final effectiveLeading = leading ??
        (canPop
            ? IconButton(
                key: const Key('screen_header_back_btn'),
                icon: Icon(Icons.arrow_back_rounded, color: fg),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                constraints: const BoxConstraints(
                  minWidth: 48,
                  minHeight: 48,
                ),
                onPressed: () => Navigator.of(context).maybePop(),
              )
            : null);

    final content = SafeArea(
      top: includeTopSafeArea,
      bottom: false,
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          effectiveLeading != null ? AppSpace.xs : AppSpace.md,
          isHero ? AppSpace.sm : AppSpace.xs,
          AppSpace.md,
          isHero ? AppSpace.sm : AppSpace.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (effectiveLeading != null) ...[
                  effectiveLeading,
                  const SizedBox(width: AppSpace.xs),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.title(context).copyWith(
                          color: fg,
                          fontSize: isHero ? 20 : 18,
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.caption(context).copyWith(color: subFg),
                        ),
                      ],
                    ],
                  ),
                ),
                if (showBell) NotificationBell(color: fg),
                if (actions != null && actions!.isNotEmpty) ...[
                  const SizedBox(width: AppSpace.xs),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: actions!,
                  ),
                ],
              ],
            ),
            if (bottom != null) ...[
              const SizedBox(height: AppSpace.xs),
              bottom!,
            ],
          ],
        ),
      ),
    );

    if (!isHero) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle,
        child: Semantics(
          header: true,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border(bottom: BorderSide(color: colors.border)),
            ),
            child: content,
          ),
        ),
      );
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: Semantics(
        header: true,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
              colors: [
                colors.brandStrong,
                isDark ? const Color(0xFF0C3166) : colors.brand,
              ],
            ),
            borderRadius: const BorderRadius.only(
              bottomLeft: Radius.circular(AppRadius.xl),
              bottomRight: Radius.circular(AppRadius.xl),
            ),
          ),
          child: Stack(
            children: [
              if (showWatermark && bottom != null)
                // Sits in the empty end corner beside [bottom]. A one-line
                // header has no free corner: it would end up behind the icons.
                PositionedDirectional(
                  end: AppSpace.md,
                  bottom: AppSpace.xs,
                  child: IgnorePointer(
                    child: Center(
                      child: ColorFiltered(
                        colorFilter: const ColorFilter.mode(
                          Colors.white,
                          BlendMode.srcIn,
                        ),
                        child: Opacity(
                          opacity: 0.12,
                          child: Image.asset(
                            'assets/images/logo.png',
                            width: 120,
                            errorBuilder: (_, __, ___) =>
                                const SizedBox.shrink(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              content,
            ],
          ),
        ),
      ),
    );
  }
}

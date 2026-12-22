import 'package:flutter/material.dart';

import '../design/app_typography.dart';
import '../design/cmms_colors.dart';
import '../design/components/components.dart';
import '../design/tokens.dart';

/// Transitional Concept C building blocks bridged to [CmmsColors] and
/// `core/design/components/`. Removed in UX-6 once all screens migrate.

Color cCardColor(BuildContext context) => CmmsColors.of(context).surface;

Color cFieldColor(BuildContext context) => CmmsColors.of(context).surfaceAlt;

Color cTitleColor(BuildContext context) => CmmsColors.of(context).ink;

Color cMutedColor(BuildContext context) => CmmsColors.of(context).inkMuted;

/// White rounded card with the soft blue shadow.
class CCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double radius;
  final VoidCallback? onTap;
  final Color? color;

  const CCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.margin,
    this.radius = 12,
    this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    if (color == null) {
      final card = AppCard(
        padding: padding,
        borderRadius: radius,
        onTap: onTap,
        child: child,
      );
      return margin == null ? card : Padding(padding: margin!, child: card);
    }
    final colors = CmmsColors.of(context);
    final shape = BorderRadius.circular(radius);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: color,
        borderRadius: shape,
        border: Border.all(color: colors.border),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Card with a colored accent strip on its top edge (machine / work order).
class CAccentCard extends StatelessWidget {
  final Color accent;
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? margin;
  final bool sideStrip;

  const CAccentCard({
    super.key,
    required this.accent,
    required this.child,
    this.onTap,
    this.margin,
    this.sideStrip = false,
  });

  @override
  Widget build(BuildContext context) {
    return CCard(
      margin: margin,
      padding: EdgeInsets.zero,
      onTap: onTap,
      child: sideStrip
          ? IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(width: 5, color: accent),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: child,
                    ),
                  ),
                ],
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(height: 5, color: accent),
                Padding(padding: const EdgeInsets.all(10), child: child),
              ],
            ),
    );
  }
}

/// Primary pill button with the sky -> blue gradient.
/// Legacy name kept for callers; renders the design-system button now
/// (flat, 48/52 dp, md radius) instead of the old gradient pill.
/// A [solidColor] (e.g. "done" green, test-run outcome colour) is kept as a
/// flat filled button in that colour; [gradient] is ignored.
class CGradientButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final bool loading;
  final double height;
  final Gradient? gradient;
  final Color? solidColor;

  const CGradientButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.loading = false,
    this.height = 52,
    this.gradient,
    this.solidColor,
  });

  @override
  Widget build(BuildContext context) {
    final color = solidColor;
    if (color == null) {
      return AppButton.primary(
        label: label,
        icon: icon,
        onPressed: onPressed,
        loading: loading,
        expanded: true,
        large: height >= 52,
        fitLabel: true,
      );
    }
    final enabled = onPressed != null && !loading;
    final fg = color.computeLuminance() > 0.5 ? Colors.black : Colors.white;
    return SizedBox(
      width: double.infinity,
      height: height < 48 ? 48 : height,
      child: FilledButton(
        onPressed: enabled ? onPressed : null,
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: fg,
          disabledBackgroundColor: color.withValues(alpha: 0.45),
          disabledForegroundColor: fg.withValues(alpha: 0.8),
          elevation: 0,
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
        ),
        child: loading
            ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: fg),
              )
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 20),
                      const SizedBox(width: AppSpace.sm),
                    ],
                    Text(
                      label,
                      maxLines: 1,
                      style: AppText.label(context).copyWith(
                        color: fg,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

/// Secondary pill button (soft field background, blue text).
class CSoftButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final double height;
  final Color? foreground;

  const CSoftButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.height = 48,
    this.foreground,
  });

  @override
  Widget build(BuildContext context) {
    final fg = foreground ??
        ((Theme.of(context).brightness == Brightness.dark) ? Colors.white : CmmsColors.of(context).brand);
    return Material(
      color: cFieldColor(context),
      borderRadius: BorderRadius.circular(height),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          height: height,
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, color: fg, size: 18),
                  const SizedBox(width: 8),
                ],
                Text(
                  label,
                  style: TextStyle(
                    color: fg,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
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

/// Selectable filter chip. Selected = navy pill with white text.
class CChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final Color? selectedColor;
  final IconData? icon;

  const CChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.selectedColor,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final dark = (Theme.of(context).brightness == Brightness.dark);
    final bg = selected
        ? (selectedColor ?? (dark ? CmmsColors.of(context).brand : CmmsColors.of(context).brandStrong))
        : (dark ? CmmsColors.of(context).surface : Colors.white);
    final fg = selected
        ? Colors.white
        : (dark ? CmmsColors.of(context).inkMuted : CmmsColors.of(context).brandStrong);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(30),
      clipBehavior: Clip.antiAlias,
      elevation: selected || dark ? 0 : 0,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            boxShadow: selected || dark ? null : const [BoxShadow(color: Color(0x10082957), blurRadius: 12, offset: Offset(0, 4))],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small tinted pill used for status / priority labels.
class CStatusPill extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const CStatusPill({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    if (icon != null) {
      return StatusChip(
        label: label,
        fg: color,
        bg: color.withValues(alpha: 0.12),
        icon: icon!,
        compact: true,
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm + 2,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: AppRadius.pillAll,
        border: Border.all(color: color.withValues(alpha: 0.24)),
      ),
      child: Text(
        label,
        style: AppText.caption(context).copyWith(
          color: color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// White stat tile: colored number over a muted label (home screens).
class CStatTile extends StatelessWidget {
  final String value;
  final String label;
  final Color valueColor;

  const CStatTile({
    super.key,
    required this.value,
    required this.label,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return CCard(
      radius: 14,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: TextStyle(
                color: valueColor,
                fontSize: 24,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: cMutedColor(context),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Translucent white stat tile shown inside a gradient header.
class CGlassStat extends StatelessWidget {
  final String value;
  final String label;

  const CGlassStat({super.key, required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.85),
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Row of equally sized [CGlassStat]s (use inside [CBrandHeader]).
class CGlassStatRow extends StatelessWidget {
  final List<({String value, String label})> stats;
  const CGlassStatRow({super.key, required this.stats});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < stats.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: CGlassStat(value: stats[i].value, label: stats[i].label),
          ),
        ],
      ],
    );
  }
}

/// Section title used on cards.
class CSectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const CSectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return SectionHeader(title: text, trailing: trailing);
  }
}

/// Soft filled input decoration used for all Concept C text fields.
InputDecoration cInputDecoration(
  BuildContext context, {
  String? hint,
  String? label,
  IconData? prefixIcon,
  Widget? suffixIcon,
}) {
  final colors = CmmsColors.of(context);
  return InputDecoration(
    hintText: hint,
    labelText: label,
    filled: true,
    fillColor: colors.surfaceAlt,
    prefixIcon:
        prefixIcon == null ? null : Icon(prefixIcon, color: colors.brand),
    suffixIcon: suffixIcon,
    contentPadding: const EdgeInsets.symmetric(
      horizontal: AppSpace.md,
      vertical: 14,
    ),
    border: OutlineInputBorder(
      borderRadius: AppRadius.mdAll,
      borderSide: BorderSide(color: colors.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: AppRadius.mdAll,
      borderSide: BorderSide(color: colors.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: AppRadius.mdAll,
      borderSide: BorderSide(color: colors.brand, width: 1.6),
    ),
  );
}

/// Shows a Concept C bottom sheet: rounded top, drag handle, white surface.
Future<T?> showCSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (ctx) => CSheetSurface(child: builder(ctx)),
  );
}

class CSheetSurface extends StatelessWidget {
  final Widget child;
  const CSheetSurface({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      decoration: BoxDecoration(
        color: cCardColor(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(20, 10, 20, 20 + bottomInset),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: (Theme.of(context).brightness == Brightness.dark)
                        ? CmmsColors.of(context).border
                        : const Color(0xFFD5DEEC),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// Rounded icon tile (tinted square with an icon).
class CIconTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;

  const CIconTile({
    super.key,
    required this.icon,
    required this.color,
    this.size = 46,
  });

  @override
  Widget build(BuildContext context) {
    final drawing = isoForIcon(icon);
    if (drawing != null) return IsoIcon(drawing, tone: color, size: size, floor: false);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(icon, color: color, size: size * 0.48),
    );
  }
}

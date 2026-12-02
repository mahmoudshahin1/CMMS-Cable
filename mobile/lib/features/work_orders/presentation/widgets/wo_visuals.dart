import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/widgets/c_brand_header.dart';
import '../../../../core/widgets/c_kit.dart';
import '../../../assets/domain/models/machine_model.dart';
import '../../../assets/presentation/cubit/machine_cubit.dart';
import '../../../assets/presentation/cubit/machine_state.dart';
import '../../domain/enums/priority.dart';
import '../../domain/enums/work_order_status.dart';

/// Shared Concept C helpers for the work orders feature (colors, labels,
/// header scaffolding). Kept in one place so every WO screen is consistent.

Color woPriorityColor(Priority priority) {
  switch (priority) {
    case Priority.critical:
      return CPalette.critical;
    case Priority.high:
      return CPalette.high;
    case Priority.medium:
      return CPalette.medium;
    case Priority.low:
      return CPalette.done;
  }
}

Color woStatusColor(WorkOrderStatus status) {
  switch (status) {
    case WorkOrderStatus.open:
      return CPalette.critical;
    case WorkOrderStatus.assigned:
      return CPalette.assigned;
    case WorkOrderStatus.inProgress:
      return CPalette.fixing;
    case WorkOrderStatus.pendingParts:
      return CPalette.high;
    case WorkOrderStatus.completed:
      return CPalette.done;
    case WorkOrderStatus.verified:
      return CPalette.medium;
    case WorkOrderStatus.verifiedClosed:
      return CPalette.textMuted;
  }
}

/// Short localized status label (e.g. "قيد الإصلاح").
String woStatusLabel(BuildContext context, WorkOrderStatus status) =>
    context.tr('cwo_st_${status.name}');

/// Short localized priority label (e.g. "حرجة").
String woPriorityLabel(BuildContext context, Priority priority) =>
    context.tr('cwo_pr_${priority.name}');

/// Human friendly work order number. Seeded ids already look like `WO-...`;
/// for generated UUIDs we show a short stable prefix.
String woNumber(String id) {
  if (id.toUpperCase().startsWith('WO-')) return id.toUpperCase();
  final clean = id.replaceAll('-', '').toUpperCase();
  final short = clean.length > 6 ? clean.substring(0, 6) : clean;
  return 'WO-$short';
}

/// "منذ 25 د" style age text.
String woAgeText(BuildContext context, DateTime createdAt) {
  final d = DateTime.now().difference(createdAt);
  if (d.inMinutes < 1) return context.tr('cwo_age_now');
  if (d.inMinutes < 60) {
    return context.trArgs('cwo_age_min', {'n': '${d.inMinutes}'});
  }
  if (d.inHours < 24) {
    return context.trArgs('cwo_age_hour', {'n': '${d.inHours}'});
  }
  return context.trArgs('cwo_age_day', {'n': '${d.inDays}'});
}

/// Gradient header block used by all work order screens: optional back arrow
/// (auto when the route can pop), title/subtitle, actions and a [bottom]
/// area (glass stats, step progress, ...). Extends under the status bar.
class WoHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final Widget? bottom;
  final bool? showBack;
  final double bottomPadding;
  final double titleSize;

  const WoHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.bottom,
    this.showBack,
    this.bottomPadding = 26,
    this.titleSize = 20,
  });

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final canPop = showBack ?? Navigator.of(context).canPop();
    return CBrandHeader(
      padding: EdgeInsetsDirectional.fromSTEB(18, 12 + top, 18, bottomPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (canPop) ...[
                WoHeaderAction(
                  icon: Icons.arrow_back_rounded,
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onTap: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: titleSize,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              for (final a in actions) ...[const SizedBox(width: 8), a],
            ],
          ),
          if (bottom != null) ...[const SizedBox(height: 16), bottom!],
        ],
      ),
    );
  }
}

/// Round translucent icon button for use on the gradient header.
class WoHeaderAction extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;

  const WoHeaderAction({
    super.key,
    required this.icon,
    this.onTap,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final btn = Material(
      color: Colors.white.withValues(alpha: 0.18),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, color: Colors.white, size: 22),
        ),
      ),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip!, child: btn);
  }
}

/// Pulls its [child] up over the header's rounded bottom (card overlap look).
/// The scroll extent keeps the original layout height, which only adds a
/// little breathing room at the end of the list.
class WoOverlap extends StatelessWidget {
  final Widget child;
  final double overlap;
  const WoOverlap({super.key, required this.child, this.overlap = 24});

  @override
  Widget build(BuildContext context) =>
      Transform.translate(offset: Offset(0, -overlap), child: child);
}

/// Card with a section title row and padded children.
class WoSection extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final List<Widget> children;
  final EdgeInsetsGeometry margin;

  const WoSection({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
    this.margin = const EdgeInsets.only(bottom: 14),
  });

  @override
  Widget build(BuildContext context) {
    return CCard(
      margin: margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CSectionTitle(title, trailing: trailing),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }
}

/// Soft rounded "chip" (non-selectable) with optional icon, used for
/// quick actions such as voice note / add part.
class WoSoftChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color? color;
  final VoidCallback? onTap;

  const WoSoftChip({
    super.key,
    required this.label,
    this.icon,
    this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg =
        color ??
        (context.isDarkMode ? AppColors.textSecondary : CPalette.textMuted);
    final bg = color != null
        ? color!.withValues(alpha: 0.12)
        : cFieldColor(context);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(30),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Stat tile with a muted label on top and a big colored value below
/// (downtime / repair timer / spare parts on the detail screen).
class WoMetricTile extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;
  final Key? valueKey;

  const WoMetricTile({
    super.key,
    required this.label,
    required this.value,
    required this.valueColor,
    this.valueKey,
  });

  @override
  Widget build(BuildContext context) {
    return CCard(
      radius: 18,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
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
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              key: valueKey,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                color: valueColor,
                fontSize: 19,
                fontWeight: FontWeight.w900,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Looks the machine up in the app-level [MachineCubit]. Returns null when
/// the cubit is not available or the machine is unknown (callers fall back to
/// the raw machine id).
MachineModel? woFindMachine(BuildContext context, String machineId) {
  try {
    final state = context.watch<MachineCubit>().state;
    if (state is MachineLoaded) {
      for (final m in state.allMachines) {
        if (m.id == machineId) return m;
      }
    }
  } catch (_) {
    // MachineCubit not provided in this tree.
  }
  return null;
}

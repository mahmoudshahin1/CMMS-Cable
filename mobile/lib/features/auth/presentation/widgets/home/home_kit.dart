import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../../core/config/app_config.dart';
import '../../../../../core/chronology/plant_shift.dart';
import '../../../../../core/design/app_typography.dart';
import '../../../../../core/design/cmms_colors.dart';
import '../../../../../core/design/components/components.dart';
import '../../../../../core/design/status_styles.dart';
import '../../../../../core/design/tokens.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../../assets/domain/enums/machine_status.dart';
import '../../../../work_orders/presentation/widgets/global_open_forms_strip.dart';
import '../../../domain/enums/user_role.dart';
import '../../../domain/models/user_model.dart';
import '../../screens/settings_screen.dart';
import '../../../../support/presentation/screens/support_screen.dart';

/// Shared building blocks for the Concept C role home dashboards
/// (operator / technician / supervisor) and the settings header.

// ---------------------------------------------------------------------------
// Tab switching bridge between the navigation shell and the home screens
// ---------------------------------------------------------------------------

/// Lets a home screen ask the navigation shell to switch to another tab.
/// The shell provides it; when absent (e.g. in tests) callers fall back to
/// pushing a route instead.
class HomeNavScope extends InheritedWidget {
  final ValueChanged<int> selectTab;

  const HomeNavScope({
    super.key,
    required this.selectTab,
    required super.child,
  });

  static ValueChanged<int>? maybeOf(BuildContext context) => context
      .getInheritedWidgetOfExactType<HomeNavScope>()
      ?.selectTab;

  @override
  bool updateShouldNotify(HomeNavScope oldWidget) => false;
}

/// Switches to [tabIndex] through the shell, or pushes [fallback] when there
/// is no shell around.
void homeGoToTab(
  BuildContext context,
  int tabIndex,
  Widget Function() fallback,
) {
  final select = HomeNavScope.maybeOf(context);
  if (select != null) {
    select(tabIndex);
  } else {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => fallback()));
  }
}

// ---------------------------------------------------------------------------
// Text / data helpers
// ---------------------------------------------------------------------------

String homeFirstName(BuildContext context, UserModel? user) {
  final name = user?.name.trim() ?? '';
  if (name.isEmpty) return context.tr('home_unknown_user');
  final parts = name.split(RegExp(r'\s+'));
  // Skip honorific prefixes such as "م." / "Eng." / "Dr." when a real name
  // follows.
  if (parts.length > 1 &&
      parts.first.length <= 4 &&
      parts.first.endsWith('.')) {
    return parts[1];
  }
  return parts.first;
}

/// Localized role label ("مشغّل خط", "فني كهرباء", "مشرف صيانة" ...).
String homeRoleLabel(BuildContext context, UserModel? user) {
  if (user == null) return '';
  if (AppConfig.instance.isAdmin) return context.isArabic ? 'مدير النظام' : 'System admin';
  switch (user.role) {
    case UserRole.operator:
      return context.tr('home_role_operator');
    case UserRole.maintenanceTech:
      final spec = (user.speciality ?? '').toLowerCase();
      if (spec.contains('elec') || spec.contains('كهرب')) {
        return context.tr('role_electrical_technician');
      }
      if (spec.contains('mech') || spec.contains('ميكا')) {
        return context.tr('role_mechanical_technician');
      }
      return context.tr('home_role_technician');
    case UserRole.maintenanceSupervisor:
      return context.tr('role_maintenance_supervisor');
    case UserRole.maintenanceEngineer:
      return context.tr('role_maintenance_engineer');
    case UserRole.productionSupervisor:
      return context.tr('role_production_supervisor');
    case UserRole.productionEngineer:
      return context.tr('role_production_engineer');
    case UserRole.plantManager:
      return context.tr('role_plant_manager');
  }
}

/// Current plant shift label, localized.
String homeShiftLabel(BuildContext context) {
  final shift = ShiftAllocation.fromDateTime(DateTime.now());
  return context.isArabic ? shift.shiftNameAr : shift.shiftNameEn;
}

Color homeMachineStatusColor(MachineStatus status) =>
    MachineStatusStyle.of(status).fg;

String homeMachineStatusLabel(
  BuildContext context,
  MachineStatus status, {
  bool hasOpenReport = false,
}) {
  switch (status) {
    case MachineStatus.running:
      return context.tr('home_ms_running');
    case MachineStatus.idle:
      return context.tr('home_ms_idle');
    case MachineStatus.offline:
      return context.tr('home_ms_offline');
    case MachineStatus.underRepair:
      return context.tr('home_ms_under_repair');
    case MachineStatus.preventiveMaintenance:
      return context.tr('home_ms_preventive');
    case MachineStatus.downtimeProcess:
    case MachineStatus.downtimeMaintenance:
      return hasOpenReport
          ? context.tr('home_ms_stopped_reported')
          : context.tr('home_ms_stopped');
  }
}

/// Formats minutes as "12 د" / "3 س".
String homeFormatMinutes(BuildContext context, double minutes) {
  if (minutes >= 120) {
    return context.trArgs('home_hours_short', {
      'h': (minutes / 60).toStringAsFixed(1),
    });
  }
  return context.trArgs('home_minutes_short', {
    'm': minutes.round().toString(),
  });
}

// ---------------------------------------------------------------------------
// Layout widgets
// ---------------------------------------------------------------------------

/// Pulls its child up so it overlaps the gradient header above it.
class COverlap extends StatelessWidget {
  final double amount;
  final Widget child;

  const COverlap({super.key, required this.amount, required this.child});

  @override
  Widget build(BuildContext context) {
    return Transform.translate(offset: Offset(0, -amount), child: child);
  }
}

/// Page frame for the role home screens: gradient greeting header on top and a
/// scrollable, refreshable body below.
class HomeScaffold extends StatelessWidget {
  final Widget header;
  final List<Widget> children;
  final Future<void> Function() onRefresh;

  const HomeScaffold({
    super.key,
    required this.header,
    required this.children,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CmmsColors.of(context).bg,
      body: Column(
        children: [
          header,
          Expanded(
            child: RefreshIndicator(
              onRefresh: onRefresh,
              // Built once as a whole (not lazily) so the entrance motion
              // does not replay while scrolling back up.
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < children.length; i++)
                      AppEntrance(index: i, child: children[i]),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Unified hero greeting header for all role home dashboards.
///
/// Includes the inline role-scoped [GlobalOpenFormsStrip] pill, optional
/// [extraActions] (e.g. QR scan for Technician), Support button, and Settings.
class HomeHeader extends StatelessWidget {
  final UserModel? user;
  final List<Widget> extraActions;

  const HomeHeader({
    super.key,
    required this.user,
    this.extraActions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final role = homeRoleLabel(context, user);
    return ScreenHeader.hero(
      title: context.trArgs('home_greeting', {
        'name': homeFirstName(context, user),
      }),
      subtitle: '${homeShiftLabel(context)} · $role',
      actions: [
        ...extraActions,
        Semantics(
          button: true,
          label: context.tr('support_title'),
          child: IconButton(
            key: const Key('home_support_btn'),
            tooltip: context.tr('support_title'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SupportScreen()),
            ),
            icon: const Icon(
              Icons.headset_mic_rounded,
              color: Colors.white,
              size: AppIconSize.md,
            ),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          ),
        ),
        Semantics(
          button: true,
          label: context.tr('c_settings_title'),
          child: IconButton(
            key: const Key('home_settings_btn'),
            tooltip: context.tr('c_settings_title'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
            icon: const Icon(
              Icons.settings_rounded,
              color: Colors.white,
              size: AppIconSize.md,
            ),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          ),
        ),
      ],
      bottom: const Align(
        alignment: AlignmentDirectional.centerStart,
        child: GlobalOpenFormsStrip(compact: true, onDarkHeader: true),
      ),
    );
  }
}

/// Row of three equal stat tiles.
class HomeStatRow extends StatelessWidget {
  final List<({String value, String label, Color color})> stats;

  const HomeStatRow({super.key, required this.stats});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < stats.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: CStatTile(
              value: stats[i].value,
              label: stats[i].label,
              valueColor: stats[i].color,
            ),
          ),
        ],
      ],
    );
  }
}

class HomeShortcut {
  final Key? key;
  final IconData icon;
  final String label;
  final Color? tone;
  final int? badge;

  /// Small word under the label, such as "trial" or "soon".
  final String? tag;

  /// Null shows the tile as not available yet.
  final VoidCallback? onTap;

  const HomeShortcut({
    this.key,
    required this.icon,
    required this.label,
    this.tone,
    this.badge,
    this.tag,
    this.onTap,
  });
}

/// Small shortcut tiles (icon over label), laid out three per row.
class HomeShortcutRow extends StatelessWidget {
  static const int _perRow = 3;

  final List<HomeShortcut> items;

  const HomeShortcutRow({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    // One or two share the whole width instead of leaving a hole.
    final columns = items.length < _perRow ? items.length : _perRow;
    return Column(
      children: [
        for (var start = 0; start < items.length; start += columns) ...[
          if (start > 0) const SizedBox(height: AppSpace.xs),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = start; i < start + columns; i++) ...[
                  if (i > start) const SizedBox(width: AppSpace.xs),
                  Expanded(
                    child: i < items.length
                        ? _ShortcutTile(key: items[i].key, item: items[i], inline: columns < _perRow)
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ShortcutTile extends StatelessWidget {
  final HomeShortcut item;

  /// Icon beside the words, for a tile with room.
  final bool inline;

  const _ShortcutTile({super.key, required this.item, this.inline = false});

  @override
  Widget build(BuildContext context) {
    final colors = CmmsColors.of(context);
    final off = item.onTap == null;
    final tone = off ? colors.inkMuted : (item.tone ?? colors.brand);
    final drawing = isoForIcon(item.icon);
    final icon = drawing == null ? Icon(item.icon, color: tone, size: 26) : IsoIcon(drawing, tone: tone, size: 42);
    final label = Text(
      item.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      style: AppText.caption(context).copyWith(color: off ? colors.inkMuted : colors.ink, fontWeight: FontWeight.w700),
    );
    return AppCard(
      onTap: item.onTap,
      semanticsLabel: [item.label, if (item.tag != null) item.tag!].join(' · '),
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xs, horizontal: 4),
      child: Flex(
        direction: inline ? Axis.horizontal : Axis.vertical,
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: inline ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if ((item.badge ?? 0) > 0) Badge(label: Text('${item.badge}'), child: icon) else icon,
          const SizedBox(height: AppSpace.xxs, width: AppSpace.xs),
          if (inline) Flexible(child: label) else label,
          if (inline) const SizedBox(width: AppSpace.xs),
          if (item.tag != null)
            Text(item.tag!, style: AppText.caption(context, color: tone).copyWith(fontSize: 11)),
        ],
      ),
    );
  }
}

/// Centered muted text with an icon, used for empty / loading states in cards.
class HomeEmptyHint extends StatelessWidget {
  final IconData icon;
  final String text;
  final String? subtext;

  const HomeEmptyHint({
    super.key,
    required this.icon,
    required this.text,
    this.subtext,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        children: [
          if (isoForIcon(icon) case final drawing?)
            IsoIcon(drawing, size: 72)
          else
            Icon(icon, color: cMutedColor(context), size: 30),
          const SizedBox(height: 8),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: cTitleColor(context),
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (subtext != null) ...[
            const SizedBox(height: 4),
            Text(
              subtext!,
              textAlign: TextAlign.center,
              style: TextStyle(color: cMutedColor(context), fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}

/// Stat tile showing a live ticking elapsed time since [since]
/// ("--:--" when null).
class HomeElapsedStatTile extends StatefulWidget {
  final DateTime? since;
  final String label;
  final Color color;

  const HomeElapsedStatTile({
    super.key,
    required this.since,
    required this.label,
    required this.color,
  });

  @override
  State<HomeElapsedStatTile> createState() => _HomeElapsedStatTileState();
}

class _HomeElapsedStatTileState extends State<HomeElapsedStatTile> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant HomeElapsedStatTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTimer();
  }

  void _syncTimer() {
    if (widget.since == null) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _format() {
    final since = widget.since;
    if (since == null) return '--:--';
    var d = DateTime.now().difference(since);
    if (d.isNegative) d = Duration.zero;
    String two(int n) => n.toString().padLeft(2, '0');
    if (d.inHours > 0) {
      return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
    }
    return '${two(d.inMinutes)}:${two(d.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    return CStatTile(
      value: _format(),
      label: widget.label,
      valueColor: widget.color,
    );
  }
}

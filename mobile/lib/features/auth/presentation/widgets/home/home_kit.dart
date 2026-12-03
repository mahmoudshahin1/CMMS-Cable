import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../../core/chronology/plant_shift.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../../core/theme/app_colors.dart';
import '../../../../../core/theme/c_palette.dart';
import '../../../../../core/widgets/c_brand_header.dart';
import '../../../../../core/widgets/c_kit.dart';
import '../../../../assets/domain/enums/machine_status.dart';
import '../../../../work_orders/domain/models/work_order_model.dart';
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
    case UserRole.productionSupervisor:
      return context.tr('role_production_supervisor');
    case UserRole.plantManager:
      return context.tr('role_plant_manager');
  }
}

/// Current plant shift label, localized.
String homeShiftLabel(BuildContext context) {
  final shift = ShiftAllocation.fromDateTime(DateTime.now());
  return context.isArabic ? shift.shiftNameAr : shift.shiftNameEn;
}

/// Short human code for a work order (the model only carries a UUID).
String homeWoCode(WorkOrderModel wo) {
  final id = wo.id.replaceAll('-', '');
  final short = id.length > 6 ? id.substring(0, 6) : id;
  return 'WO-${short.toUpperCase()}';
}

Color homeMachineStatusColor(MachineStatus status) {
  switch (status) {
    case MachineStatus.running:
      return CPalette.done;
    case MachineStatus.idle:
      return CPalette.assigned;
    case MachineStatus.offline:
      return CPalette.textMuted;
    case MachineStatus.underRepair:
      return CPalette.fixing;
    case MachineStatus.preventiveMaintenance:
      return CPalette.medium;
    case MachineStatus.downtimeProcess:
      return CPalette.high;
    case MachineStatus.downtimeMaintenance:
      return CPalette.critical;
  }
}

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
      backgroundColor: context.isDarkMode ? AppColors.darkNavy : CPalette.bg,
      body: Column(
        children: [
          header,
          Expanded(
            child: RefreshIndicator(
              onRefresh: onRefresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                children: children,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Greeting header: "مرحباً أحمد" + shift/role line + translucent role pill
/// that opens the settings screen.
class HomeHeader extends StatelessWidget {
  final UserModel? user;

  const HomeHeader({super.key, required this.user});

  @override
  Widget build(BuildContext context) {
    final role = homeRoleLabel(context, user);
    return CBrandHeader(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.trArgs('home_greeting', {
                    'name': homeFirstName(context, user),
                  }),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${homeShiftLabel(context)} · $role',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Material(
            color: Colors.white.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(30),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const Key('home_support_btn'),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SupportScreen()),
              ),
              child: const Padding(
                padding: EdgeInsets.all(9),
                child: Icon(
                  Icons.headset_mic_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: Colors.white.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(30),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        role,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.settings_rounded,
                      color: Colors.white,
                      size: 16,
                    ),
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
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const HomeShortcut({
    required this.icon,
    required this.label,
    required this.onTap,
  });
}

/// Row of shortcut tiles (icon over label).
class HomeShortcutRow extends StatelessWidget {
  final List<HomeShortcut> items;

  const HomeShortcutRow({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    final iconColor = context.isDarkMode ? CPalette.sky : CPalette.blue;
    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(
            child: CCard(
              radius: 18,
              onTap: items[i].onTap,
              padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(items[i].icon, color: iconColor, size: 24),
                  const SizedBox(height: 8),
                  Text(
                    items[i].label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: cTitleColor(context),
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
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

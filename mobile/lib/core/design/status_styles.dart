import 'package:flutter/material.dart';

import '../../features/assets/domain/enums/machine_status.dart';
import '../../features/work_orders/domain/enums/priority.dart';
import '../../features/work_orders/domain/enums/work_order_status.dart';
import 'cmms_colors.dart';

/// Unified status visual token returned by all status style resolvers.
typedef StatusVisual = ({
  Color fg,
  Color bg,
  IconData icon,
  String labelKey,
});

Color _tonal(Color fg, Brightness brightness) =>
    fg.withValues(alpha: brightness == Brightness.dark ? 0.18 : 0.12);

/// Single source of truth for [WorkOrderStatus] styling.
abstract final class WoStatusStyle {
  static StatusVisual of(
    WorkOrderStatus status, {
    Brightness brightness = Brightness.light,
  }) {
    final c = brightness == Brightness.dark ? CmmsColors.dark : CmmsColors.light;
    final violet = brightness == Brightness.dark
        ? const Color(0xFFA78BFA)
        : const Color(0xFF6D28D9);
    final teal = brightness == Brightness.dark
        ? const Color(0xFF2DD4BF)
        : const Color(0xFF0F766E);

    switch (status) {
      case WorkOrderStatus.open:
        return (
          fg: c.danger,
          bg: _tonal(c.danger, brightness),
          icon: Icons.fiber_new_rounded,
          labelKey: 'cwo_st_open',
        );
      case WorkOrderStatus.assigned:
        return (
          fg: c.info,
          bg: _tonal(c.info, brightness),
          icon: Icons.assignment_ind_rounded,
          labelKey: 'cwo_st_assigned',
        );
      case WorkOrderStatus.inProgress:
        return (
          fg: violet,
          bg: _tonal(violet, brightness),
          icon: Icons.build_circle_rounded,
          labelKey: 'cwo_st_inProgress',
        );
      case WorkOrderStatus.pendingParts:
        return (
          fg: c.warning,
          bg: _tonal(c.warning, brightness),
          icon: Icons.hourglass_top_rounded,
          labelKey: 'cwo_st_pendingParts',
        );
      case WorkOrderStatus.completed:
        return (
          fg: teal,
          bg: _tonal(teal, brightness),
          icon: Icons.task_alt_rounded,
          labelKey: 'cwo_st_completed',
        );
      case WorkOrderStatus.verified:
        return (
          fg: c.success,
          bg: _tonal(c.success, brightness),
          icon: Icons.verified_rounded,
          labelKey: 'cwo_st_verified',
        );
      case WorkOrderStatus.verifiedClosed:
        return (
          fg: c.inkMuted,
          bg: _tonal(c.inkMuted, brightness),
          icon: Icons.lock_outline_rounded,
          labelKey: 'cwo_st_verifiedClosed',
        );
    }
  }
}

/// Single source of truth for [Priority] styling.
abstract final class PriorityStyle {
  static StatusVisual of(
    Priority priority, {
    Brightness brightness = Brightness.light,
  }) {
    final c = brightness == Brightness.dark ? CmmsColors.dark : CmmsColors.light;
    switch (priority) {
      case Priority.critical:
        return (
          fg: c.danger,
          bg: _tonal(c.danger, brightness),
          icon: Icons.priority_high_rounded,
          labelKey: 'cwo_pr_critical',
        );
      case Priority.high:
        return (
          fg: c.accent,
          bg: _tonal(c.accent, brightness),
          icon: Icons.keyboard_double_arrow_up_rounded,
          labelKey: 'cwo_pr_high',
        );
      case Priority.medium:
        return (
          fg: c.warning,
          bg: _tonal(c.warning, brightness),
          icon: Icons.drag_handle_rounded,
          labelKey: 'cwo_pr_medium',
        );
      case Priority.low:
        return (
          fg: c.info,
          bg: _tonal(c.info, brightness),
          icon: Icons.keyboard_arrow_down_rounded,
          labelKey: 'cwo_pr_low',
        );
    }
  }
}

/// Single source of truth for [MachineStatus] styling.
abstract final class MachineStatusStyle {
  static StatusVisual of(
    MachineStatus status, {
    Brightness brightness = Brightness.light,
  }) {
    final c = brightness == Brightness.dark ? CmmsColors.dark : CmmsColors.light;
    final violet = brightness == Brightness.dark
        ? const Color(0xFFA78BFA)
        : const Color(0xFF6D28D9);
    switch (status) {
      case MachineStatus.running:
        return (
          fg: c.success,
          bg: _tonal(c.success, brightness),
          icon: Icons.play_circle_rounded,
          labelKey: 'c_status_running',
        );
      case MachineStatus.idle:
        return (
          fg: c.warning,
          bg: _tonal(c.warning, brightness),
          icon: Icons.pause_circle_rounded,
          labelKey: 'c_status_idle',
        );
      case MachineStatus.downtimeProcess:
        return (
          fg: c.accent,
          bg: _tonal(c.accent, brightness),
          icon: Icons.report_problem_rounded,
          labelKey: 'c_status_stopped',
        );
      case MachineStatus.downtimeMaintenance:
        return (
          fg: c.danger,
          bg: _tonal(c.danger, brightness),
          icon: Icons.error_rounded,
          labelKey: 'c_status_breakdown',
        );
      case MachineStatus.underRepair:
        return (
          fg: violet,
          bg: _tonal(violet, brightness),
          icon: Icons.handyman_rounded,
          labelKey: 'c_status_repair',
        );
      case MachineStatus.partial:
        final cyan = brightness == Brightness.dark ? const Color(0xFF67D4E6) : const Color(0xFF0E7490);
        return (
          fg: cyan,
          bg: _tonal(cyan, brightness),
          icon: Icons.speed_rounded,
          labelKey: 'c_status_partial',
        );
      case MachineStatus.preventiveMaintenance:
        return (
          fg: c.info,
          bg: _tonal(c.info, brightness),
          icon: Icons.event_available_rounded,
          labelKey: 'c_status_pm',
        );
      case MachineStatus.offline:
        return (
          fg: c.inkMuted,
          bg: _tonal(c.inkMuted, brightness),
          icon: Icons.power_settings_new_rounded,
          labelKey: 'c_status_offline',
        );
    }
  }
}

/// Single source of truth for support ticket status styling.
abstract final class TicketStatusStyle {
  static const List<String> allStatuses = [
    'open',
    'in_review',
    'resolved',
    'closed',
  ];

  static StatusVisual of(
    String status, {
    Brightness brightness = Brightness.light,
  }) {
    final c = brightness == Brightness.dark ? CmmsColors.dark : CmmsColors.light;
    switch (status.trim().toLowerCase()) {
      case 'open':
        return (
          fg: c.info,
          bg: _tonal(c.info, brightness),
          icon: Icons.mark_email_unread_rounded,
          labelKey: 'support_status_open',
        );
      case 'in_review':
        return (
          fg: c.warning,
          bg: _tonal(c.warning, brightness),
          icon: Icons.manage_search_rounded,
          labelKey: 'support_status_in_review',
        );
      case 'resolved':
        return (
          fg: c.success,
          bg: _tonal(c.success, brightness),
          icon: Icons.check_circle_rounded,
          labelKey: 'support_status_resolved',
        );
      case 'closed':
      default:
        return (
          fg: c.inkMuted,
          bg: _tonal(c.inkMuted, brightness),
          icon: Icons.archive_rounded,
          labelKey: 'support_status_closed',
        );
    }
  }
}

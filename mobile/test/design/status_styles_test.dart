import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/design/status_styles.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/machine_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';

void main() {
  for (final brightness in Brightness.values) {
    group('StatusStyles (${brightness.name})', () {
      test('every WorkOrderStatus has unique (fg, icon) pair', () {
        final seen = <(Color, IconData)>{};
        for (final s in WorkOrderStatus.values) {
          final v = WoStatusStyle.of(s, brightness: brightness);
          expect(v.labelKey, isNotEmpty);
          expect(
            seen.add((v.fg, v.icon)),
            isTrue,
            reason: 'Duplicate (fg, icon) for WorkOrderStatus.$s',
          );
        }
      });

      test('every Priority has unique (fg, icon) pair', () {
        final seen = <(Color, IconData)>{};
        for (final p in Priority.values) {
          final v = PriorityStyle.of(p, brightness: brightness);
          expect(v.labelKey, isNotEmpty);
          expect(
            seen.add((v.fg, v.icon)),
            isTrue,
            reason: 'Duplicate (fg, icon) for Priority.$p',
          );
        }
      });

      test('every MachineStatus has unique (fg, icon) pair', () {
        final seen = <(Color, IconData)>{};
        for (final m in MachineStatus.values) {
          final v = MachineStatusStyle.of(m, brightness: brightness);
          expect(v.labelKey, isNotEmpty);
          expect(
            seen.add((v.fg, v.icon)),
            isTrue,
            reason: 'Duplicate (fg, icon) for MachineStatus.$m',
          );
        }
      });

      test('every support ticket status has unique (fg, icon) pair', () {
        final seen = <(Color, IconData)>{};
        for (final t in TicketStatusStyle.allStatuses) {
          final v = TicketStatusStyle.of(t, brightness: brightness);
          expect(v.labelKey, isNotEmpty);
          expect(
            seen.add((v.fg, v.icon)),
            isTrue,
            reason: 'Duplicate (fg, icon) for TicketStatus "$t"',
          );
        }
      });
    });
  }
}

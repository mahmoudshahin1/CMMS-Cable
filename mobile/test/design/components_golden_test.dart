import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/design/components/components.dart';
import 'package:orning_and_evening_remembrances/core/design/tokens.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/machine_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';

Future<void> _loadBundledFonts() async {
  Future<void> loadFamily(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final path in files) {
      final bytes = await File(path).readAsBytes();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }

  await loadFamily('Inter', [
    'assets/fonts/Inter-Regular.ttf',
    'assets/fonts/Inter-Medium.ttf',
    'assets/fonts/Inter-SemiBold.ttf',
    'assets/fonts/Inter-Bold.ttf',
  ]);
  await loadFamily('Cairo', [
    'assets/fonts/Cairo-Regular.ttf',
    'assets/fonts/Cairo-SemiBold.ttf',
    'assets/fonts/Cairo-Bold.ttf',
    'assets/fonts/Cairo-ExtraBold.ttf',
  ]);
}

Widget _buildGallery(Brightness brightness) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: const Locale('en'),
    theme: AppTheme.build(brightness, const Locale('en')),
    home: Scaffold(
      body: Column(
        children: [
          const ScreenHeader.hero(
            title: 'CMMS Design System',
            subtitle: 'Industrial Instrument Panel',
            showWatermark: false,
            includeTopSafeArea: false,
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppSpace.md),
              children: [
                const AppSearchField(hintText: 'Search WO or machine...'),
                const SizedBox(height: AppSpace.sm),
                SegmentedTabs<String>(
                  selected: 'active',
                  onChanged: (_) {},
                  items: const [
                    SegmentedTabItem(value: 'all', label: 'All', count: 18),
                    SegmentedTabItem(value: 'active', label: 'Active', count: 7),
                    SegmentedTabItem(value: 'overdue', label: 'Overdue', count: 2),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                Row(
                  children: [
                    Expanded(
                      child: StatTile(
                        label: 'Open Requests',
                        value: '7',
                        icon: Icons.assignment_outlined,
                        onTap: () {},
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    Expanded(
                      child: StatTile(
                        label: 'MTTR Avg',
                        value: '42m',
                        icon: Icons.timer_outlined,
                        tone: const Color(0xFF0E7A46),
                        onTap: () {},
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                SectionHeader(
                  title: 'Priority Queue',
                  count: 2,
                  actionLabel: 'View all',
                  onAction: () {},
                ),
                const SizedBox(height: AppSpace.xs),
                Builder(
                  builder: (context) => RecordRow(
                    code: 'WO-1042 · DRW-01',
                    title: 'Main drive belt tension drop',
                    subtitle: 'Drawing · Assigned to M. Hassan',
                    accentColor: const Color(0xFFDC2626),
                    badges: [
                      StatusChip.workOrder(
                        context,
                        WorkOrderStatus.inProgress,
                        compact: true,
                      ),
                      const PriorityChip(
                        priority: Priority.critical,
                        compact: true,
                      ),
                    ],
                    onTap: () {},
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
                Builder(
                  builder: (context) => Wrap(
                    spacing: AppSpace.xs,
                    runSpacing: AppSpace.xs,
                    children: [
                      StatusChip.machine(context, MachineStatus.running),
                      StatusChip.machine(
                        context,
                        MachineStatus.downtimeMaintenance,
                      ),
                      StatusChip.ticket(context, 'open'),
                      const PriorityChip(priority: Priority.high),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpace.md),
                const AppCard(
                  variant: AppCardVariant.outlined,
                  child: Column(
                    children: [
                      KeyValueRow(
                        icon: Icons.precision_manufacturing_outlined,
                        label: 'Machine',
                        value: 'DRW-01',
                        showDivider: true,
                      ),
                      KeyValueRow(
                        icon: Icons.person_outline_rounded,
                        label: 'Technician',
                        value: 'M. Hassan',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpace.md),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.sm,
                  children: [
                    AppButton.primary(label: 'Primary', onPressed: () {}),
                    AppButton.tonal(label: 'Tonal', onPressed: () {}),
                    AppButton.outline(label: 'Outline', onPressed: () {}),
                    AppButton.danger(label: 'Danger', onPressed: () {}),
                    AppButton.text(label: 'Text', onPressed: () {}),
                  ],
                ),
              ],
            ),
          ),
          StickyActionBar(
            secondary: AppButton.outline(label: 'Hold', onPressed: () {}),
            primary: AppButton.primary(
              label: 'Complete Repair',
              icon: Icons.check_rounded,
              onPressed: () {},
            ),
          ),
        ],
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await _loadBundledFonts();
  });

  for (final brightness in Brightness.values) {
    testWidgets('components gallery golden (${brightness.name})', (tester) async {
      tester.view.physicalSize = const Size(412, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_buildGallery(brightness));
      await tester.pumpAndSettle();

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('../goldens/components_${brightness.name}.png'),
      );
    });
  }
}

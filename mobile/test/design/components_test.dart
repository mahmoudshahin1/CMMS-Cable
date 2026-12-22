import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/design/components/components.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/machine_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';

Widget _wrap(
  Widget child, {
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  Locale locale = const Locale('en'),
}) {
  return MaterialApp(
    locale: locale,
    theme: AppTheme.build(brightness, locale),
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(360, 800),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  for (final brightness in Brightness.values) {
    final mode = brightness.name;

    testWidgets('AppButton variants render, fire onPressed, and meet 48dp ($mode)',
        (tester) async {
      int taps = 0;
      await tester.pumpWidget(
        _wrap(
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              AppButton.primary(
                label: 'Primary',
                icon: Icons.check_rounded,
                onPressed: () => taps++,
              ),
              AppButton.tonal(label: 'Tonal', onPressed: () => taps++),
              AppButton.outline(label: 'Outline', onPressed: () => taps++),
              AppButton.danger(label: 'Danger', onPressed: () => taps++),
              AppButton.text(label: 'Text', onPressed: () => taps++),
              const AppButton.primary(
                label: 'Loading',
                loading: true,
                onPressed: null,
              ),
            ],
          ),
          brightness: brightness,
        ),
      );

      for (final label in ['Primary', 'Tonal', 'Outline', 'Danger', 'Text']) {
        final finder = find.widgetWithText(AppButton, label);
        expect(finder, findsOneWidget);
        final size = tester.getSize(finder);
        expect(size.height, greaterThanOrEqualTo(48));
        await tester.tap(finder);
      }
      expect(taps, 5);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('AppCard variants render and tappable card meets 48dp ($mode)',
        (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        _wrap(
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const AppCard(
                variant: AppCardVariant.plain,
                child: Text('Plain'),
              ),
              const AppCard(
                variant: AppCardVariant.outlined,
                child: Text('Outlined'),
              ),
              const AppCard(
                variant: AppCardVariant.accentEdge,
                accentColor: Colors.orange,
                child: Text('Accent'),
              ),
              AppCard(
                variant: AppCardVariant.hero,
                onTap: () => tapped = true,
                child: const Text('Hero Tap'),
              ),
            ],
          ),
          brightness: brightness,
        ),
      );

      final heroFinder = find.widgetWithText(AppCard, 'Hero Tap');
      expect(tester.getSize(heroFinder).height, greaterThanOrEqualTo(48));
      await tester.tap(heroFinder);
      expect(tapped, isTrue);
    });

    testWidgets('StatTile shows its number and drawing, and is >=48dp ($mode)',
        (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        _wrap(
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Expanded(
                  child: StatTile(
                    label: 'Open WOs',
                    value: '12',
                    icon: Icons.assignment_outlined,
                    onTap: () => tapped = true,
                  ),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: StatTile(
                    label: 'Static',
                    value: '4',
                    icon: Icons.check_circle_outline,
                  ),
                ),
              ],
            ),
          ),
          brightness: brightness,
        ),
      );

      expect(find.text('12'), findsOneWidget);
      expect(find.byType(IsoIcon), findsNWidgets(2));
      final tileFinder = find.widgetWithText(StatTile, 'Open WOs');
      expect(tester.getSize(tileFinder).height, greaterThanOrEqualTo(48));
      await tester.tap(tileFinder);
      expect(tapped, isTrue);
    });

    testWidgets('StatusChip and PriorityChip render all types ($mode)',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (context) => Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatusChip.workOrder(context, WorkOrderStatus.inProgress),
                StatusChip.machine(context, MachineStatus.running),
                StatusChip.ticket(context, 'open'),
                const PriorityChip(priority: Priority.critical),
              ],
            ),
          ),
          brightness: brightness,
        ),
      );

      expect(find.byType(StatusChip), findsNWidgets(3));
      expect(find.byType(PriorityChip), findsOneWidget);
    });

    testWidgets('RecordRow, KeyValueRow, SectionHeader, ScreenHeader ($mode)',
        (tester) async {
      bool rowTapped = false;
      bool headerActionTapped = false;

      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              const ScreenHeader.hero(
                title: 'Technician Home',
                subtitle: 'Morning Shift',
                showWatermark: false,
                includeTopSafeArea: false,
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    SectionHeader(
                      title: 'My Queue',
                      count: 3,
                      actionLabel: 'View all',
                      onAction: () => headerActionTapped = true,
                    ),
                    const SizedBox(height: 8),
                    RecordRow(
                      code: 'WO-1042 · DRW-01',
                      title: 'Main motor overheating',
                      subtitle: 'Drawing Department',
                      accentColor: Colors.red,
                      onTap: () => rowTapped = true,
                    ),
                    const SizedBox(height: 8),
                    const KeyValueRow(
                      icon: Icons.precision_manufacturing_outlined,
                      label: 'Machine',
                      value: 'DRW-01',
                      showDivider: true,
                    ),
                  ],
                ),
              ),
              StickyActionBar(
                primary: AppButton.primary(
                  label: 'Complete',
                  onPressed: () {},
                ),
              ),
            ],
          ),
          brightness: brightness,
        ),
      );

      final rowFinder = find.byType(RecordRow);
      expect(tester.getSize(rowFinder).height, greaterThanOrEqualTo(48));
      await tester.tap(rowFinder);
      expect(rowTapped, isTrue);

      await tester.tap(find.text('View all'));
      expect(headerActionTapped, isTrue);
    });

    testWidgets('AppSearchField, SegmentedTabs, States, and showAppSheet ($mode)',
        (tester) async {
      final controller = TextEditingController();
      String lastQuery = '';
      String selectedTab = 'all';
      bool retried = false;

      await tester.pumpWidget(
        _wrap(
          StatefulBuilder(
            builder: (context, setState) => ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AppSearchField(
                  controller: controller,
                  hintText: 'Search work orders',
                  onChanged: (v) => lastQuery = v,
                ),
                const SizedBox(height: 12),
                SegmentedTabs<String>(
                  selected: selectedTab,
                  onChanged: (v) => setState(() => selectedTab = v),
                  items: const [
                    SegmentedTabItem(value: 'all', label: 'All', count: 5),
                    SegmentedTabItem(value: 'open', label: 'Open', count: 2),
                    SegmentedTabItem(value: 'done', label: 'Done', count: 3),
                  ],
                ),
                const SizedBox(height: 12),
                const LoadingView(itemCount: 1),
                const EmptyView(
                  icon: Icons.inbox_outlined,
                  title: 'Nothing here',
                  subtitle: 'All caught up',
                ),
                ErrorView(
                  message: 'Connection failed',
                  onRetry: () => retried = true,
                  retryLabel: 'Retry',
                ),
                AppButton.tonal(
                  label: 'Open Sheet',
                  onPressed: () => showAppSheet<void>(
                    context,
                    title: 'Assign Technician',
                    body: (_) => const Text('Sheet body content'),
                    actions: [
                      AppButton.primary(
                        label: 'Confirm',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          brightness: brightness,
        ),
      );

      expect(
        tester.getSize(find.byType(AppSearchField)).height,
        greaterThanOrEqualTo(48),
      );
      await tester.enterText(find.byType(TextField), 'DRW');
      await tester.pump();
      expect(lastQuery, 'DRW');

      await tester.tap(find.text('Open'));
      await tester.pump();
      expect(selectedTab, 'open');

      await tester.scrollUntilVisible(
        find.text('Retry'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      expect(retried, isTrue);

      await tester.scrollUntilVisible(
        find.text('Open Sheet'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Sheet'));
      await tester.pumpAndSettle();
      expect(find.text('Assign Technician'), findsOneWidget);
      expect(find.text('Sheet body content'), findsOneWidget);
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      expect(find.text('Assign Technician'), findsNothing);

      controller.dispose();
    });
  }

  testWidgets('All components render at textScale 1.3 on 360dp with no overflow',
      (tester) async {
    final errors = <FlutterErrorDetails>[];
    final prevHandler = FlutterError.onError;
    FlutterError.onError = (details) => errors.add(details);
    addTearDown(() => FlutterError.onError = prevHandler);

    await tester.pumpWidget(
      _wrap(
        Column(
          children: [
            const ScreenHeader.compact(
              title: 'Work Orders Management',
              subtitle: 'Drawing & Stranding Department',
              includeTopSafeArea: false,
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const AppSearchField(hintText: 'Search by WO or machine code'),
                  const SizedBox(height: 12),
                  SegmentedTabs<String>(
                    selected: 'all',
                    onChanged: (_) {},
                    items: const [
                      SegmentedTabItem(value: 'all', label: 'All', count: 14),
                      SegmentedTabItem(value: 'req', label: 'Requests', count: 5),
                      SegmentedTabItem(value: 'act', label: 'Active', count: 6),
                      SegmentedTabItem(value: 'ovd', label: 'Overdue', count: 3),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: StatTile(
                          label: 'Active Orders',
                          value: '14',
                          icon: Icons.build_outlined,
                          onTap: () {},
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StatTile(
                          label: 'Waiting Review',
                          value: '3',
                          icon: Icons.fact_check_outlined,
                          onTap: () {},
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SectionHeader(
                    title: 'Assigned Work Orders',
                    count: 14,
                    actionLabel: 'See all',
                    onAction: () {},
                  ),
                  const SizedBox(height: 8),
                  Builder(
                    builder: (context) => RecordRow(
                      code: 'WO-2048 · STR-04',
                      title: 'Bearing vibration exceeded threshold on main shaft',
                      subtitle: 'Stranding Department · Assigned to Ahmed',
                      accentColor: Colors.red,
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
                  const SizedBox(height: 8),
                  const AppCard(
                    child: KeyValueRow(
                      icon: Icons.schedule_outlined,
                      label: 'Downtime Duration',
                      value: '1h 25m',
                    ),
                  ),
                ],
              ),
            ),
            StickyActionBar(
              secondary: AppButton.outline(label: 'Hold', onPressed: () {}),
              primary: AppButton.primary(
                label: 'Complete Repair',
                onPressed: () {},
              ),
            ),
          ],
        ),
        textScale: 1.3,
      ),
    );

    await tester.pumpAndSettle();
    expect(errors, isEmpty);
  });

  testWidgets('Three StatTiles in an IntrinsicHeight row have identical height at textScale 1.3',
      (tester) async {
    await tester.pumpWidget(
      _wrap(
        Padding(
          padding: const EdgeInsets.all(16),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: StatTile(
                    key: const Key('st_1'),
                    label: 'Stopped Machines Right Now',
                    value: '3',
                    icon: Icons.warning_amber_rounded,
                    onTap: () {},
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StatTile(
                    key: const Key('st_2'),
                    label: 'Requests',
                    value: '0',
                    icon: Icons.notifications_outlined,
                    onTap: () {},
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StatTile(
                    key: const Key('st_3'),
                    label: 'WOs',
                    value: '1',
                    icon: Icons.assignment_outlined,
                    onTap: () {},
                  ),
                ),
              ],
            ),
          ),
        ),
        textScale: 1.3,
      ),
    );
    await tester.pumpAndSettle();

    final h1 = tester.getSize(find.byKey(const Key('st_1'))).height;
    final h2 = tester.getSize(find.byKey(const Key('st_2'))).height;
    final h3 = tester.getSize(find.byKey(const Key('st_3'))).height;
    expect(h1, equals(h2));
    expect(h2, equals(h3));
  });
}

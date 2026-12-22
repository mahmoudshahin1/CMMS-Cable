import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/design/components/components.dart';
import 'package:orning_and_evening_remembrances/core/design/tokens.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
import 'package:orning_and_evening_remembrances/features/assets/domain/enums/machine_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';

import '../helpers/golden_fonts.dart';

Widget _buildGallery(Brightness brightness, {Locale locale = const Locale('en')}) {
  final isAr = locale.languageCode == 'ar';
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: locale,
    supportedLocales: const [Locale('ar'), Locale('en')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: AppTheme.build(brightness, locale),
    home: Directionality(
      textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
      body: Column(
        children: [
          ScreenHeader.hero(
            title: isAr ? 'نظام التصميم' : 'CMMS Design System',
            subtitle: isAr ? 'لوحة قيادة صناعية' : 'Industrial Instrument Panel',
            showWatermark: false,
            includeTopSafeArea: false,
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(AppSpace.md),
              children: [
                AppSearchField(
                  hintText: isAr
                      ? 'ابحث بأمر الصيانة أو الماكينة...'
                      : 'Search WO or machine...',
                ),
                const SizedBox(height: AppSpace.sm),
                SegmentedTabs<String>(
                  selected: 'active',
                  onChanged: (_) {},
                  items: [
                    SegmentedTabItem(
                      value: 'all',
                      label: isAr ? 'الكل' : 'All',
                      count: 18,
                    ),
                    SegmentedTabItem(
                      value: 'active',
                      label: isAr ? 'جارية' : 'Active',
                      count: 7,
                    ),
                    SegmentedTabItem(
                      value: 'overdue',
                      label: isAr ? 'متأخرة' : 'Overdue',
                      count: 2,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                Row(
                  children: [
                    Expanded(
                      child: StatTile(
                        label: isAr ? 'بلاغات مفتوحة' : 'Open Requests',
                        value: '7',
                        icon: Icons.assignment_outlined,
                        onTap: () {},
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    Expanded(
                      child: StatTile(
                        label: isAr ? 'متوسط الإصلاح' : 'MTTR Avg',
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
                  title: isAr ? 'قائمة الأولويات' : 'Priority Queue',
                  count: 2,
                  actionLabel: isAr ? 'عرض الكل' : 'View all',
                  onAction: () {},
                ),
                const SizedBox(height: AppSpace.xs),
                Builder(
                  builder: (context) => RecordRow(
                    code: 'WO-1042 · DRW-01',
                    title: isAr
                        ? 'انخفاض شد سير المحرك الرئيسي'
                        : 'Main drive belt tension drop',
                    subtitle: isAr
                        ? 'قسم السحب · مسند إلى م. حسن'
                        : 'Drawing · Assigned to M. Hassan',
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
                AppCard(
                  variant: AppCardVariant.outlined,
                  child: Column(
                    children: [
                      KeyValueRow(
                        icon: Icons.precision_manufacturing_outlined,
                        label: isAr ? 'الماكينة' : 'Machine',
                        value: 'DRW-01',
                        showDivider: true,
                      ),
                      KeyValueRow(
                        icon: Icons.person_outline_rounded,
                        label: isAr ? 'الفني' : 'Technician',
                        value: isAr ? 'م. حسن' : 'M. Hassan',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpace.md),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.sm,
                  children: [
                    AppButton.primary(
                      label: isAr ? 'أساسي' : 'Primary',
                      onPressed: () {},
                    ),
                    AppButton.tonal(
                      label: isAr ? 'ثانوي' : 'Tonal',
                      onPressed: () {},
                    ),
                    AppButton.outline(
                      label: isAr ? 'محدد' : 'Outline',
                      onPressed: () {},
                    ),
                    AppButton.danger(
                      label: isAr ? 'حذف' : 'Danger',
                      onPressed: () {},
                    ),
                    AppButton.text(
                      label: isAr ? 'نصي' : 'Text',
                      onPressed: () {},
                    ),
                  ],
                ),
              ],
            ),
          ),
          StickyActionBar(
            secondary: AppButton.outline(
              label: isAr ? 'تعليق' : 'Hold',
              onPressed: () {},
            ),
            primary: AppButton.primary(
              label: isAr ? 'إنهاء الإصلاح' : 'Complete Repair',
              icon: Icons.check_rounded,
              onPressed: () {},
            ),
          ),
        ],
      ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await loadGoldenFonts();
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

  testWidgets('components gallery golden (light, ar RTL)', (tester) async {
    expect(Icons.chevron_right_rounded.matchTextDirection, isTrue);
    tester.view.physicalSize = const Size(412, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _buildGallery(Brightness.light, locale: const Locale('ar')),
    );
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../goldens/components_light_ar.png'),
    );
  });
}

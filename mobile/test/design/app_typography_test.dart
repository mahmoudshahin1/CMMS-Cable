import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/design/app_typography.dart';
import 'package:orning_and_evening_remembrances/core/design/cmms_colors.dart';
import 'package:orning_and_evening_remembrances/core/theme/text_theme_factory.dart';

void main() {
  group('AppTypography & bundled offline fonts', () {
    test('uses Cairo for Arabic and Inter for English', () {
      final arTheme = buildCmmsTextTheme(
        locale: const Locale('ar'),
        colors: CmmsColors.light,
      );
      final enTheme = buildCmmsTextTheme(
        locale: const Locale('en'),
        colors: CmmsColors.light,
      );

      expect(arTheme.bodyMedium?.fontFamily, 'Cairo');
      expect(arTheme.displaySmall?.fontFamily, 'Cairo');
      expect(enTheme.bodyMedium?.fontFamily, 'Inter');
      expect(enTheme.displaySmall?.fontFamily, 'Inter');

      final factoryAr = TextThemeFactory.buildTextTheme(
        brightness: Brightness.light,
        locale: const Locale('ar'),
        textColor: CmmsColors.light.ink,
      );
      final factoryEn = TextThemeFactory.buildTextTheme(
        brightness: Brightness.dark,
        locale: const Locale('en'),
        textColor: CmmsColors.dark.ink,
      );
      expect(factoryAr.bodyMedium?.fontFamily, 'Cairo');
      expect(factoryEn.bodyMedium?.fontFamily, 'Inter');
    });

    testWidgets('AppText exposes all 6 semantic styles with exact sizes', (
      tester,
    ) async {
      late TextStyle d, t, h, b, l, c;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            textTheme: buildCmmsTextTheme(
              locale: const Locale('ar'),
              colors: CmmsColors.light,
            ),
            extensions: const [CmmsColors.light],
          ),
          home: Builder(
            builder: (context) {
              d = AppText.display(context);
              t = AppText.title(context);
              h = AppText.heading(context);
              b = AppText.body(context);
              l = AppText.label(context);
              c = AppText.caption(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(d.fontSize, 28);
      expect(d.fontWeight, FontWeight.w700);
      expect(t.fontSize, 20);
      expect(t.fontWeight, FontWeight.w700);
      expect(h.fontSize, 16);
      expect(h.fontWeight, FontWeight.w700);
      expect(b.fontSize, 15);
      expect(b.fontWeight, FontWeight.w400);
      expect(l.fontSize, 13);
      expect(l.fontWeight, FontWeight.w600);
      expect(c.fontSize, 12);
      expect(c.fontWeight, FontWeight.w500);
    });
  });
}

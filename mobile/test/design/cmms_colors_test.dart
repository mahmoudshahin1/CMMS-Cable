import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/design/cmms_colors.dart';
import 'package:orning_and_evening_remembrances/core/design/contrast.dart';

void main() {
  group('contrastRatio (WCAG 2.1)', () {
    test('black on white is 21:1 and identical colours are 1:1', () {
      expect(contrastRatio(Colors.black, Colors.white), closeTo(21.0, 0.01));
      expect(contrastRatio(Colors.white, Colors.white), closeTo(1.0, 0.01));
    });
  });

  group('CmmsColors ThemeExtension', () {
    test('copyWith and lerp round-trip cleanly', () {
      final copy = CmmsColors.light.copyWith(brand: const Color(0xFF123456));
      expect(copy.brand, const Color(0xFF123456));
      expect(copy.bg, CmmsColors.light.bg);

      expect(CmmsColors.light.lerp(CmmsColors.dark, 0.0), CmmsColors.light);
      expect(CmmsColors.light.lerp(CmmsColors.dark, 1.0), CmmsColors.dark);
      final mid = CmmsColors.light.lerp(CmmsColors.dark, 0.5);
      expect(mid.bg, isNot(CmmsColors.light.bg));
      expect(mid.bg, isNot(CmmsColors.dark.bg));
    });

    for (final entry in {
      'light': CmmsColors.light,
      'dark': CmmsColors.dark,
    }.entries) {
      final name = entry.key;
      final c = entry.value;

      test('$name ink/background pairs meet >= 4.5:1 WCAG AA contrast', () {
        expect(contrastRatio(c.ink, c.bg), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(c.ink, c.surface), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(c.ink, c.surfaceAlt), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(c.inkMuted, c.bg), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(c.inkMuted, c.surface), greaterThanOrEqualTo(4.5));
        expect(contrastRatio(c.onBrand, c.brand), greaterThanOrEqualTo(4.5));
        expect(
          contrastRatio(Colors.white, c.brandStrong),
          greaterThanOrEqualTo(4.5),
        );
      });

      test('$name status and accent colours on surface meet >= 3.0:1', () {
        for (final fg in [c.brand, c.accent, c.info, c.success, c.warning, c.danger]) {
          expect(contrastRatio(fg, c.surface), greaterThanOrEqualTo(3.0));
          expect(contrastRatio(fg, c.bg), greaterThanOrEqualTo(3.0));
        }
      });
    }
  });
}

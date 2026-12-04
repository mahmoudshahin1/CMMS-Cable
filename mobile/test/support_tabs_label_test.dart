import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
import 'package:orning_and_evening_remembrances/features/support/data/support_repository.dart';
import 'package:orning_and_evening_remembrances/features/support/presentation/screens/support_screen.dart';

import 'helpers/golden_fonts.dart';

class _EmptySupportRepo extends SupportRepository {
  @override
  Future<List<SupportTicket>> myTickets() async => const [];
}

/// Visual-QA regression: on a 360 dp phone in Arabic with real Cairo fonts,
/// the Support screen's first segmented tab ("رسالة جديدة / شكوى جديدة")
/// truncated to "رسالة جديدة / شكوى ج...". Both tab labels must fit without
/// ellipsis.
void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('support segmented tab labels fit without ellipsis at 360 dp Arabic',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.build(Brightness.light, const Locale('ar')),
        home: SupportScreen(repository: _EmptySupportRepo()),
      ),
    );
    await tester.pumpAndSettle();

    for (final key in const [Key('support_tab_new'), Key('support_tab_mine')]) {
      final tab = find.byKey(key);
      expect(tab, findsOneWidget);
      final textFinder = find.descendant(
        of: find.descendant(of: tab, matching: find.byType(Text)),
        matching: find.byType(RichText),
      );
      expect(textFinder, findsOneWidget);
      final renderParagraph = tester.renderObject<RenderParagraph>(textFinder);
      expect(
        renderParagraph.didExceedMaxLines,
        isFalse,
        reason: 'Support tab $key must not truncate with ellipsis at 360 dp',
      );
    }
    expect(tester.takeException(), isNull);
  });
}

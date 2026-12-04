import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/theme/app_theme.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/repair/pending_parts_sheet.dart';

import 'helpers/golden_fonts.dart';

/// Visual-QA regression: on a 360 dp phone in Arabic with real Cairo fonts,
/// the pending-parts sheet's primary button used to truncate to
/// "تأكيد انتظار قط...". The button label must render completely without
/// ellipsis.
void main() {
  setUpAll(loadGoldenFonts);

  testWidgets('pending parts confirm button fits without ellipsis at 360 dp Arabic',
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
        home: Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showPendingPartsSheet(ctx),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final confirmBtn = find.byKey(const Key('pp_confirm_btn'));
    expect(confirmBtn, findsOneWidget);

    final textFinder = find.descendant(
      of: find.descendant(of: confirmBtn, matching: find.byType(Text)),
      matching: find.byType(RichText),
    );
    expect(textFinder, findsOneWidget);
    final renderParagraph = tester.renderObject<RenderParagraph>(textFinder);
    expect(
      renderParagraph.didExceedMaxLines,
      isFalse,
      reason: 'Confirm button label must not truncate with ellipsis at 360 dp',
    );
    expect(tester.takeException(), isNull);
  });
}

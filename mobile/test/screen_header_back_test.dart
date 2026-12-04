import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/design/components/screen_header.dart';

/// Regression: a dialog (e.g. the onboarding tour) shown over a tab root made
/// the root's ScreenHeader grow a back arrow, because the check used
/// Navigator.canPop(). It must depend on the screen's own route instead.
void main() {
  testWidgets('root header stays without back button while a dialog is open',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                const ScreenHeader.compact(title: 'Root'),
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const AlertDialog(content: Text('Tour')),
                  ),
                  child: const Text('Open dialog'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('screen_header_back_btn')), findsNothing);

    await tester.tap(find.text('Open dialog'));
    await tester.pumpAndSettle();
    expect(find.text('Tour'), findsOneWidget);
    expect(find.byKey(const Key('screen_header_back_btn')), findsNothing);
  });
}

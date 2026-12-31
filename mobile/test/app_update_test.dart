import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/features/update/app_release.dart';
import 'package:orning_and_evening_remembrances/features/update/update_notice.dart';

void main() {
  test('the build number in the app is the one in pubspec.yaml', () {
    final version = RegExp(r'^version:\s*[0-9.]+\+(\d+)', multiLine: true)
        .firstMatch(File('pubspec.yaml').readAsStringSync());
    expect(int.parse(version!.group(1)!), kAppBuild);
  });

  test('only a newer build counts, and a web page is not a version', () {
    expect(AppRelease.newer('{"version":"1.7.0","build":14}', than: 13)?.build, 14);
    expect(AppRelease.newer('{"version":"1.6.0","build":13}', than: 13), isNull);
    expect(AppRelease.newer('{"build":"14"}', than: 13), isNull);
    expect(AppRelease.newer('<!DOCTYPE html><html></html>', than: 13), isNull);
    expect(AppRelease.newer('[]', than: 13), isNull);
  });

  testWidgets('offers the download, and can be put off', (tester) async {
    final opened = <Uri>[];
    var now = DateTime(2027, 1, 1, 8);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => UpdateNotice(
        now: () => now,
        check: () async => const AppRelease(99, '9.9.0'),
        open: (url) async {
          opened.add(url);
          return true;
        },
        child: child!,
      ),
      home: const Scaffold(body: Text('home')),
    ));
    await tester.pump();
    expect(find.byKey(const ValueKey('update-notice')), findsOneWidget);
    expect(find.text('home'), findsOneWidget);

    await tester.tap(find.text('Update'));
    await tester.pump();
    expect(opened.single.path, endsWith('/downloads/cmms-mobile.apk'));
    expect(opened.single.query, 'v=99');

    await tester.tap(find.text('Later'));
    await tester.pump();
    expect(find.byKey(const ValueKey('update-notice')), findsNothing);

    // The next shift is told again.
    now = now.add(const Duration(hours: 9));
    await tester.pump(const Duration(hours: 1));
    await tester.pump();
    expect(find.byKey(const ValueKey('update-notice')), findsOneWidget);
  });

  testWidgets('stays quiet when there is nothing newer or no server', (tester) async {
    for (final check in <Future<AppRelease?> Function()>[
      () async => null,
      () async => throw const SocketException('down'),
    ]) {
      await tester.pumpWidget(MaterialApp(
        home: UpdateNotice(key: UniqueKey(), check: check, child: const Text('home')),
      ));
      await tester.pump();
      expect(find.byKey(const ValueKey('update-notice')), findsNothing);
      expect(find.text('home'), findsOneWidget);
    }
  });
}

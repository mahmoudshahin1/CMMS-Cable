import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/widgets/settings/system_info_card.dart';
import 'package:orning_and_evening_remembrances/features/update/app_download.dart';
import 'package:orning_and_evening_remembrances/features/update/app_release.dart';
import 'package:orning_and_evening_remembrances/features/update/app_update.dart';
import 'package:orning_and_evening_remembrances/features/update/update_notice.dart';

final _apk = Uint8List.fromList(List.generate(300000, (i) => i * 7 % 251));
const _print = 'aabbccddeeff00112233445566778899aabbccddeeff00112233445566778899';
final _release = AppRelease(99, '9.9.0', size: _apk.length, sha256: _print);

/// A server for one file: answers ranges, and breaks the line after [drops] bytes, one entry for each request.
class _Server {
  final List<int?> drops;
  final bool ranges;
  final asked = <String?>[];
  _Server({this.drops = const [], this.ranges = true});

  http.Client client() => MockClient.streaming((request, _) async {
        final range = request.headers['range'];
        final drop = asked.length < drops.length ? drops[asked.length] : null;
        asked.add(range);
        final from = range == null || !ranges ? 0 : int.parse(RegExp(r'\d+').firstMatch(range)!.group(0)!);
        final rest = _apk.sublist(from);
        Stream<List<int>> body() async* {
          for (var i = 0; i < rest.length; i += 50000) {
            if (drop != null && i >= drop) throw const SocketException('gone');
            yield rest.sublist(i, i + 50000 > rest.length ? rest.length : i + 50000);
          }
        }

        return http.StreamedResponse(body(), from > 0 ? 206 : 200, contentLength: rest.length, headers: {
          'content-type': 'application/vnd.android.package-archive',
          if (from > 0) 'content-range': 'bytes $from-${_apk.length - 1}/${_apk.length}',
        });
      });
}

class _Phone extends UpdatePhone {
  final Directory dir;
  bool may = true;
  String verdict = 'ok';
  int free = 1 << 30;
  final did = <String>[];
  _Phone(this.dir);

  @override
  bool get installs => true;
  @override
  Future<Directory> folder() async => dir;
  @override
  Future<int?> room() async => free;
  @override
  Future<bool> allowed() async => may;
  @override
  Future<void> allow() async => did.add('allow');
  @override
  Future<String> check(String path, String? sha256) async {
    did.add('check');
    return verdict;
  }

  @override
  Future<void> install(String path) async => did.add('install ${path.split(RegExp(r'[/\\]')).last}');
}

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('cmms_update_'));
  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  Directory folder() => Directory('${root.path}/updates');

  Future<File> bring(_Server server, {AppRelease? release, int? free, bool Function()? stopped}) => downloadApp(
        release ?? _release,
        folder: folder(),
        client: server.client(),
        onProgress: (_, _) {},
        stopped: stopped ?? () => false,
        room: () async => free,
      );
  Matcher fails(UpdateProblem problem) => throwsA(isA<UpdateFailure>().having((f) => f.problem, 'problem', problem));

  group('the version', () {
    test('in the app is the one in pubspec.yaml and the one the server will announce', () {
      final version = RegExp(r'^version:\s*([0-9.]+)\+(\d+)', multiLine: true).firstMatch(File('pubspec.yaml').readAsStringSync())!;
      expect(int.parse(version.group(2)!), kAppBuild);
      expect(version.group(1), kAppVersion);
      expect(File('../deploy/windows/update.ps1').readAsStringSync(), contains("\$Release = '$kAppVersion'"));
    });

    test('only a newer build counts, and a web page is not a version', () {
      expect(AppRelease.newer('{"version":"1.7.0","build":14}', than: 13)?.build, 14);
      expect(AppRelease.newer('{"version":"1.6.0","build":13}', than: 13), isNull);
      expect(AppRelease.newer('{"build":"14"}', than: 13), isNull);
      expect(AppRelease.newer('<!DOCTYPE html><html></html>', than: 13), isNull);
      expect(AppRelease.newer('[]', than: 13), isNull);
    });

    test('says what the file must be; nonsense there is left out', () {
      final known = AppRelease.newer('{"version":"2","build":14,"size":5,"sha256":"${_print.toUpperCase()}"}', than: 13)!;
      expect((known.size, known.sha256), (5, _print));
      final odd = AppRelease.newer('{"version":"2","build":14,"size":-1,"sha256":"x"}', than: 13)!;
      expect((odd.size, odd.sha256), (null, null));
    });
  });

  group('the download', () {
    test('arrives whole, and what an earlier version left goes', () async {
      folder().createSync();
      final old = File('${folder().path}/cmms-14-x.apk')..writeAsStringSync('old');
      final file = await bring(_Server());
      expect(file.readAsBytesSync(), _apk);
      expect(old.existsSync(), isFalse);
      // A second press does not bring it again.
      final again = _Server();
      await bring(again);
      expect(again.asked, isEmpty);
    });

    test('goes on from where the line broke', () async {
      final server = _Server(drops: [100000]);
      await expectLater(bring(server), fails(UpdateProblem.dropped));
      final file = await bring(server);
      expect(server.asked, [null, 'bytes=100000-']);
      expect(file.readAsBytesSync(), _apk);
    });

    test('starts anew on a server that does not know parts', () async {
      final server = _Server(drops: [100000], ranges: false);
      await expectLater(bring(server), fails(UpdateProblem.dropped));
      expect((await bring(server)).readAsBytesSync(), _apk);
    });

    test('never puts parts together when the fingerprint is not known', () async {
      const plain = AppRelease(99, '9.9.0');
      final server = _Server(drops: [100000]);
      await expectLater(bring(server, release: plain), fails(UpdateProblem.dropped));
      expect((await bring(server, release: plain)).readAsBytesSync(), _apk);
      expect(server.asked, [null, null]);
    });

    test('a page instead of the file, a full phone and a line that is down are told apart', () async {
      http.Client page() => MockClient((_) async => http.Response('<html></html>', 200, headers: {'content-type': 'text/html; charset=utf-8'}));
      http.Client down() => MockClient((_) async => throw const SocketException('down'));
      Future<File> from(http.Client client) =>
          downloadApp(_release, folder: folder(), client: client, onProgress: (_, _) {}, stopped: () => false);
      await expectLater(from(page()), fails(UpdateProblem.notThere));
      await expectLater(from(down()), fails(UpdateProblem.dropped));
      await expectLater(bring(_Server(), free: 1000), fails(UpdateProblem.noRoom));
      // The server was updated meanwhile: seen before the file is fetched, not after.
      await expectLater(bring(_Server(), release: const AppRelease(99, '9.9.0', size: 200000, sha256: _print)), fails(UpdateProblem.notThere));
    });
  });

  group('the update', () {
    AppUpdate make(_Phone phone, _Server server, {AppRelease? release}) => AppUpdate(
          check: () async => release ?? _release,
          phone: phone,
          client: server.client,
          pause: Duration.zero,
        );

    test('downloads, checks and opens the install screen; a short break is bridged by itself', () async {
      final phone = _Phone(folder()), server = _Server(drops: [100000, 50000]);
      final update = make(phone, server);
      await update.look();
      await update.start();
      expect(server.asked, [null, 'bytes=100000-', 'bytes=150000-']);
      expect(phone.did, ['check', 'install cmms-99-aabbccddeeff.apk']);
      expect(update.step, UpdateStep.ready);
      // Said no on Android's screen: the button opens it again, without a second download.
      await update.install();
      expect(phone.did.last, startsWith('install'));
      expect(server.asked, hasLength(3));
    });

    test('gives up after three tries that bring nothing, and goes on when asked', () async {
      final phone = _Phone(folder()), server = _Server(drops: [100000, 0, 0, 0]);
      final update = make(phone, server);
      await update.look();
      await update.start();
      expect(update.failure?.problem, UpdateProblem.dropped);
      await update.start();
      expect(update.step, UpdateStep.ready);
      expect(server.asked.last, 'bytes=100000-');
    });

    test('asks for the permission first, and goes on when the person comes back with it', () async {
      final phone = _Phone(folder())..may = false;
      final update = make(phone, _Server());
      await update.look();
      await update.start();
      expect(update.step, UpdateStep.asking);
      await update.allow();
      await update.resumed();
      expect(update.step, UpdateStep.asking);
      phone.may = true;
      await update.resumed();
      expect(phone.did, ['check', 'allow', 'install cmms-99-aabbccddeeff.apk']);
    });

    test('a file the phone would refuse is not offered to it', () async {
      for (final (verdict, problem) in [('other_key', UpdateProblem.otherKey), ('broken', UpdateProblem.broken), ('older', UpdateProblem.notThere)]) {
        final phone = _Phone(folder())..verdict = verdict;
        final update = make(phone, _Server());
        await update.look();
        await update.start();
        expect((update.step, update.failure?.problem), (UpdateStep.failed, problem));
        expect(phone.did, ['check']);
        expect(folder().listSync(), isEmpty);
      }
    });

    test('can be stopped, and keeps what arrived', () async {
      final phone = _Phone(folder()), server = _Server();
      late final AppUpdate update;
      update = make(phone, server);
      update.addListener(() {
        if (update.arrived >= 100000 && server.asked.length == 1) update.cancel();
      });
      await update.look();
      await update.start();
      expect(update.step, UpdateStep.offered);
      expect(phone.did, isEmpty);
      await update.start();
      expect(server.asked.last, startsWith('bytes='));
      expect(update.step, UpdateStep.ready);
    });

    test('a file that is here already only has to be put in, and is fetched again when it is gone', () async {
      // Every answer of the server is a new object, as in the app.
      AppUpdate fresh(_Phone phone, _Server server) => AppUpdate(
            check: () async => AppRelease(99, '9.9.0', size: _apk.length, sha256: _print),
            phone: phone,
            client: server.client,
            pause: Duration.zero,
          );
      final phone = _Phone(folder()), server = _Server();
      final before = fresh(phone, server);
      await before.look();
      await before.start();
      // The phone closed the app; it is opened again.
      final update = fresh(phone, server);
      await update.look();
      expect(update.downloaded, isTrue);
      await update.start();
      expect(server.asked, hasLength(1));
      folder().deleteSync(recursive: true);
      await update.install();
      expect((update.step, update.downloaded), (UpdateStep.offered, false));
      await update.start();
      expect(server.asked, hasLength(2));
      expect(update.step, UpdateStep.ready);
    });

    test('when nothing newer is there, the file that was put in goes', () async {
      folder().createSync();
      File('${folder().path}/cmms-15-x.apk').writeAsStringSync('this version');
      await AppUpdate(check: () async => null, phone: _Phone(folder())).look();
      expect(folder().existsSync(), isFalse);
    });
  });

  group('the card', () {
    Future<AppUpdate> show(WidgetTester tester, {DateTime Function()? now, _Phone? phone, Future<AppRelease?> Function()? check, double scale = 1}) async {
      final update = AppUpdate(check: check ?? () async => _release, phone: phone ?? _Phone(folder()), now: now ?? DateTime.now);
      await tester.pumpWidget(MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: UpdateNotice(update: update, open: (_) async => false, child: child!),
        ),
        home: const Scaffold(body: Text('home')),
      ));
      await tester.pump();
      return update;
    }

    final card = find.byKey(const ValueKey('update-notice'));

    testWidgets('offers the update, and can be put off until the next shift', (tester) async {
      var now = DateTime(2027, 1, 1, 8);
      await show(tester, now: () => now);
      expect(card, findsOneWidget);
      expect(find.text('home'), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);
      await tester.tap(find.text('Later'));
      await tester.pump();
      expect(card, findsNothing);
      now = now.add(const Duration(hours: 9));
      await tester.pump(const Duration(hours: 1));
      await tester.pump();
      expect(card, findsOneWidget);
    });

    testWidgets('stays quiet when there is nothing newer or no server', (tester) async {
      for (final check in <Future<AppRelease?> Function()>[() async => null, () async => throw const SocketException('down')]) {
        await show(tester, check: check);
        expect(card, findsNothing);
        expect(find.text('home'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('says at every step what goes on and what to do, on a narrow phone with large letters', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final phone = _Phone(folder());
      final update = await show(tester, phone: phone, scale: 1.3);
      void to(UpdateStep step, [UpdateProblem? problem, int? needed]) {
        update
          ..failure = problem == null ? null : UpdateFailure(problem, needed: needed)
          ..step = step
          ..show();
      }

      update
        ..arrived = 45 << 20
        ..total = 90 << 20;
      to(UpdateStep.downloading);
      await tester.pump();
      expect(find.textContaining('50% (45 of 90 MB)'), findsOneWidget);
      expect(find.text('Stop'), findsOneWidget);
      to(UpdateStep.checking);
      await tester.pump();
      expect(find.byKey(const ValueKey('update-progress')), findsOneWidget);
      to(UpdateStep.asking);
      await tester.pump();
      await tester.tap(find.text('Open settings'));
      expect(phone.did, ['allow']);
      to(UpdateStep.ready);
      await tester.pump();
      expect(find.text('Install'), findsOneWidget);
      for (final problem in UpdateProblem.values) {
        to(UpdateStep.failed, problem, 230 << 20);
        await tester.pump();
        expect(find.text('Later'), findsOneWidget);
        expect(find.text('In the browser'), problem == UpdateProblem.otherKey ? findsNothing : findsOneWidget);
      }
      to(UpdateStep.failed, UpdateProblem.noRoom, 230 << 20);
      await tester.pump();
      expect(find.textContaining('230 MB'), findsOneWidget);
      await tester.tap(find.text('In the browser'));
      await tester.pump();
      expect(find.textContaining('/downloads/cmms-mobile.apk?v=99'), findsOneWidget);
    });

    testWidgets('the settings show the real version and bring the card back', (tester) async {
      AppRelease? there;
      final update = AppUpdate(check: () async => there, phone: _Phone(folder()));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SystemInfoCard(update: update))));
      expect(find.text('$kAppVersion ($kAppBuild)'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const Key('settings_update')));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      expect(find.text('You have the latest version.'), findsOneWidget);
      there = _release;
      await tester.tap(find.byKey(const Key('settings_update')));
      await tester.pump();
      await tester.pump();
      expect(find.text('Update the app to 9.9.0'), findsOneWidget);
      update.postpone();
      expect(update.visible, isFalse);
      await tester.tap(find.byKey(const Key('settings_update')));
      await tester.pump();
      await tester.pump();
      expect(update.visible, isTrue);
    });
  });
}

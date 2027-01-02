import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/features/notifications/notification_bell.dart';
import 'package:orning_and_evening_remembrances/features/notifications/notification_center.dart';
import 'package:orning_and_evening_remembrances/features/notifications/notification_popups.dart';

class _Source implements NotificationSource {
  final StreamController<List<Map<String, dynamic>>> rows = StreamController.broadcast(sync: true);
  final List<List<String>?> marked = [];

  @override
  Stream<List<Map<String, dynamic>>> watch(String userId) => rows.stream;

  @override
  Future<List<Map<String, dynamic>>> fetch(String userId) async => const [];

  @override
  Future<void> markRead(List<String>? ids) async => marked.add(ids);
}

Map<String, dynamic> row(String id, {Duration age = Duration.zero, bool read = false, String kind = 'new_order'}) => {
      'id': id,
      'kind': kind,
      'work_order_id': 'wo-$id',
      'title': 'DR01 · machine',
      'body': 'fault $id',
      'created_at': _now.subtract(age).toUtc().toIso8601String(),
      'read_at': read ? DateTime.now().toUtc().toIso8601String() : null,
    };

// One moment for every row: made one after the other they could differ by a tick, and change order.
final _now = DateTime.now();

void main() {
  late _Source source;
  late NotificationCenter center;
  late List<List<String>> popped;

  setUp(() {
    source = _Source();
    center = NotificationCenter(source: source);
    popped = [];
    center.onFresh = (fresh) => popped.add([for (final n in fresh) n.id]);
  });

  tearDown(() => center.stop());

  test('pops up each new notification once, and not the old or read ones', () {
    center.start('me');
    source.rows.add([row('a'), row('old', age: const Duration(hours: 9)), row('seen', read: true)]);
    source.rows.add([row('a'), row('b'), row('c')]);

    expect(popped, [
      ['a'],
      ['b', 'c'],
    ]);
    expect(center.unread, 3);
  });

  test('marks read at once and tells the server', () async {
    center.start('me');
    source.rows.add([row('a'), row('b')]);
    await center.markRead(['a']);
    expect(center.unread, 1);
    await center.markRead();
    expect(center.unread, 0);
    expect(source.marked, [
      ['a'],
      null,
    ]);
  });

  test('forgets everything at sign-out', () {
    center.start('me');
    source.rows.add([row('a')]);
    center.stop();
    expect(center.active, isFalse);
    expect(center.items, isEmpty);
  });

  testWidgets('the bell shows the unread number and is hidden when signed out', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: NotificationBell(color: Colors.black, center: center))));
    expect(find.byKey(const Key('notification_bell')), findsNothing);

    center.start('me');
    source.rows.add([row('a'), row('b')]);
    await tester.pump();
    expect(find.byKey(const Key('notification_bell')), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    // Stop the refresh timer before the test ends.
    center.stop();
  });

  testWidgets('one report offers to open or start it; several share one window', (tester) async {
    final items = ValueNotifier<List<AppNotification>>([AppNotification.fromJson(row('a'))]);
    final opened = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NewNotificationsDialog(items: items, mayStart: true, onOpen: (item, start) => opened.add('${item.id}:$start')),
      ),
    ));
    expect(find.byKey(const Key('notification_open')), findsOneWidget);
    expect(find.byKey(const Key('notification_start')), findsOneWidget);

    items.value = [AppNotification.fromJson(row('b')), ...items.value];
    await tester.pump();
    expect(find.byKey(const Key('notification_start')), findsNothing);
    expect(find.byKey(const Key('notification_a')), findsOneWidget);
    expect(find.byKey(const Key('notification_b')), findsOneWidget);
  });
}

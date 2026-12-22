import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/auth/people_names.dart';
import 'package:orning_and_evening_remembrances/core/errors/login_error_text.dart';
import 'package:orning_and_evening_remembrances/core/utils/digits.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_activity_log.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/timeline/timeline_log_content_box.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/timeline/timeline_people.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/timeline/timeline_step_helper.dart';

const _id = '3f2504e0-4f89-41d3-9a0c-0305e82c3301';
const _other = '3f2504e0-4f89-41d3-9a0c-0305e82c3302';

WorkOrderActivityLog _log(String step, {String name = 'System User', Map<String, dynamic>? details}) =>
    WorkOrderActivityLog(
      id: 'e1',
      stepName: step,
      performedByName: name,
      performedByEmail: 'system@cableops.local',
      performedByRole: 'MAINTENANCE_TECH',
      recordedAt: DateTime.utc(2026, 12, 20, 8),
      actionSummary: step,
      details: details,
    );

void main() {
  setUp(PeopleNames.instance.clear);
  tearDown(() => PeopleNames.instance.fetchForTest = null);

  test('asks the server once for each person and only for real ids', () async {
    final asked = <List<String>>[];
    PeopleNames.instance.fetchForTest = (ids) async {
      asked.add(ids);
      return [{'id': _id, 'full_name': 'Sample Person', 'role': 'maintenance_engineer'}];
    };
    final first = await PeopleNames.instance.lookup([_id, 'me', null, '']);
    await PeopleNames.instance.lookup([_id]);
    expect(asked, [[_id]]);
    expect(first[_id]!.name, 'Sample Person');
    expect(roleCodeLabel(first[_id]!.role, true), 'مهندس صيانة');
  });

  test('no connection: nobody gets a wrong name', () async {
    PeopleNames.instance.fetchForTest = (_) async => throw Exception('offline');
    expect(await PeopleNames.instance.lookup([_id]), isEmpty);
    const nobody = TimelinePeople(actors: {'e1': _id});
    expect(nobody.actorOf(_log('CLOSED'), isArabic: true).name, 'مستخدم');
    expect(nobody.actorOf(_log('CLOSED', name: _id), isArabic: false).name, 'User');
    expect(nobody.actorOf(_log('CLOSED', name: 'Written Name'), isArabic: true).name, 'Written Name');
    expect(nobody.actorOf(_log('AUTO_CLOSED', name: 'Written Name'), isArabic: true).name, 'النظام');
  });

  testWidgets('history shows words and names, never codes or ids', (tester) async {
    const people = TimelinePeople(
      actors: {'e1': _id},
      names: {_id: PersonName('Sample Person', 'MAINTENANCE_SUPERVISOR')},
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [
            for (final step in const [
              'TRACK_ASSIGNED', 'TRACK_REASSIGNED', 'TRACK_STARTED', 'TRACK_COMPLETED', 'REOPENED', 'TEST_RUN_REJECTED',
              'SPARE_PART_RETURNED', 'STEP_APPROVED', 'ADMIN_EDITED', 'VOICE_NOTE_ATTACHED', 'COMPLETION_REJECTED',
            ])
              TimelineLogContentBox(
                log: _log(step, details: const {'assignee_id': _other, 'specialty': 'electrical', 'reason': 'noise again', 'is_cover': false}),
                people: people,
              ),
          ]),
        ),
      ),
    ));
    expect(find.text('Sample Person'), findsNWidgets(11));
    expect(find.text('Maintenance supervisor'), findsNWidgets(11));
    expect(find.text('noise again'), findsNWidgets(11));
    expect(find.textContaining('_'), findsNothing);
    expect(find.textContaining(_other), findsNothing);
    expect(find.textContaining('is_cover'), findsNothing);
  });

  testWidgets('every step has its own words', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));
    expect(TimelineStepHelper.getLocalizedStepTitle(ctx, 'ACKNOWLEDGED'), 'Seen by maintenance');
    expect(TimelineStepHelper.getLocalizedStepTitle(ctx, 'SOMETHING_NEW'), 'Update');
  });

  test('numbers typed on an Arabic keyboard, sign-in messages in English', () {
    expect(normalizeDigits(' ١٢٫٥ '), '12.5');
    expect(normalizeDigits('۴۵'), '45');
    expect(loginErrorText('بيانات الدخول غير صحيحة', false), 'Wrong code or password');
    expect(loginErrorText('خطأ غير متوقع: Bad state', true), isNot(contains('Bad state')));
  });
}

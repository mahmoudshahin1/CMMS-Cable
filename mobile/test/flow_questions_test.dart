import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/features/flows/flow_question_tile.dart';
import 'package:orning_and_evening_remembrances/features/flows/flow_repository.dart';
import 'package:orning_and_evening_remembrances/features/flows/flow_trail_card.dart';
import 'package:orning_and_evening_remembrances/features/flows/my_answers_screen.dart';
import 'package:orning_and_evening_remembrances/features/notifications/notification_center.dart';

Map<String, dynamic> row({String id = 'q1', String kind = 'approval', List<String> answers = const ['yes', 'no'], bool mine = true, String status = 'waiting', String? answer, String? note, bool noteRequired = false}) => {
      'id': id, 'kind': kind, 'title_ar': 'موافقة مدير المصنع', 'title_en': 'Approval of the plant manager', 'text_ar': '', 'text_en': '',
      'status': status, 'answer': answer, 'answers': answers, 'note': note, 'note_required': noteRequired, 'by': answer == null ? null : 'هاني', 'at': answer == null ? null : '2027-01-02T10:00:00Z',
      'due_at': null, 'late': false, 'votes': <dynamic>[], 'mine': mine,
      'subject': 'internal_stop', 'subject_id': 's1', 'trial': false, 'flow_ar': 'التوقف الداخلي', 'flow_en': 'Internal stop', 'about': {'machine_name': 'DR01 · Drawing', 'title': 'نضافة'},
    };

class _Repo extends FlowRepository {
  List<Map<String, dynamic>> rows;
  final List<(String, String, String)> sent = [];
  Object? refusal;
  _Repo(this.rows);

  @override
  Future<List<FlowQuestion>> about(String subject, String id) async => [for (final r in rows) FlowQuestion(r)];
  @override
  Future<List<FlowQuestion>> mine() async => [for (final r in rows) FlowQuestion(r)];
  @override
  Future<void> answer(String id, String answer, String note) async {
    if (refusal != null) throw refusal!;
    sent.add((id, answer, note));
    rows = [for (final r in rows) if (r['id'] != id) r];
  }
}

Widget app(Widget home) => MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: home is Scaffold || home is MyAnswersScreen ? home : Scaffold(body: SingleChildScrollView(child: home)),
    );

void main() {
  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  testWidgets('a question is answered, and leaves the list', (tester) async {
    phone(tester);
    final repo = _Repo([row(), row(id: 'q2')]);
    await tester.pumpWidget(app(MyAnswersScreen(answers: MyAnswers(repository: repo))));
    await tester.pumpAndSettle();
    expect(find.text('DR01 · Drawing · نضافة'), findsNWidgets(2));
    await tester.tap(find.byKey(const Key('flow_yes_q1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('flow_send')));
    await tester.pumpAndSettle();
    expect(repo.sent, [('q1', 'yes', '')]);
    expect(find.byKey(const Key('flow_yes_q1')), findsNothing);
    expect(find.byKey(const Key('flow_yes_q2')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a refusal is not sent without its reason', (tester) async {
    phone(tester);
    final repo = _Repo([row()]);
    var answered = 0;
    await tester.pumpWidget(app(FlowQuestionTile(question: FlowQuestion(row()), repository: repo, onAnswered: () => answered++)));
    await tester.tap(find.byKey(const Key('flow_no_q1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('flow_send')));
    await tester.pumpAndSettle();
    expect(repo.sent, isEmpty);
    expect(find.text('اكتب ملاحظة الأول'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('flow_note')), 'مش وقته');
    await tester.tap(find.byKey(const Key('flow_send')));
    await tester.pumpAndSettle();
    expect(repo.sent, [('q1', 'no', 'مش وقته')]);
    expect(answered, 1);
  });

  testWidgets('what the server refuses is said in plain words', (tester) async {
    phone(tester);
    final repo = _Repo([row()])..refusal = Exception('ILLEGAL_STATE: already_answered');
    var stale = 0;
    await tester.pumpWidget(app(FlowQuestionTile(question: FlowQuestion(row()), repository: repo, onAnswered: () {}, onStale: (_) => stale++)));
    await tester.tap(find.byKey(const Key('flow_yes_q1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('flow_send')));
    await tester.pumpAndSettle();
    expect(find.text('حد رد قبلك على دي'), findsOneWidget);
    expect(stale, 1);
  });

  testWidgets('a report shows who refused and why, with no buttons for the others', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(FlowTrailCard(
      subject: 'order',
      subjectId: 'o1',
      revision: 1,
      onAnswered: () {},
      repository: _Repo([row(status: 'answered', answer: 'no', note: 'مفيش قطع', mine: false), row(id: 'q2', mine: false)]),
    )));
    await tester.pumpAndSettle();
    expect(find.textContaining('رفض · هاني'), findsOneWidget);
    expect(find.textContaining('مفيش قطع'), findsOneWidget);
    expect(find.byKey(const Key('flow_yes_q2')), findsNothing);
  });

  testWidgets('a task takes "done", and refusing is offered only where the drawing leads somewhere', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(Column(children: [
      FlowQuestionTile(question: FlowQuestion(row(kind: 'task', answers: const ['done'])), onAnswered: () {}),
      FlowQuestionTile(question: FlowQuestion(row(id: 'q2', answers: const ['yes'])), onAnswered: () {}),
    ])));
    expect(find.text('تم'), findsOneWidget);
    expect(find.byKey(const Key('flow_no_q1')), findsNothing);
    expect(find.byKey(const Key('flow_no_q2')), findsNothing);
  });

  test('an admin is told only what is put to them', () async {
    final answers = MyAnswers(repository: _Repo([row(), {...row(id: 'q2'), 'asked': false}]));
    await answers.refresh();
    expect((answers.items.length, answers.count), (2, 1));
    answers.clear();
    expect(answers.count, 0);
  });

  test('a notice about no order is understood', () {
    final n = AppNotification.fromJson({'id': 'n', 'kind': 'flow_task', 'work_order_id': null, 'subject': 'request', 'subject_id': 'r1', 'title': 'WR-001', 'body': 'x', 'created_at': '2027-01-02T10:00:00Z', 'read_at': null});
    expect(n.asksForAnswer, isTrue);
    expect((n.workOrderId, n.subject, n.subjectId), ('', 'request', 'r1'));
    expect(n.read(DateTime.now()).subjectId, 'r1');
    expect(n.label(false), 'Your answer is needed');
  });
}

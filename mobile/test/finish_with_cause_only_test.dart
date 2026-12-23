import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/storage/attachment_service.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/work_order_outbox_factory.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/specialty_track_item.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/repair/repair_progress.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/repair/track_completion_sheet.dart';

const _track = SpecialtyTrackItem(
  id: 't1',
  workOrderId: 'wo1',
  specialty: 'mechanical',
  status: 'inProgress',
);

WorkOrderModel _order(WorkOrderType type, {String? cause, String? actions}) =>
    WorkOrderModel(
      id: 'wo1',
      title: 't',
      description: 'd',
      machineId: 'DR01',
      type: type,
      priority: Priority.high,
      status: WorkOrderStatus.inProgress,
      createdAt: DateTime(2026, 12, 23),
      rootCause: cause,
      actionsTaken: actions,
    );

/// Opens the sheet; the returned list gets what it gives back.
Future<List<TrackCompletion?>> _open(
  WidgetTester tester, {
  Future<String?> Function()? sound,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.6;
  addTearDown(tester.view.reset);
  final results = <TrackCompletion?>[];
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => results.add(
              await showModalBottomSheet<TrackCompletion>(
                context: context,
                isScrollControlled: true,
                builder: (_) => TrackCompletionSheet(
                  track: _track,
                  pickImageOverride: (_) async => 'photo.jpg',
                  pickSoundOverride: sound,
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return results;
}

void main() {
  testWidgets('the cause alone finishes the work', (tester) async {
    final results = await _open(tester);
    await tester.enterText(find.byKey(const Key('track_root_cause')), 'رولمان بلي تالف');
    await tester.tap(find.byKey(const Key('track_complete_confirm')));
    await tester.pumpAndSettle();
    expect(results.single!.rootCause, 'رولمان بلي تالف');
    expect(results.single!.actionsTaken, isEmpty);
    expect(results.single!.failureCode, isNull);
    expect(results.single!.photoPaths, isEmpty);
    expect(results.single!.voicePath, isNull);
  });

  testWidgets('without a cause it asks for the cause and nothing else', (tester) async {
    final results = await _open(tester);
    await tester.tap(find.byKey(const Key('track_complete_confirm')));
    await tester.pumpAndSettle();
    expect(find.text('لازم تكتبها'), findsOneWidget);
    expect(find.text('اختر كود العطل'), findsNothing);
    expect(results, isEmpty);
  });

  testWidgets('a photo comes back with the cause', (tester) async {
    final results = await _open(tester);
    await tester.enterText(find.byKey(const Key('track_root_cause')), 'x');
    await tester.tap(find.byKey(const Key('wo_photo_add_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('track_complete_confirm')));
    await tester.pumpAndSettle();
    expect(results.single!.photoPaths, ['photo.jpg']);
  });

  testWidgets('a file that is not a sound is refused with a clear message', (tester) async {
    final file = File('${Directory.systemTemp.path}/cmms_not_a_sound.txt')..writeAsStringSync('x');
    addTearDown(file.deleteSync);
    // Real waiting lets the recorder reach its plugin, which a test does not have.
    const recorder = MethodChannel('com.llfbandit.record/messages');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(recorder, (_) async => null);
    await _open(tester, sound: () async => file.path);
    await tester.ensureVisible(find.byKey(const Key('voice_note_choose_file')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('voice_note_choose_file')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(find.textContaining('الملف ده مينفعش'), findsOneWidget);
  });

  test('a breakdown needs its cause; a round says what was done', () {
    expect(repairProgress(_order(WorkOrderType.breakdown, cause: 'x'), isPreventive: false).missingKeys, isEmpty);
    expect(repairProgress(_order(WorkOrderType.breakdown), isPreventive: false).missingKeys, ['repair_missing_root_cause']);
    expect(repairProgress(_order(WorkOrderType.inspection), isPreventive: false).missingKeys, ['repair_missing_actions']);
  });

  test('a WhatsApp sound is accepted, and its name on the server has no Arabic', () {
    expect(() => AttachmentService().validateVoiceNote(sizeBytes: 10, fileName: 'a.opus'), returnsNormally);
    final command = WorkOrderOutboxFactory.addAttachment('wo1', localPath: '/x/تسجيل صوت.M4A', kind: 'voice');
    expect(command.payload['storage_path'], 'wo1/voice-${command.commandId}.m4a');
    expect(command.payload['kind'], 'voice');
  });
}

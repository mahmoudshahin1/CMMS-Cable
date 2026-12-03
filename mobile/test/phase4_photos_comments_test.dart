import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:orning_and_evening_remembrances/core/di/service_locator.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_command.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_local_data_source.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_sync_engine.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/supabase_work_order_remote_data_source.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/work_order_outbox_factory.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/work_order_remote_data_source.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/comments/wo_comments_section.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/photos/photo_picker_row.dart';
import 'helpers/fake_outbox_local_data_source.dart';
import 'outbox_sync_engine_test.dart' show FakeDowntimeRemoteDataSource;

class _PhotoAndStartRemote implements WorkOrderRemoteDataSource {
  final SupabaseWorkOrderRemoteDataSource realPhotoHandler;
  final List<String> executedTypes = [];

  _PhotoAndStartRemote(this.realPhotoHandler);

  @override
  Future<Map<String, dynamic>> executeCommand(dynamic command) async {
    final cmd = command as OutboxCommand;
    executedTypes.add(cmd.commandType);
    if (cmd.commandType == 'add_attachment') {
      return realPhotoHandler.executeCommand(cmd);
    }
    return {'id': cmd.aggregateId, 'status': 'inProgress', 'version': 2};
  }

  @override
  Future<void> deleteRemoteWorkOrder(String id) async {}

  @override
  Future<List<WorkOrderModel>> fetchModifiedAfter(DateTime cursor) async => [];

  @override
  Future<WorkOrderModel?> fetchWorkOrderById(String id) async => null;

  @override
  Future<List<WorkOrderModel>> fetchWorkOrders() async => [];

  @override
  Future<void> syncWorkOrder(WorkOrderModel workOrder) async {}
}

void main() {
  test(
    'outbox with failing photo upload (missing file) does not block following start_work_order',
    () async {
      final dir = await Directory.systemTemp.createTemp('cmms_p4_outbox_');
      try {
        final outbox = FakeOutboxLocalDataSource();
        final fakeClient = SupabaseClient(
          'http://127.0.0.1:8000',
          'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJyb2xlIjoiYW5vbiJ9.sig',
        );
        final realRemote = SupabaseWorkOrderRemoteDataSource(
          client: fakeClient,
        );
        final remote = _PhotoAndStartRemote(realRemote);
        final engine = OutboxSyncEngine(
          outboxLocal: outbox,
          workOrderRemote: remote,
          downtimeRemote: FakeDowntimeRemoteDataSource(),
        );

        final photoCmd = WorkOrderOutboxFactory.addAttachment(
          'wo-1',
          localPath: '${dir.path}/does-not-exist.jpg',
        );
        final startCmd = OutboxCommand(
          commandId: 'cmd-start-1',
          commandType: 'start_work_order',
          aggregateId: 'wo-1',
          payload: const {},
          occurredAt: DateTime.now(),
          expectedVersion: 1,
        );

        await outbox.enqueue(photoCmd);
        await outbox.enqueue(startCmd);

        await engine.syncNow();
        engine.dispose();

        expect(remote.executedTypes, ['add_attachment', 'start_work_order']);
        expect(
          outbox.getCommand('cmd-start-1')?.status,
          OutboxCommandStatus.completed,
        );
      } finally {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      }
    },
  );

  test('formatMobileCommentTime formats Arabic and English relative times', () {
    final now = DateTime.utc(2026, 12, 4, 12, 0, 0);
    expect(
      formatMobileCommentTime(
        DateTime.utc(2026, 12, 4, 11, 59, 45),
        isArabic: true,
        now: now,
      ),
      'الآن',
    );
    expect(
      formatMobileCommentTime(
        DateTime.utc(2026, 12, 4, 11, 55, 0),
        isArabic: true,
        now: now,
      ),
      'منذ 5 دقائق',
    );
    expect(
      formatMobileCommentTime(
        DateTime.utc(2026, 12, 4, 11, 55, 0),
        isArabic: false,
        now: now,
      ),
      '5 min ago',
    );
    expect(
      formatMobileCommentTime(
        DateTime.utc(2026, 12, 2, 12, 0, 0),
        isArabic: true,
        now: now,
      ),
      'منذ يومين',
    );
  });

  testWidgets('PhotoPickerRow caps at 5 photos and shows retry on failed photo', (
    tester,
  ) async {
    final photos = List.generate(
      4,
      (i) => PendingPhotoItem(
        id: 'p-$i',
        state: i == 0 ? PhotoUploadState.failed : PhotoUploadState.uploaded,
      ),
    );
    var retriedIndex = -1;

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: StatefulBuilder(
            builder: (ctx, setState) => PhotoPickerRow(
              photos: photos,
              pickImageOverride: (_) async => '/tmp/new-photo.jpg',
              onPhotoAdded: (path) => setState(() {
                photos.add(PendingPhotoItem(id: 'p-5', localPath: path));
              }),
              onRetry: (i) => retriedIndex = i,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('wo_photo_add_btn')), findsOneWidget);
    expect(find.byKey(const Key('wo_photo_retry_p-0')), findsOneWidget);

    await tester.tap(find.byIcon(Icons.refresh_rounded));
    await tester.pump();
    expect(retriedIndex, 0);

    // Add 5th photo -> cap reached, add button disappears
    await tester.tap(find.byKey(const Key('wo_photo_add_btn')));
    await tester.pumpAndSettle();
    expect(photos.length, 5);
    expect(find.byKey(const Key('wo_photo_add_btn')), findsNothing);
  });

  testWidgets(
    'WoCommentsSection offline send shows queued label and enqueues comment',
    (tester) async {
      final outbox = FakeOutboxLocalDataSource();
      if (getIt.isRegistered<OutboxLocalDataSource>()) {
        getIt.unregister<OutboxLocalDataSource>();
      }
      getIt.registerSingleton<OutboxLocalDataSource>(outbox);

      try {
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('ar'),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: WoCommentsSection(
                workOrderId: 'wo-offline-1',
                initialComments: const [],
                onSendOverride: (_) async => false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('wo_comment_input')),
          'تم فحص المحرك',
        );
        await tester.tap(find.byKey(const Key('wo_comment_send_btn')));
        await tester.pumpAndSettle();

        expect(find.text('تم فحص المحرك'), findsOneWidget);
        expect(find.text('سيتم الإرسال عند الاتصال'), findsWidgets);
        final queued = await outbox.getPendingCommands();
        expect(queued.length, 1);
        expect(queued.first.commandType, 'add_comment');
      } finally {
        getIt.unregister<OutboxLocalDataSource>();
      }
    },
  );
}

import 'package:flutter_test/flutter_test.dart';

import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_command.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_sync_engine.dart';
import 'package:orning_and_evening_remembrances/features/downtime/data/datasources/downtime_outbox_factory.dart';
import 'package:orning_and_evening_remembrances/features/downtime/domain/enums/downtime_category.dart';
import 'package:orning_and_evening_remembrances/features/downtime/domain/models/downtime_log_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/work_order_outbox_factory.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/spare_part_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'helpers/fake_outbox_local_data_source.dart';
import 'outbox_sync_engine_test.dart'
    show RecordingWorkOrderRemoteDataSource, FakeDowntimeRemoteDataSource;

void main() {
  test(
    'every command produced by WorkOrderOutboxFactory and DowntimeOutboxFactory dispatches without ArgumentError',
    () async {
      final outbox = FakeOutboxLocalDataSource();
      final woRemote = RecordingWorkOrderRemoteDataSource();
      final dtRemote = FakeDowntimeRemoteDataSource();
      final engine = OutboxSyncEngine(
        outboxLocal: outbox,
        workOrderRemote: woRemote,
        downtimeRemote: dtRemote,
      );

      final wo = WorkOrderModel(
        id: 'wo-cov-1',
        title: 'Coverage test',
        description: 'Testing dispatch coverage',
        machineId: 'm-1',
        type: WorkOrderType.breakdown,
        status: WorkOrderStatus.inProgress,
        priority: Priority.high,
        createdAt: DateTime.now(),
      );
      final dt = DowntimeLogModel(
        id: 'dt-cov-1',
        machineId: 'm-1',
        reportedById: 'u-1',
        category: DowntimeCategory.values.first,
        reason: 'Belt slip',
        startTime: DateTime.now(),
      );

      final allWoCmds = <OutboxCommand>[
        WorkOrderOutboxFactory.create(wo),
        WorkOrderOutboxFactory.assign(wo, 'tech-1'),
        WorkOrderOutboxFactory.start(wo),
        WorkOrderOutboxFactory.addPart(
          wo,
          const SparePartModel(
            id: 'p-1',
            partNumber: 'BRG-6205',
            name: 'Bearing',
            quantityUsed: 1,
          ),
        ),
        WorkOrderOutboxFactory.complete(
          wo,
          rootCause: 'Worn',
          actionsTaken: 'Replaced',
          failureCode: 'MECH-BRG',
          downtimeMinutes: 20,
        ),
        WorkOrderOutboxFactory.setPendingParts(wo, note: 'Waiting for bearing'),
        WorkOrderOutboxFactory.resumeWorkOrder(wo),
        WorkOrderOutboxFactory.rejectCompletion(wo, reason: 'Recheck torque'),
        WorkOrderOutboxFactory.addAttachment(wo.id, localPath: '/tmp/a.jpg'),
        WorkOrderOutboxFactory.addComment(wo.id, body: 'On it'),
        WorkOrderOutboxFactory.recordPmReading(
          wo.id,
          itemId: 'pm-item-1',
          numericValue: 42.5,
        ),
        WorkOrderOutboxFactory.confirmTestRun(wo),
        WorkOrderOutboxFactory.close(wo),
        WorkOrderOutboxFactory.reopen(wo, reason: 'Fault recurred'),
        WorkOrderOutboxFactory.acknowledge(wo),
      ];

      final allDtCmds = <OutboxCommand>[
        DowntimeOutboxFactory.create(dt),
        DowntimeOutboxFactory.close(dt),
      ];

      // Verify our test covers 100% of declared commandTypes sets
      expect(
        allWoCmds.map((c) => c.commandType).toSet(),
        equals(WorkOrderOutboxFactory.commandTypes),
      );
      expect(
        allDtCmds.map((c) => c.commandType).toSet(),
        equals(DowntimeOutboxFactory.commandTypes),
      );

      for (final cmd in [...allWoCmds, ...allDtCmds]) {
        await outbox.enqueue(cmd);
      }

      await engine.syncNow();
      engine.dispose();

      for (final cmd in [...allWoCmds, ...allDtCmds]) {
        final stored = outbox.getCommand(cmd.commandId);
        expect(
          stored?.status,
          OutboxCommandStatus.completed,
          reason: '${cmd.commandType} failed: ${stored?.lastError}',
        );
      }
    },
  );
}

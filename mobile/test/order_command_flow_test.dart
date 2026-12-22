import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:orning_and_evening_remembrances/core/database/adapters/enum_adapters.dart';
import 'package:orning_and_evening_remembrances/core/database/adapters/model_adapters.dart';
import 'package:orning_and_evening_remembrances/core/database/hive_boxes.dart';
import 'package:orning_and_evening_remembrances/core/seed/factory_seed_data.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_command.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_sync_engine.dart';
import 'package:orning_and_evening_remembrances/core/sync/presentation/refusal_listener.dart';
import 'package:orning_and_evening_remembrances/features/auth/data/mock_users.dart';
import 'package:orning_and_evening_remembrances/features/auth/domain/models/user_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/hive_work_order_local_data_source.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/supabase_work_order_remote_data_source.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/work_order_outbox_factory.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/work_order_remote_data_source.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/datasources/work_order_remote_mapper.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/pm_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/repositories/hive_work_order_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/data/spare_parts_catalog_repository.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/priority.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_status.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/enums/work_order_type.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/logic/repair_rights.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/catalog_part.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/specialty_track_item.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/domain/models/work_order_model.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/cubit/work_order_cubit.dart';
import 'package:orning_and_evening_remembrances/features/work_orders/presentation/widgets/pm/pm_item_tile.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'helpers/fake_outbox_local_data_source.dart';
import 'outbox_sync_engine_test.dart' show FakeDowntimeRemoteDataSource;

/// Behaves like the server: checks the version, raises it, answers the order.
class _Server implements WorkOrderRemoteDataSource {
  WorkOrderModel order;
  PostgrestException? refuse;
  final List<OutboxCommand> received = [];
  _Server(this.order);

  @override
  Future<Map<String, dynamic>> executeCommand(dynamic command) async {
    final cmd = command as OutboxCommand;
    received.add(cmd);
    if (refuse != null) throw refuse!;
    if (cmd.commandType == 'add_work_order_part') return {'id': 'part-row'};
    if (cmd.commandType != 'acknowledge_work_order' &&
        cmd.expectedVersion != order.version) {
      throw const PostgrestException(
        message: 'CONFLICT: Version mismatch',
        code: '40001',
      );
    }
    final status = switch (cmd.commandType) {
      'assign_work_order' => WorkOrderStatus.assigned,
      'start_work_order' => WorkOrderStatus.inProgress,
      'complete_work_order' => WorkOrderStatus.completed,
      'close_work_order' => WorkOrderStatus.verifiedClosed,
      'reopen_work_order' => WorkOrderStatus.open,
      _ => order.status,
    };
    order = order.copyWith(status: status, version: order.version + 1);
    return {'id': order.id, 'version': order.version};
  }

  @override
  Future<WorkOrderModel?> fetchWorkOrderById(String id) async => order;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory dir;
  late FakeOutboxLocalDataSource outbox;
  late _Server server;
  late OutboxSyncEngine engine;
  late HiveWorkOrderRepository repository;

  const lead = MockUsers.maintenanceSupervisor;

  WorkOrderModel order({
    WorkOrderStatus status = WorkOrderStatus.open,
    int version = 1,
    String? technician,
  }) =>
      WorkOrderModel(
        id: 'wo-1',
        title: 'Motor',
        description: '',
        machineId: 'DR01',
        type: WorkOrderType.breakdown,
        status: status,
        priority: Priority.high,
        createdAt: DateTime.now(),
        version: version,
        assignedToTechnicianId: technician,
      );

  Box<WorkOrderModel> box() => Hive.box<WorkOrderModel>(HiveBoxes.workOrdersBox);

  Future<void> start(WorkOrderModel wo) async {
    await box().clear();
    await box().put(wo.id, wo);
    outbox = FakeOutboxLocalDataSource();
    server = _Server(wo);
    engine = OutboxSyncEngine(
      outboxLocal: outbox,
      workOrderRemote: server,
      downtimeRemote: FakeDowntimeRemoteDataSource(),
      periodicInterval: Duration.zero,
      autoStartSync: false,
    );
    addTearDown(engine.dispose);
    repository = HiveWorkOrderRepository(
      localDataSource: HiveWorkOrderLocalDataSource(),
      syncEngine: engine,
      outboxLocal: outbox,
      remoteDataSource: _NoSync(server),
    );
  }

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('cmms_flow_test');
    Hive.init(dir.path);
    Hive.registerAdapter(UserRoleAdapter());
    Hive.registerAdapter(DepartmentTypeAdapter());
    Hive.registerAdapter(UserModelAdapter());
    Hive.registerAdapter(WorkOrderTypeAdapter());
    Hive.registerAdapter(WorkOrderStatusAdapter());
    Hive.registerAdapter(PriorityAdapter());
    Hive.registerAdapter(PlantShiftAdapter());
    Hive.registerAdapter(EventChronologyAdapter());
    Hive.registerAdapter(SparePartModelAdapter());
    Hive.registerAdapter(WorkOrderActivityLogAdapter());
    Hive.registerAdapter(WorkOrderModelAdapter());
    await Hive.openBox<WorkOrderModel>(HiveBoxes.workOrdersBox);
  });

  tearDownAll(() async {
    await Hive.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  /// Lets everything the engine started finish.
  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      if (await outbox.getPendingCount() == 0) break;
      await engine.syncNow();
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }

  group('version hand-over', () {
    test('commands queued together each carry the version the one before made', () async {
      await start(order(version: 3));
      final wo = box().get('wo-1')!;
      final at = DateTime.now();
      final queued = [
        WorkOrderOutboxFactory.assign(wo, 'tech-1'),
        WorkOrderOutboxFactory.start(wo),
        WorkOrderOutboxFactory.complete(wo, rootCause: 'r', actionsTaken: 'a'),
      ];
      for (final (i, cmd) in queued.indexed) {
        await outbox.enqueue(cmd.copyWith(occurredAt: at.add(Duration(seconds: i))));
      }
      await engine.syncNow();

      expect([for (final c in server.received) c.expectedVersion], [3, 4, 5]);
      expect(await outbox.getPendingCount(), 0);
      expect(box().get('wo-1')!.version, 6);
      expect(box().get('wo-1')!.status, WorkOrderStatus.completed);
    });

    test('an action after a sent one starts from the new version', () async {
      await start(order());
      await repository.assignTechnician('wo-1', lead.id, lead.id, caller: lead);
      await settle();
      expect(box().get('wo-1')!.version, 2);
      await repository.startRepair('wo-1', caller: lead);
      await settle();
      expect(server.received.last.expectedVersion, 2);
      expect(server.order.status, WorkOrderStatus.inProgress);
    });

    test('a change by somebody else is still noticed', () async {
      await start(order());
      final wo = box().get('wo-1')!;
      server.order = server.order.copyWith(version: 7);
      final at = DateTime.now();
      await outbox.enqueue(WorkOrderOutboxFactory.acknowledge(wo, acknowledgedAt: at));
      final assign = WorkOrderOutboxFactory.assign(wo, 'tech-1')
          .copyWith(occurredAt: at.add(const Duration(seconds: 1)));
      await outbox.enqueue(assign);
      await engine.syncNow();
      expect(outbox.getCommand(assign.commandId)!.status, OutboxCommandStatus.failedConflict);
    });

    test('nothing is left in the queue once it was sent', () async {
      await start(order());
      await repository.acknowledgeWorkOrder('wo-1', caller: lead);
      await settle();
      expect(server.received.single.commandType, 'acknowledge_work_order');
      expect(await outbox.getCommandsForAggregate('wo-1'), isEmpty);
    });
  });

  test('a closed order opens again, with nobody on it', () async {
    await start(order(
      status: WorkOrderStatus.verifiedClosed,
      version: 5,
      technician: 'tech-1',
    ));
    await repository.reopenWorkOrder('wo-1', reason: 'came back', caller: lead);
    expect(box().get('wo-1')!.assignedToTechnicianId, isNull);
    await settle();
    expect(server.received.single.expectedVersion, 5);
    expect(server.order.status, WorkOrderStatus.open);
    expect(box().get('wo-1')!.version, 6);
  });

  testWidgets('a refusal by the server is told in plain words and the order goes back', (tester) async {
    await tester.runAsync(() => start(order(
          status: WorkOrderStatus.inProgress,
          technician: MockUsers.mechanicalTech.id,
        )));
    server.refuse = const PostgrestException(message: 'STOCK_NOT_ENOUGH: 2', code: 'P0001');
    final cubit = WorkOrderCubit(repository, syncEngine: engine);
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: const MaterialApp(
          home: RefusalListener(child: Scaffold(body: SizedBox())),
        ),
      ),
    );

    await tester.runAsync(() async {
      await cubit.loadWorkOrders();
      await cubit.addSpareParts('wo-1', const [
        (
          part: CatalogPart(
            id: 'p',
            code: 'OIL',
            name: 'Oil',
            unit: 'liter',
            onHand: 2,
            reorderLevel: 0,
          ),
          qty: 2.5,
        ),
      ], caller: MockUsers.mechanicalTech);
      await settle();
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Only 2 in the store'), findsOneWidget);
    expect(server.received.single.payload['quantity'], 2.5);
    expect(box().get('wo-1')!.spareParts, isEmpty);
    await tester.runAsync(cubit.close);
  });

  test('quantities keep their decimals from the server and on the phone', () {
    final part = WorkOrderRemoteMapper.sparePartFromRow({
      'id': 'x',
      'part_code': 'OIL',
      'part_name': 'Oil',
      'quantity': 2.75,
      'returned_quantity': 0.5,
    });
    expect(part.quantityUsed, 2.75);
    expect(part.keptQuantity, 2.25);
  });

  test('parts switched off are not offered', () async {
    final hiveBox = await Hive.openBox<dynamic>(SparePartsCatalogRepository.boxName);
    await hiveBox.clear();
    final repo = SparePartsCatalogRepository(
      fetchPartsRemote: () async => [
        {'id': '1', 'part_code': 'A', 'name': 'A', 'unit': 'piece', 'quantity_on_hand': 1, 'is_active': true},
        {'id': '2', 'part_code': 'B', 'name': 'B', 'unit': 'piece', 'quantity_on_hand': 1, 'is_active': false},
      ],
    );
    expect([for (final p in await repo.getAll(refresh: true)) p.id], ['1']);
  });

  test('a recording still on the phone is told apart from one on the server', () {
    expect(isRecordingOnPhone('wo-1', '/data/user/0/app/voice_note_1.m4a'), isTrue);
    expect(isRecordingOnPhone('wo-1', 'wo-1/voice-notes/voice_note_1.m4a'), isFalse);
  });

  test('sample people stored by an old version are recognised', () async {
    final users = await Hive.openBox<UserModel>('sample_users_test');
    for (final u in FactorySeedData.getInitialUsers()) {
      await users.put(u.id, u);
    }
    await users.close();
    final again = await Hive.openBox<UserModel>('sample_users_test');
    for (final u in FactorySeedData.getInitialUsers()) {
      expect(again.get(u.id), u);
    }
  });

  test('two trades finish their own halves once somebody was given one', () {
    SpecialtyTrackItem half(String trade, [String? who, String status = 'open']) => SpecialtyTrackItem(
          id: trade,
          workOrderId: 'wo-1',
          specialty: trade,
          status: status,
          assignedTo: who,
        );
    expect(finishedByTrades([half('mechanical', 't1')]), isFalse);
    expect(finishedByTrades([half('mechanical'), half('electrical')]), isFalse);
    expect(finishedByTrades([half('mechanical', 't1'), half('electrical')]), isTrue);
    // Sent back after both were done: the order's own form is needed again.
    expect(
      finishedByTrades([
        half('mechanical', 't1', 'completed'),
        half('electrical', 't2', 'completed'),
      ]),
      isFalse,
    );
  });

  group('preventive checks', () {
    PmItem item(String id, {bool archived = false}) => PmItem(
          id: id,
          templateId: 't',
          position: 1,
          labelAr: id,
          labelEn: id,
          itemType: PmItemType.numeric,
          minValue: 0,
          maxValue: 50,
          isArchived: archived,
        );
    PmReading reading(String id) =>
        PmReading(workOrderId: 'wo-1', itemId: id, numericValue: 1, isException: false);

    test('an archived check stays only where it was answered', () {
      final items = [item('a'), item('b', archived: true), item('c', archived: true)];
      final shown = pmItemsFor(items, {'c': reading('c')});
      expect([for (final i in shown) i.id], ['a', 'c']);
    });

    testWidgets('a number is saved once, when the field is left', (tester) async {
      final saved = <PmReading>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PmItemTile(
              item: item('a'),
              reading: null,
              workOrderId: 'wo-1',
              enabled: true,
              onSaved: saved.add,
            ),
          ),
        ),
      );
      final field = find.byKey(const Key('pm_num_a'));
      await tester.enterText(field, '4');
      await tester.enterText(field, '٤٢');
      expect(saved, isEmpty);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect([for (final r in saved) r.numericValue], [42]);
    });
  });
}

/// The repository only reads single orders from the server.
class _NoSync implements WorkOrderRemoteDataSource {
  final _Server server;
  _NoSync(this.server);

  @override
  Future<void> syncWorkOrder(WorkOrderModel workOrder) async {}

  @override
  Future<WorkOrderModel?> fetchWorkOrderById(String id) =>
      server.fetchWorkOrderById(id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

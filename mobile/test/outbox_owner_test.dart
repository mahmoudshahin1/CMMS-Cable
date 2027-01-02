import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:orning_and_evening_remembrances/core/database/adapters/outbox_command_adapter.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_command.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_local_data_source.dart';

OutboxCommand _command(String id, {String? owner, DateTime? nextRetryAt}) => OutboxCommand(
      commandId: id,
      commandType: 'start_work_order',
      aggregateId: 'wo-$id',
      payload: const {},
      occurredAt: DateTime(2027, 1, 4, 15, 20),
      ownerId: owner,
      nextRetryAt: nextRetryAt,
    );

/// What app 1.4.2 to 1.5.2 wrote: the same without the last field, whose work it is.
class _OldAdapter extends TypeAdapter<OutboxCommand> {
  @override
  final int typeId = 16;
  @override
  OutboxCommand read(BinaryReader reader) => throw UnimplementedError();
  @override
  void write(BinaryWriter writer, OutboxCommand obj) {
    final fields = [
      obj.commandId, obj.commandType, obj.aggregateId, '{"p_title":"noise"}', obj.occurredAt, obj.status,
      obj.attempts, obj.lastError, obj.expectedVersion, obj.processedAt, obj.nextRetryAt,
    ];
    writer.writeByte(fields.length);
    for (final (i, field) in fields.indexed) {
      writer
        ..writeByte(i)
        ..write(field);
    }
  }
}

void main() {
  late Directory dir;
  late Box<OutboxCommand> box;
  var signedIn = 'user-a';
  late HiveOutboxLocalDataSource outbox;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('cmms_owner_test_');
    Hive.init(dir.path);
    if (!Hive.isAdapterRegistered(17)) Hive.registerAdapter(OutboxCommandStatusAdapter());
    if (!Hive.isAdapterRegistered(16)) Hive.registerAdapter(OutboxCommandAdapter());
    box = await Hive.openBox<OutboxCommand>('owner_test_outbox');
  });
  tearDownAll(() async {
    await Hive.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  setUp(() async {
    await box.clear();
    signedIn = 'user-a';
    outbox = HiveOutboxLocalDataSource(box: box, signedInUserId: () => signedIn);
  });

  test('a queued command takes its author and keeps it', () async {
    await outbox.enqueue(_command('1'));
    signedIn = 'user-b';
    await outbox.enqueue(box.get('1')!.copyWith(attempts: 2));

    expect(box.get('1')!.ownerId, 'user-a');
    expect(OutboxCommand.fromJson(box.get('1')!.toJson()).ownerId, 'user-a');
  });

  test('work that waits on the phone is still there after the app is updated', () async {
    Hive.registerAdapter(_OldAdapter(), override: true);
    var old = await Hive.openBox<OutboxCommand>('before_update');
    await old.put('w', _command('w'));
    await old.close();
    Hive.registerAdapter(OutboxCommandAdapter(), override: true);
    old = await Hive.openBox<OutboxCommand>('before_update');
    final kept = old.get('w')!;
    expect((kept.commandId, kept.commandType, kept.payload['p_title'], kept.ownerId), ('w', 'start_work_order', 'noise', null));
    expect(kept.status, _command('w').status);
  });

  test('work queued by an older version goes to whoever it is adopted by', () async {
    await box.put('old', _command('old'));
    await box.put('theirs', _command('theirs', owner: 'user-c'));
    await outbox.adoptUnowned('user-a');

    expect(box.get('old')!.ownerId, 'user-a');
    expect(box.get('theirs')!.ownerId, 'user-c');
  });

  test("another person's queued work does not count for this one", () async {
    await outbox.enqueue(_command('1'));
    expect(await outbox.hasPendingForAggregate('wo-1'), isTrue);
    signedIn = 'user-b';
    expect(await outbox.hasPendingForAggregate('wo-1'), isFalse);
  });

  test('a command waiting for another try is still unsent', () async {
    await outbox.enqueue(_command('1', nextRetryAt: DateTime.now().add(const Duration(hours: 1))));

    expect(await outbox.getPendingCommands(), isEmpty);
    expect(await outbox.getUnsentCommands(), hasLength(1));
  });
}

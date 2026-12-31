import 'package:flutter_test/flutter_test.dart';
import 'package:orning_and_evening_remembrances/core/sync/outbox/outbox_command.dart';

void main() {
  test('a queued command keeps its author through storage and copies', () {
    final command = OutboxCommand(
      commandId: 'c1',
      commandType: 'start',
      aggregateId: 'wo1',
      payload: const {},
      occurredAt: DateTime(2027, 1, 4, 15, 20),
      ownerId: 'user-a',
    );

    expect(OutboxCommand.fromJson(command.toJson()).ownerId, 'user-a');
    expect(command.copyWith(attempts: 2).ownerId, 'user-a');
  });
}

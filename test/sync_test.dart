import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/data/app_database.dart';
import 'test_db_helper.dart';

void main() {
  test('sync: node registry and durable outbox seed correctly', () async {
    final repo = await resetAndSeed();

    final nodes = await repo.nodes();
    expect(nodes.length, 4);
    final local = nodes.firstWhere((n) => n.isLocal);
    expect(local.id, 'node-ws04');
    expect(local.schemaVersion, '5');
    expect(local.policyVersion, '1');
    expect(local.protocolVersion, '1');
    expect(nodes.firstWhere((n) => n.id == 'node-lab02').status, 'offline');
    expect(nodes.firstWhere((n) => n.role == 'cloud_bridge').address,
        contains('backup.tovolabs.io'));

    final entries = await repo.outbox();
    expect(entries.length, 7);
    expect(entries.where((e) => e.pending).length, 5);
    expect(entries.firstWhere((e) => e.id == 'ob-1').attempts, 1);
    expect((await repo.outbox(pendingOnly: true)).length, 5);

    final summary = await repo.syncSummary();
    expect(summary['nodes'], 4);
    expect(summary['online'], 3);
    expect(summary['offline'], 1);
    expect(summary['quarantined'], 0);
    expect(summary['pending'], 5);
    expect(summary['synced'], 2);

    await AppDatabase().close();
  });

  test('sync: enqueue appends a pending delta without sending it', () async {
    final repo = await resetAndSeed();

    final before = await repo.outbox(pendingOnly: true);
    final entry = await repo.enqueue(
      entity: 'claim',
      entityId: 'c-9',
      operation: 'approve',
      payload: '{"amount":120.0}',
    );
    expect(entry.pending, isTrue);
    expect(entry.attempts, 0);

    final after = await repo.outbox(pendingOnly: true);
    expect(after.length, before.length + 1);
    expect(after.any((e) => e.id == entry.id), isTrue);

    await AppDatabase().close();
  });

  test('sync: drain acknowledges deltas and refreshes reachable nodes only',
      () async {
    final repo = await resetAndSeed();

    final drained = await repo.drainOutbox();
    expect(drained, 5);

    expect((await repo.outbox(pendingOnly: true)).isEmpty, isTrue);
    final all = await repo.outbox();
    expect(all.length, 7);
    expect(all.every((e) => e.attempts >= 1), isTrue);

    final nodes = await repo.nodes();
    final local = nodes.firstWhere((n) => n.isLocal);
    expect(local.pendingCount, 0);
    expect(local.lastSyncedAt, isNotNull);
    // An unreachable node is not optimistically marked as synced.
    final offline = nodes.firstWhere((n) => n.id == 'node-lab02');
    expect(offline.pendingCount, 5);
    expect(offline.lastSyncedAt, isNull);

    expect(await repo.drainOutbox(), 0);
    expect((await repo.syncSummary())['pending'], 0);

    await AppDatabase().close();
  });

  test('sync: single retry and quarantine/restore are explicit', () async {
    final repo = await resetAndSeed();

    await repo.retryOutboxEntry('ob-2');
    var entry = (await repo.outbox()).firstWhere((e) => e.id == 'ob-2');
    expect(entry.pending, isFalse);
    expect(entry.attempts, 1);

    await repo.setNodeStatus('node-ws07', 'quarantined');
    expect((await repo.nodes())
        .firstWhere((n) => n.id == 'node-ws07')
        .status, 'quarantined');
    expect((await repo.syncSummary())['quarantined'], 1);

    await repo.setNodeStatus('node-ws07', 'online');
    expect((await repo.syncSummary())['quarantined'], 0);

    expect(
      () => repo.setNodeStatus('node-ws07', 'bogus'),
      throwsA(isA<Exception>()),
    );

    await AppDatabase().close();
  });
}

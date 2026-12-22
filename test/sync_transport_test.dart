import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/app_database.dart';
import 'package:klonn/data/sync_transport.dart';
import 'package:klonn/features/sync/sync_transport_screen.dart';

import 'test_db_helper.dart';

String _rewriteBundle(
  Directory dir,
  String name,
  void Function(Map<String, dynamic>) edit,
) {
  final source = File('${dir.path}/klonn-bundle-node-ws04.json');
  final bundle = jsonDecode(source.readAsStringSync()) as Map<String, dynamic>;
  edit(bundle);
  final target = '${dir.path}/$name';
  File(target).writeAsStringSync(jsonEncode(bundle));
  return target;
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test(
    'export produces a valid bundle and acknowledges only exported rows',
    () async {
      await resetAndSeed();
      final transport = SyncTransport();
      final dir = Directory.systemTemp.createTempSync(
        'klonn_transport_export_',
      );
      try {
        final result = await transport.exportBundle(dir.path);

        expect(result.eventCount, 5);
        expect(result.nodeId, 'node-ws04');
        final file = File(result.filePath);
        expect(file.existsSync(), isTrue);
        expect(file.path.endsWith('klonn-bundle-node-ws04.json'), isTrue);

        final bundle =
            jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        expect(bundle['source_node'], 'node-ws04');
        expect(bundle['org_id'], 'org-1');
        expect(bundle['facility_id'], 'fac-a');
        expect(bundle['schema_version'], AppDatabase.schemaVersion);
        expect(bundle['policy_version'], kSyncPolicyVersion);
        expect(bundle['protocol_version'], kSyncProtocolVersion);

        final events = bundle['events'] as List<dynamic>;
        expect(events.length, 5);
        for (final raw in events) {
          final event = raw as Map<String, dynamic>;
          for (final key in const [
            'id',
            'entity',
            'entity_id',
            'operation',
            'payload',
            'attempts',
            'created_at',
          ]) {
            expect(event.containsKey(key), isTrue, reason: 'missing $key');
          }
        }

        expect((await transport.outbox(pendingOnly: true)).isEmpty, isTrue);
        expect((await transport.outbox()).length, 7);
        final local = (await transport.nodes()).firstWhere((n) => n.isLocal);
        expect(local.replicatedCount, 1245);
        expect(local.lastSyncedAt, isNotNull);
      } finally {
        dir.deleteSync(recursive: true);
        await AppDatabase().close();
      }
    },
  );

  test('import applies bundle events once and re-import is a no-op', () async {
    await resetAndSeed();
    final transport = SyncTransport();
    final dir = Directory.systemTemp.createTempSync('klonn_transport_apply_');
    try {
      final exported = await transport.exportBundle(dir.path);
      expect(exported.eventCount, 5);
      // Re-label the source so this node accepts the bundle it just wrote.
      final remote = _rewriteBundle(dir, 'from-ws07.json', (b) {
        b['source_node'] = 'node-ws07';
      });

      final first = await transport.importBundle(remote);
      expect(first.accepted, isTrue, reason: first.reason);
      expect(first.applied, 5);
      expect(first.skipped, 0);
      expect(first.outcomes.every((o) => o.status == 'applied'), isTrue);
      expect(await transport.appliedEventCount(), 5);

      final second = await transport.importBundle(remote);
      expect(second.accepted, isTrue, reason: second.reason);
      expect(second.applied, 0);
      expect(second.skipped, 5);
      expect(
        second.outcomes.every((o) => o.status == 'skipped_duplicate'),
        isTrue,
      );
      expect(await transport.appliedEventCount(), 5);
    } finally {
      dir.deleteSync(recursive: true);
      await AppDatabase().close();
    }
  });

  test('self-import is refused by node id', () async {
    await resetAndSeed();
    final transport = SyncTransport();
    final dir = Directory.systemTemp.createTempSync('klonn_transport_self_');
    try {
      final exported = await transport.exportBundle(dir.path);
      final result = await transport.importBundle(exported.filePath);

      expect(result.accepted, isFalse);
      expect(result.reason, contains('Self-import'));
      expect(result.applied, 0);
      expect(await transport.appliedEventCount(), 0);
    } finally {
      dir.deleteSync(recursive: true);
      await AppDatabase().close();
    }
  });

  test('schema and policy version mismatches are refused', () async {
    await resetAndSeed();
    final transport = SyncTransport();
    final dir = Directory.systemTemp.createTempSync('klonn_transport_gate_');
    try {
      await transport.exportBundle(dir.path);

      final badSchema = _rewriteBundle(dir, 'bad-schema.json', (b) {
        b['schema_version'] = 999;
      });
      final schemaResult = await transport.importBundle(badSchema);
      expect(schemaResult.accepted, isFalse);
      expect(schemaResult.reason, contains('Schema version mismatch'));

      final badPolicy = _rewriteBundle(dir, 'bad-policy.json', (b) {
        b['policy_version'] = 'v2';
      });
      final policyResult = await transport.importBundle(badPolicy);
      expect(policyResult.accepted, isFalse);
      expect(policyResult.reason, contains('Policy version mismatch'));

      expect(await transport.appliedEventCount(), 0);
    } finally {
      dir.deleteSync(recursive: true);
      await AppDatabase().close();
    }
  });

  test('a stale event is skipped as a conflict with a reason', () async {
    await resetAndSeed();
    final transport = SyncTransport();
    final dir = Directory.systemTemp.createTempSync(
      'klonn_transport_conflict_',
    );
    try {
      await transport.exportBundle(dir.path);
      final stale = _rewriteBundle(dir, 'stale.json', (b) {
        b['source_node'] = 'node-ws07';
        final events = b['events'] as List<dynamic>;
        (events.first as Map<String, dynamic>)['created_at'] =
            '2020-01-01T00:00:00.000Z';
      });

      final result = await transport.importBundle(stale);
      expect(result.accepted, isTrue, reason: result.reason);
      final conflict = result.outcomes.firstWhere(
        (o) => o.status == 'skipped_conflict',
      );
      expect(conflict.reason, contains('newer'));
      expect(result.applied, 4);
      expect(result.skipped, 1);
      expect(await transport.appliedEventCount(), 4);
    } finally {
      dir.deleteSync(recursive: true);
      await AppDatabase().close();
    }
  });

  testWidgets('screen renders the node registry', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.runAsync(resetAndSeed);
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SyncTransportScreen(onToast: (_) {}),
            ),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () async =>
              await Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }

      expect(tester.takeException(), isNull);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Sync Transport'), findsOneWidget);
      expect(find.text('Replica nodes'), findsOneWidget);
      expect(find.text('Workstation 04 (this device)'), findsOneWidget);
    } finally {
      await tester.runAsync(() => AppDatabase().close());
    }
  });
}

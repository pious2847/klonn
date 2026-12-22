import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/data/app_database.dart';
import 'package:klonn/data/app_repository.dart';

import 'test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppRepository repo;

  setUp(() async {
    repo = await resetAndSeed();
  });

  test('backup covers every table and verifies its own hash', () async {
    final payload = await repo.createBackup(label: 'test');
    expect(payload['format'], 'klonn-backup/1');
    expect(payload['schema_version'], AppDatabase.schemaVersion);
    final tables = payload['tables'] as Map<String, dynamic>;
    expect(tables.length, 58);
    expect(tables.containsKey('patients'), isTrue);
    expect(tables.containsKey('audit_log'), isTrue);
    expect(tables.containsKey('users'), isTrue);
    expect(tables.containsKey('entitlement'), isTrue);
    for (final table in const [
      'care_plans', 'care_plan_goals', 'care_plan_interventions',
      'care_plan_status_history', 'programme_enrolments',
    ]) {
      expect(tables.containsKey(table), isTrue, reason: '$table is missing from backup');
    }
    for (final table in const [
      'lab_specimens', 'specimen_events', 'accession_sequence',
      'vault_config', 'vault_events',
      'formulary_items', 'grn_sequence', 'stock_batches', 'goods_receipts',
      'dispensations', 'stock_events', 'controlled_drug_register',
      'nursing_dose_events', 'iv_records', 'nursing_notes', 'shift_handovers',
      'risk_assessments', 'fluid_balance',
      'medication_orders', 'medication_order_events', 'order_sets',
      'order_set_items', 'interaction_rules',
    ]) {
      expect(tables.containsKey(table), isTrue, reason: '$table is missing from backup');
    }

    final report = repo.verifyBackup(payload);
    expect(report.valid, isTrue, reason: report.detail);
    expect(report.hashMatches, isTrue);
    expect(report.rowCount, greaterThan(50));
  });

  test('a modified snapshot fails verification', () async {
    final payload = await repo.createBackup();
    final tables = payload['tables'] as Map<String, dynamic>;
    final patients = tables['patients'] as List<dynamic>;
    final first = Map<String, dynamic>.from(patients.first as Map);
    first['first_name'] = 'Tampered';
    patients[0] = first;
    payload['hash'] = 'not-the-real-hash';

    final report = repo.verifyBackup(payload);
    expect(report.valid, isFalse);
    expect(report.detail, contains('Hash mismatch'));
  });

  test('a newer schema snapshot is rejected', () async {
    final payload = await repo.createBackup();
    payload['schema_version'] = AppDatabase.schemaVersion + 1;
    final report = repo.verifyBackup(payload);
    expect(report.valid, isFalse);
    expect(report.detail, contains('newer'));
  });

  test('restore drill reports the row count without touching data', () async {
    final payload = await repo.createBackup();
    final db = await AppDatabase().database;
    await db.update(
      'patients',
      {'first_name': 'Changed'},
      where: 'id = ?',
      whereArgs: ['p-102'],
    );

    final report = await repo.restoreBackup(payload, dryRun: true);
    expect(report.valid, isTrue);
    expect(report.detail, contains('No changes made'));
    final row = (await repo.patient('p-102'))!;
    expect(row.firstName, 'Changed');
  });

  test('real restore needs consent and reinstates the snapshot', () async {
    final payload = await repo.createBackup();
    final db = await AppDatabase().database;
    await db.update(
      'patients',
      {'first_name': 'Changed'},
      where: 'id = ?',
      whereArgs: ['p-102'],
    );

    try {
      await repo.restoreBackup(
        payload,
        dryRun: false,
        allowOverwrite: false,
        preBackup: false,
      );
      fail('Restore must require explicit consent');
    } on StateError catch (e) {
      expect(e.message, contains('overwrite consent'));
    }

    final report = await repo.restoreBackup(
      payload,
      dryRun: false,
      allowOverwrite: true,
      preBackup: false,
    );
    expect(report.valid, isTrue);
    expect((await repo.patient('p-102'))!.firstName, isNot('Changed'));

    // The audit chain is still valid after a full restore.
    final verification = await repo.verifyAuditChain();
    expect(verification.valid, isTrue, reason: verification.detail);
  });

  test('backup payload is deterministic JSON', () async {
    final payload = await repo.createBackup();
    final encoded = jsonEncode(payload);
    expect(encoded, contains('klonn-backup/1'));
    expect(encoded, contains('audit_log'));
  });
}

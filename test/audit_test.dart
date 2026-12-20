import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/audit/audit_chain.dart';
import 'package:klonn/data/app_database.dart';
import 'package:klonn/data/app_repository.dart';
import 'package:klonn/domain/models.dart';

import 'test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppRepository repo;

  setUp(() async {
    repo = await resetAndSeed();
  });

  test('seeded audit events form a valid hash chain', () async {
    final rows = await repo.auditEntries();
    expect(rows.length, 4);
    expect(rows.map((r) => r.sequence).toList()..sort(), [1, 2, 3, 4]);
    final verification = await repo.verifyAuditChain();
    expect(verification.valid, isTrue, reason: verification.detail);
    expect(verification.detail, contains('4 events'));
  });

  test('append links to the previous hash and keeps the chain valid',
      () async {
    final before = await repo.auditEntries();
    final last = before.first; // DESC order

    final appended = await repo.appendAudit(
      actorId: 'u-doc-a',
      actorName: 'Dr. A. Kofi',
      action: 'viewRecord',
      patientId: 'p-204',
      policyId: 'perm-treatment-record',
      allowed: true,
      reason: 'Test decision',
      context: '{"purposeOfUse":"treatment"}',
    );

    expect(appended.sequence, last.sequence + 1);
    expect(appended.prevHash, last.hash);
    expect(
      appended.hash,
      AuditChain.forRecord(appended, last.hash),
    );

    final verification = await repo.verifyAuditChain();
    expect(verification.valid, isTrue, reason: verification.detail);
    expect(verification.detail, contains('5 events'));
  });

  test('changing an earlier row breaks verification', () async {
    final db = await AppDatabase().database;
    await db.update(
      'audit_log',
      {'reason': 'tampered'},
      where: 'sequence = ?',
      whereArgs: [2],
    );

    final verification = await repo.verifyAuditChain();
    expect(verification.valid, isFalse);
    expect(verification.brokenSequence, 2);
  });

  test('removing an earlier row breaks verification', () async {
    final db = await AppDatabase().database;
    await db.delete('audit_log', where: 'sequence = ?', whereArgs: [2]);

    final verification = await repo.verifyAuditChain();
    expect(verification.valid, isFalse);
    expect(verification.brokenSequence, 3);
  });

  test('audit entries can be filtered by decision, actor and text', () async {
    final denied = await repo.auditEntries(allowed: false);
    expect(denied.length, 1);
    expect(denied.first.policyId, 'forbid-billing-behavioral');

    final byActor = await repo.auditEntries(actorId: 'u-doc-a');
    expect(byActor.length, 1);
    expect(byActor.first.actorName, 'Dr. A. Kofi');

    final searched = await repo.auditEntries(search: 'emergency');
    expect(searched.length, 1);
    expect(searched.first.policyId, 'perm-emergency-breakglass');
  });

  test('stats and export report the real chain state', () async {
    final stats = await repo.auditStats();
    expect(stats['total'], 4);
    expect(stats['allowed'], 3);
    expect(stats['denied'], 1);
    expect(stats['actors'], 4);

    final payload = await repo.exportAudit();
    expect(payload['format'], 'klonn-audit-export/1');
    expect(payload['chain_valid'], isTrue);
    expect(payload['count'], 4);
    final records = payload['records'] as List<dynamic>;
    expect(records.first, isA<Map<String, dynamic>>());
    expect(records.first['decision'], isIn(['allow', 'deny']));

    // A filtered export still verifies against the complete chain.
    final filtered = await repo.exportAudit(allowed: false);
    expect(filtered['count'], 1);
    expect(filtered['chain_valid'], isTrue);
  });

  test('AuditRecord payload keeps the hash evidence', () async {
    final rows = await repo.auditEntries();
    final AuditRecord r = rows.first;
    final payload = r.toPayload();
    expect(payload['hash'], r.hash);
    expect(payload['prev_hash'], r.prevHash);
    expect(payload['sequence'], r.sequence);
    expect(r.shortHash.endsWith('…'), isTrue);
  });
}

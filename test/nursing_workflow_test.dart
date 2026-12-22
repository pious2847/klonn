import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/authz/authz_engine.dart';
import 'package:klonn/authz/authz_models.dart';
import 'package:klonn/data/app_repository.dart';

import 'test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppRepository repo;

  setUp(() async {
    repo = await resetAndSeed();
  });

  test('withheld and refused doses are recorded, validated and never deleted', () async {
    final event = await repo.recordDoseEvent(
      patientId: 'p-102', drugName: 'Amlodipine 5mg',
      action: 'refused', reason: 'Patient declined after meals',
      actor: 'u-nurse-a',
    );
    expect(event.action, 'refused');
    expect(event.reason, 'Patient declined after meals');

    await repo.recordDoseEvent(
      patientId: 'p-102', drugName: 'Metformin 500mg',
      action: 'withheld', reason: 'Nil by mouth for procedure',
      witness: 'u-nurse-b', actor: 'u-nurse-a',
    );
    final events = await repo.doseEvents('p-102');
    expect(events.length, 2);
    expect(events.map((e) => e.action), containsAll(['refused', 'withheld']));

    expect(
      () => repo.recordDoseEvent(
        patientId: 'p-102', drugName: 'X', action: 'given',
        reason: 'r', actor: 'u-nurse-a'),
      throwsStateError,
    );
    expect(
      () => repo.recordDoseEvent(
        patientId: 'p-102', drugName: 'X', action: 'refused',
        reason: '  ', actor: 'u-nurse-a'),
      throwsStateError,
    );
  });

  test('IV therapy follows running to stopped with a reason', () async {
    final iv = await repo.startIv(
      patientId: 'p-102', solution: 'Normal saline 0.9%',
      rateMlPerHour: 83, site: 'Right forearm', actor: 'u-nurse-a',
    );
    expect(iv.isRunning, isTrue);
    final running = await repo.ivRecords('p-102', runningOnly: true);
    expect(running.length, 1);

    expect(
      () => repo.stopIv(iv.id, reason: ' ', actor: 'u-nurse-a'),
      throwsStateError,
    );
    await repo.stopIv(iv.id, reason: 'Completed', actor: 'u-nurse-a');
    final all = await repo.ivRecords('p-102');
    expect(all.first.status, 'stopped');
    expect(all.first.stopReason, 'Completed');
    expect(all.first.stoppedAt, isNotNull);

    expect(
      () => repo.stopIv(iv.id, reason: 'Again', actor: 'u-nurse-a'),
      throwsStateError,
    );
  });

  test('nursing notes are drafted, signed, immutable and amendable', () async {
    final note = await repo.createNursingNote(
      patientId: 'p-102', assessment: 'Stable, mobilising well',
      intervention: 'Encouraged mobility', response: 'Tolerated',
      actor: 'u-nurse-a',
    );
    expect(note.status, 'draft');
    await repo.updateNursingNoteDraft(
      id: note.id, assessment: 'Stable, mobilising independently');
    await repo.signNursingNote(note.id, actor: 'u-nurse-a');

    await expectLater(
      repo.updateNursingNoteDraft(id: note.id, assessment: 'Changed'),
      throwsStateError,
    );

    final amendment = await repo.amendNursingNote(
      id: note.id, assessment: 'Stable, mobilising independently',
      intervention: 'Encouraged mobility', response: 'Tolerated well',
      reason: 'Clarified response', actor: 'u-nurse-a',
    );
    expect(amendment.amendmentOf, note.id);
    expect(amendment.status, 'signed');
    final notes = await repo.nursingNotes('p-102');
    expect(notes.length, 2);
    expect(notes.where((n) => n.id == note.id).single.status, 'signed');
  });

  test('shift handover is explicit and acknowledged once', () async {
    final handover = await repo.createShiftHandover(
      patientId: 'p-102', shift: 'night', handoverFrom: 'u-nurse-a',
      summary: 'Remains stable; awaiting morning review',
      pendingTasks: 'Bloods at 08:00', risks: 'Falls risk',
      actor: 'u-nurse-a',
    );
    expect(handover.isAcknowledged, isFalse);
    await repo.acknowledgeHandover(handover.id, actor: 'u-nurse-b');
    final all = await repo.handovers('p-102');
    expect(all.first.status, 'acknowledged');
    expect(all.first.acknowledgedBy, 'u-nurse-b');
    await expectLater(
      repo.acknowledgeHandover(handover.id, actor: 'u-nurse-b'),
      throwsStateError,
    );
  });

  test('risk assessments compute bands and validate input', () async {
    expect(AppRepository.riskCategory('falls', 10), 'low');
    expect(AppRepository.riskCategory('falls', 20), 'moderate');
    expect(AppRepository.riskCategory('falls', 30), 'high');
    expect(AppRepository.riskCategory('news2', 5), 'high');

    final high = await repo.recordRiskAssessment(
      patientId: 'p-102', assessmentType: 'falls', score: 30,
      findings: 'Unsteady gait', actions: 'Bed rails, assist',
      actor: 'u-nurse-a',
    );
    expect(high.category, 'high');
    final list = await repo.riskAssessments('p-102');
    expect(list.single.score, 30);
    expect(
      () => repo.recordRiskAssessment(
        patientId: 'p-102', assessmentType: 'falls', score: -1,
        actor: 'u-nurse-a'),
      throwsStateError,
    );
  });

  test('fluid balance derives net and validates volumes', () async {
    await repo.recordFluidEntry(
      patientId: 'p-102', intakeMl: 500, outputMl: 0,
      fluidType: 'Oral', route: 'oral', actor: 'u-nurse-a',
    );
    await repo.recordFluidEntry(
      patientId: 'p-102', intakeMl: 0, outputMl: 200,
      fluidType: 'Urine', route: 'urine', actor: 'u-nurse-a',
    );
    final entries = await repo.fluidEntries('p-102');
    expect(entries.length, 2);
    expect(entries.fold<int>(0, (s, e) => s + e.netMl), 300);
    expect(
      () => repo.recordFluidEntry(
        patientId: 'p-102', intakeMl: 0, outputMl: 0, actor: 'u-nurse-a'),
      throwsStateError,
    );
  });

  test('nursing views summarise running IVs, risks and open handovers', () async {
    await repo.startIv(
      patientId: 'p-102', solution: 'Normal saline', rateMlPerHour: 100,
      actor: 'u-nurse-a');
    await repo.recordRiskAssessment(
      patientId: 'p-102', assessmentType: 'falls', score: 30,
      actor: 'u-nurse-a');
    await repo.createShiftHandover(
      patientId: 'p-102', shift: 'day', handoverFrom: 'u-nurse-a',
      summary: 'Stable', actor: 'u-nurse-a');
    await repo.recordFluidEntry(
      patientId: 'p-102', intakeMl: 250, outputMl: 100, actor: 'u-nurse-a');

    final views = await repo.nursingViews();
    final row = views.firstWhere((v) => v.patient.id == 'p-102');
    expect(row.runningIv, 1);
    expect(row.highRisks, 1);
    expect(row.openHandovers, 1);
    expect(row.netFluid, 150);
  });

  test('nursing writes are patient and role scoped', () {
    final base = AuthzEngine.sample();
    final ctx = AuthzContext(purposeOfUse: 'treatment');
    // Physician and nurse on the care team may write; a pharmacist may not.
    expect(
      base.evaluate(userId: 'u-nurse-a', action: 'writeNursing',
          patientId: 'p-102', ctx: ctx).allowed,
      isTrue,
    );
    expect(
      base.evaluate(userId: 'u-doc-a', action: 'writeNursing',
          patientId: 'p-102', ctx: ctx).allowed,
      isTrue,
    );
    expect(
      base.evaluate(userId: 'u-nurse-a', action: 'writeNursing',
          patientId: 'p-204', ctx: ctx).allowed,
      isFalse,
    );
    final users = Map<String, AuthzUser>.from(base.users)
      ..['u-pharm-a'] = const AuthzUser(
        id: 'u-pharm-a', roleTemplate: 'pharmacist', facility: 'fac-a',
        org: 'org-1', careTeam: ['p-102'],
      );
    final engine = AuthzEngine(users: users, patients: base.patients);
    expect(
      engine.evaluate(userId: 'u-pharm-a', action: 'writeNursing',
          patientId: 'p-102', ctx: ctx).allowed,
      isFalse,
    );
  });
}

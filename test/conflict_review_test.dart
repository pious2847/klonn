import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/conflict/conflict_arbiter.dart';
import 'package:klonn/data/app_database.dart';
import 'test_db_helper.dart';

void main() {
  test('conflict: seeded cases carry rule provenance and parsed candidates',
      () async {
    final repo = await resetAndSeed();

    final rows = await repo.conflictCases();
    expect(rows.length, 3);
    final allergy = rows.firstWhere((c) => c.id == 'cf-1');
    expect(allergy.ruleId, 'R-ALLERGY');
    expect(allergy.mechanism, 'transport_conflict');
    expect(allergy.reviewRole, 'clinician');
    expect(allergy.patientName, 'Kwame Mensah');
    expect(allergy.candidates.length, 2);
    expect(allergy.candidates.first.op, 'set');
    expect(allergy.arbiterResult, ConflictArbiter.review);
    expect(allergy.arbiterDetail, contains('multi-value'));

    final adt = rows.firstWhere((c) => c.id == 'cf-3');
    expect(adt.ruleId, 'R-ADT');
    expect(adt.arbiterResult, 'discharged');
    expect(adt.arbiterDetail, contains('monotonic'));

    await AppDatabase().close();
  });

  test('conflict: dry run re-evaluates without writing a resolution', () async {
    final repo = await resetAndSeed();

    final before = await repo.conflictCase('cf-2');
    expect(before!.status, 'open');
    expect(before.resolution, isNull);

    final result = await repo.dryRunConflict('cf-2');
    expect(result.needsReview, isTrue);
    expect(result.detail, contains('pharmacist'));

    final after = await repo.conflictCase('cf-2');
    expect(after!.status, 'open');
    expect(after.resolution, isNull);
    expect(after.version, before.version);

    await AppDatabase().close();
  });

  test('conflict: assignment and human resolution require accountability',
      () async {
    final repo = await resetAndSeed();

    expect(
      () => repo.assignConflict('cf-1', ''),
      throwsA(isA<Exception>()),
    );
    await repo.assignConflict('cf-1', 'Dr. Mensah');
    var current = await repo.conflictCase('cf-1');
    expect(current!.status, 'in_review');
    expect(current.assignedTo, 'Dr. Mensah');
    expect(current.version, 2);

    expect(
      () => repo.resolveConflictWithReview(
        'cf-1', reviewer: 'Dr. Mensah', decision: 'rash', note: '',
      ),
      throwsA(isA<Exception>()),
    );
    expect(
      () => repo.resolveConflictWithReview(
        'cf-1', reviewer: '', decision: 'rash', note: 'reviewed',
      ),
      throwsA(isA<Exception>()),
    );
    expect(
      () => repo.resolveConflictWithReview(
        'cf-1', reviewer: 'Dr. Mensah', decision: '', note: 'reviewed',
      ),
      throwsA(isA<Exception>()),
    );

    await repo.resolveConflictWithReview(
      'cf-1',
      reviewer: 'Dr. Mensah',
      decision: 'anaphylaxis — treat as severe',
      note: 'Patient chart confirms anaphylaxis; both candidates retained.',
    );
    current = await repo.conflictCase('cf-1');
    expect(current!.status, 'resolved');
    expect(current.resolution, 'anaphylaxis — treat as severe');
    expect(current.resolutionNote, contains('both candidates retained'));
    expect(current.resolvedBy, 'Dr. Mensah');
    expect(current.resolvedAt, isNotNull);
    expect(current.version, 3);

    // A resolved case is immutable: no reassignment and no second resolution.
    expect(
      () => repo.assignConflict('cf-1', 'Nurse A'),
      throwsA(isA<Exception>()),
    );
    expect(
      () => repo.resolveConflictWithReview(
        'cf-1', reviewer: 'Nurse A', decision: 'rash', note: 'second guess',
      ),
      throwsA(isA<Exception>()),
    );

    final remaining = await repo.conflictCases();
    expect(remaining.where((c) => c.status == 'resolved').length, 1);

    await AppDatabase().close();
  });
}

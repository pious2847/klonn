import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/data/app_repository.dart';
import 'package:klonn/domain/models.dart';

import 'test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppRepository repo;

  setUp(() async {
    repo = await resetAndSeed();
  });

  test('emergency registration creates a flagged, unidentified record', () async {
    final before = (await repo.patients()).length;
    final em = await repo.registerEmergencyPatient(
      label: 'Unknown male, ED bay 2',
      recordedBy: 'nurse.ama',
    );
    expect(em.isEmergency, isTrue);
    expect(em.mrn, startsWith('EM-'));
    expect(em.lastName, contains('unidentified'));
    final rows = await repo.patientRows();
    expect(rows.length, before + 1);
    expect(rows.any((r) => r.patient.id == em.id && r.patient.isEmergency), isTrue);
    // Emergency records are not duplicate candidates for the general list.
    final candidates = await repo.duplicateCandidates();
    expect(candidates.any((p) => p.id == em.id), isFalse);
  });

  test('empty emergency label is rejected', () async {
    expect(
      () => repo.registerEmergencyPatient(label: '  ', recordedBy: 'nurse.ama'),
      throwsA(isA<StateError>()),
    );
  });

  test('emergency record converts to a full identified patient with an MRN', () async {
    final em = await repo.registerEmergencyPatient(
      label: 'Unknown female, triage 1',
      recordedBy: 'nurse.ama',
    );
    final converted = await repo.convertEmergencyPatient(
      patientId: em.id,
      firstName: 'Abena',
      lastName: 'Osei',
      dateOfBirth: '1984-06-12',
      sex: 'F',
      phone: '024 111 2222',
      convertedBy: 'dr.kofi',
    );
    expect(converted.isEmergency, isFalse);
    expect(converted.fullName, 'Abena Osei');
    expect(converted.mrn, startsWith('MRN-'));
    expect(converted.dateOfBirth, '1984-06-12');
    expect(converted.version, greaterThan(em.version));
    expect((await repo.patient(em.id))!.isEmergency, isFalse);
    // History of the conversion is auditable.
    final log = await repo.auditEntries(search: 'patient.emergency.convert');
    expect(log.any((e) => e.patientId == em.id && e.allowed), isTrue);
  });

  test('a converted emergency record can then take part in duplicate detection', () async {
    final em = await repo.registerEmergencyPatient(
      label: 'Unknown, ED',
      recordedBy: 'nurse.ama',
    );
    await repo.convertEmergencyPatient(
      patientId: em.id,
      firstName: 'Kwame',
      lastName: 'Mensah',
      dateOfBirth: '1972-03-14',
      sex: 'M',
      convertedBy: 'dr.kofi',
    );
    final candidates = await repo.duplicateCandidates();
    expect(candidates.any((p) => p.id == em.id), isTrue);
  });

  test('merge requires justification, reviewer and distinct records', () async {
    final p = Patient(
      id: 'p-dup-1',
      mrn: 'MRN-000999',
      firstName: 'Kwame',
      lastName: 'Mensah',
      dateOfBirth: '1972-03-14',
      sex: 'M',
      phone: '024 412 8890',
      address: 'Kumasi',
      sensitivity: 'normal',
      status: 'active',
      updatedAt: DateTime.now().toIso8601String(),
    );
    await repo.insertPatient(p);
    expect(
      () => repo.mergePatients(survivorId: 'p-102', absorbedId: 'p-102', reason: 'same person', reviewer: 'dr.a'),
      throwsA(isA<StateError>()),
    );
    expect(
      () => repo.mergePatients(survivorId: 'p-102', absorbedId: p.id, reason: 'short', reviewer: 'dr.a'),
      throwsA(isA<StateError>()),
    );
    expect(
      () => repo.mergePatients(survivorId: 'p-102', absorbedId: p.id, reason: 'Confirmed by phone and photo at registration', reviewer: ''),
      throwsA(isA<StateError>()),
    );
  });

  test('merge re-parents charts, keeps the absorbed record and records history', () async {
    final dup = Patient(
      id: 'p-dup-1',
      mrn: 'MRN-000999',
      firstName: 'Kwame',
      lastName: 'Mensah',
      dateOfBirth: '1972-03-14',
      sex: 'M',
      phone: '024 412 8890',
      address: 'Kumasi',
      sensitivity: 'normal',
      status: 'active',
      updatedAt: DateTime.now().toIso8601String(),
    );
    await repo.insertPatient(dup);
    await repo.createNote(
      patientId: dup.id,
      noteType: 'consultation',
      title: 'Registration note',
      body: 'Seen at OPD before duplicate discovered.',
      authoredBy: 'dr.kofi',
    );
    await repo.addIdentifier(
      patientId: dup.id,
      identifierType: 'nhis',
      value: 'NHIS-000999-1',
      verified: true,
    );

    final beforeNotes = (await repo.notesFor('p-102')).length;
    final outcome = await repo.mergePatients(
      survivorId: 'p-102',
      absorbedId: dup.id,
      reason: 'Same phone, name and date of birth; confirmed with patient at registration',
      reviewer: 'dr.kofi',
    );
    expect(outcome.movedCounts['clinical_notes'], 1);
    expect(outcome.movedCounts['patient_identifiers'], 1);
    expect(outcome.survivorId, 'p-102');
    expect(outcome.absorbedId, dup.id);

    // Chart rows now belong to the survivor.
    expect((await repo.notesFor('p-102')).length, beforeNotes + 1);
    expect((await repo.notesFor(dup.id)).isEmpty, isTrue);
    expect((await repo.identifiersFor('p-102')).any((i) => i.value == 'NHIS-000999-1'), isTrue);

    // The absorbed record is retained, marked merged, and resolves to the survivor.
    final absorbed = await repo.patient(dup.id);
    expect(absorbed, isNotNull);
    expect(absorbed!.isMerged, isTrue);
    expect(absorbed.mergedInto, 'p-102');
    expect(absorbed.status, 'merged');
    expect(absorbed.phone, isEmpty);
    expect((await repo.resolvePatient(dup.id))!.id, 'p-102');

    // The survivor keeps its MRN and identity.
    final survivor = await repo.patient('p-102');
    expect(survivor!.mrn, 'MRN-000102');
    expect(survivor.fullName, 'Kwame Mensah');

    // It is now an alias, not a live duplicate candidate.
    final aliases = await repo.aliasesFor('p-102');
    expect(aliases.any((a) => a.aliasPatientId == dup.id && a.aliasMrn == 'MRN-000999'), isTrue);
    final candidates = await repo.duplicateCandidates();
    expect(candidates.any((p) => p.id == dup.id), isFalse);
    expect(candidates.any((p) => p.id == 'p-102'), isFalse);

    // Merge history and audit trail hold the reviewer and reason.
    final history = await repo.mergeHistory(survivorId: 'p-102');
    expect(history.single.reviewer, 'dr.kofi');
    expect(history.single.reason, contains('Same phone'));
    expect(history.single.movedCounts['clinical_notes'], 1);
    expect(history.single.totalMoved, greaterThanOrEqualTo(2));
    final audit = await repo.auditEntries(search: 'patient.merge');
    expect(audit.any((e) => e.patientId == 'p-102' && e.allowed), isTrue);
  });

  test('merging an already merged record is rejected', () async {
    final dup = Patient(
      id: 'p-dup-1',
      mrn: 'MRN-000999',
      firstName: 'Kwame',
      lastName: 'Mensah',
      dateOfBirth: '1972-03-14',
      sex: 'M',
      phone: '024 412 8890',
      address: 'Kumasi',
      sensitivity: 'normal',
      status: 'active',
      updatedAt: DateTime.now().toIso8601String(),
    );
    await repo.insertPatient(dup);
    await repo.mergePatients(
      survivorId: 'p-102',
      absorbedId: dup.id,
      reason: 'Confirmed same patient after identity check at reception',
      reviewer: 'dr.kofi',
    );
    expect(
      () => repo.mergePatients(
        survivorId: 'p-204',
        absorbedId: dup.id,
        reason: 'Attempting to merge an absorbed record again should fail',
        reviewer: 'dr.kofi',
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('emergency records cannot be merged or used as a merge survivor', () async {
    final em = await repo.registerEmergencyPatient(
      label: 'Unknown male, ED',
      recordedBy: 'nurse.ama',
    );
    expect(
      () => repo.mergePatients(
        survivorId: 'p-102',
        absorbedId: em.id,
        reason: 'Trying to merge an unidentified emergency record directly',
        reviewer: 'dr.kofi',
      ),
      throwsA(isA<StateError>()),
    );
    expect(
      () => repo.mergePatients(
        survivorId: em.id,
        absorbedId: 'p-102',
        reason: 'Emergency placeholder should never absorb a real chart',
        reviewer: 'dr.kofi',
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('converting a non-emergency record is rejected', () async {
    expect(
      () => repo.convertEmergencyPatient(
        patientId: 'p-102',
        firstName: 'Kwame',
        lastName: 'Mensah',
        dateOfBirth: '1972-03-14',
        sex: 'M',
        convertedBy: 'dr.kofi',
      ),
      throwsA(isA<StateError>()),
    );
  });
}

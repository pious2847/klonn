import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/data/app_repository.dart';

import 'test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppRepository repo;

  setUp(() async {
    repo = await resetAndSeed();
  });

  test('clinical record seeds connect to real patients', () async {
    expect((await repo.vitalsFor('p-102')).length, 3);
    expect((await repo.latestVital('p-102'))!.systolic, 128);
    expect((await repo.notesFor('p-102')).length, 3);
    expect((await repo.problemsFor('p-102')).any((p) => p.code == 'E11.9'), isTrue);
    expect((await repo.documentsFor('p-102')).length, 2);
    expect((await repo.appointmentsFor('p-102')).length, 1);
    expect((await repo.queueFor(patientId: 'p-102')).length, 1);
    expect((await repo.consentsFor('p-102')).length, 2);
    expect((await repo.identifiersFor('p-102')).length, 2);
  });

  test('vitals are append-only and corrections are new observations', () async {
    final before = (await repo.vitalsFor('p-102')).length;
    final added = await repo.recordVitals(
      patientId: 'p-102',
      systolic: 130,
      diastolic: 84,
      heartRate: 78,
      notes: 'Correction after device re-read',
      source: 'device',
    );
    final after = await repo.vitalsFor('p-102');
    expect(after.length, before + 1);
    expect(after.first.id, added.id);
    expect(after.first.source, 'device');
    expect(await repo.count('vitals'), 7 + 1);
  });

  test('a signed note cannot be edited; amendment creates a linked note', () async {
    final original = (await repo.notesFor('p-102'))
        .firstWhere((n) => n.status == 'signed');
    expect(
      () => repo.signNote(original.id),
      throwsA(isA<StateError>()),
    );

    final amendment = await repo.amendNote(
      original.id,
      title: '${original.title} — corrected',
      body: 'Corrected clinical detail with retained provenance.',
    );
    expect(amendment.amendedFrom, original.id);
    expect(amendment.signed, isTrue);

    final notes = await repo.notesFor('p-102');
    expect(notes.length, 4);
    expect(
      notes.firstWhere((n) => n.id == original.id).body,
      original.body,
    );
  });

  test('a draft note becomes an accountable signed note', () async {
    final draft = (await repo.notesFor('p-102'))
        .firstWhere((n) => n.status == 'draft');
    await repo.signNote(draft.id);
    final signed = (await repo.notesFor('p-102'))
        .firstWhere((n) => n.id == draft.id);
    expect(signed.signed, isTrue);
    expect(signed.signedBy, draft.authoredBy);
  });

  test('appointment and queue state machines reject invalid jumps', () async {
    final appointment = (await repo.appointmentsFor('p-355')).first;
    expect(appointment.status, 'booked');
    await repo.setAppointmentStatus(appointment.id, 'checked_in');
    await repo.setAppointmentStatus(appointment.id, 'completed');
    expect(
      () => repo.setAppointmentStatus(appointment.id, 'booked'),
      throwsA(isA<StateError>()),
    );

    final next = await repo.callNextInQueue('Clinic');
    expect(next, isNotNull);
    expect(next!.status, 'called');
    expect(
      () => repo.setQueueStatus(next.id, 'completed'),
      throwsA(isA<StateError>()),
    );
    await repo.setQueueStatus(next.id, 'in_progress');
    await repo.setQueueStatus(next.id, 'completed');
  });

  test('consent withdrawal keeps the original grant visible', () async {
    final consent = (await repo.consentsFor('p-102'))
        .firstWhere((c) => c.consentType == 'procedure');
    expect(consent.inForce, isTrue);
    await repo.withdrawConsent(consent.id, note: 'Procedure cancelled');
    final after = (await repo.consentsFor('p-102'))
        .firstWhere((c) => c.id == consent.id);
    expect(after.inForce, isFalse);
    expect(after.withdrawnAt, isNotNull);
    expect(after.granted, isTrue);
    expect(await repo.consentInForce('p-102', 'procedure'), isNull);
    expect(await repo.consentInForce('p-102', 'treatment'), isNotNull);
  });

  test('identifier lookup and duplicate detection do not merge records', () async {
    expect(
      await repo.findPatientByIdentifier('nhis', 'NHIS-0088-4412'),
      'p-102',
    );
    expect(
      () => repo.addIdentifier(
        patientId: 'p-118',
        identifierType: 'nhis',
        value: 'NHIS-0088-4412',
      ),
      throwsA(isA<StateError>()),
    );

    final before = (await repo.patients()).length;
    await repo.insertPatient((await repo.patient('p-102'))!.copyWith(
      id: 'p-dup',
      mrn: 'MRN-009900',
      firstName: 'Kwame',
      lastName: 'Mensah',
    ));
    final duplicates = await repo.duplicateCandidates();
    expect(duplicates.map((p) => p.id), contains('p-dup'));
    expect((await repo.patients()).length, before + 1);
  });

  test('timeline merges every source and sorts newest first', () async {
    final timeline = await repo.clinicalTimeline('p-102');
    expect(timeline.length, greaterThan(15));
    expect(
      timeline.map((e) => e.kind).toSet(),
      containsAll(<String>[
        'allergy', 'vitals', 'note', 'problem', 'document',
        'appointment', 'queue', 'consent', 'result', 'order', 'encounter',
      ]),
    );
    for (var i = 1; i < timeline.length; i++) {
      expect(timeline[i - 1].at.compareTo(timeline[i].at), greaterThanOrEqualTo(0));
    }
  });

  test('clinical summary and documentation gaps come from rows', () async {
    final summary = await repo.clinicalSummary();
    expect(summary['vitals'], 7);
    expect(summary['active_problems'], 5);
    expect(summary['draft_notes'], 1);
    expect(summary['signed_notes'], 5);
    expect(summary['consents'], 3);

    final staleVitals = await repo.patientsWithStaleVitals(hours: 3);
    expect(staleVitals.map((p) => p.id), containsAll(['p-204', 'p-256', 'p-278']));
    expect((await repo.patientsWithoutRecentNote(hours: 3)).isNotEmpty, isTrue);
  });
}

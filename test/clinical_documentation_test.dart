import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/data/app_database.dart';
import 'package:klonn/data/app_repository.dart';
import 'package:klonn/domain/clinical_templates.dart';
import 'package:klonn/domain/icd10_catalog.dart';
import 'package:klonn/features/triage/triage_data.dart';

import 'test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppRepository repo;

  setUp(() async {
    repo = await resetAndSeed();
  });

  group('structured clinical documentation', () {
    test('renders only filled sections and restores them by heading', () {
      final template = kSoapTemplates.first;
      final note = StructuredNote(
        reason: 'Chest pain for two days',
        observations: '',
        assessment: 'Possible angina',
        plan: 'ECG and admission',
        followUp: '',
      );
      final body = note.narrative(template);

      expect(body, contains(template.reasonLabel));
      expect(body, contains(template.assessmentLabel));
      expect(body, isNot(contains(template.observationsLabel)));
      expect(body, isNot(contains(template.followUpLabel)));

      final restored = StructuredNote.fromNarrative(body, template);
      expect(restored.reason, 'Chest pain for two days');
      expect(restored.observations, isEmpty);
      expect(restored.assessment, 'Possible angina');
      expect(restored.plan, 'ECG and admission');
      expect(restored.followUp, isEmpty);
    });

    test('merges earlier template wording without losing content', () {
      final admission = StructuredNote(
        reason: 'Chest pain',
        observations: 'BP 148/92',
        assessment: 'ACS suspected',
        plan: 'Admit for ECG',
        followUp: 'Cardiology review',
      ).narrative(kSoapTemplates.first);
      final discharge = StructuredNote(
        reason: 'Symptoms improved',
        observations: 'Discharge ECG sinus rhythm',
        assessment: 'Stable',
        plan: 'Aspirin and clinic review',
        followUp: 'Review in one week',
      ).narrative(kSoapTemplates.last);

      final merged = StructuredNote.fromAnyTemplate(
        '$admission\n\n$discharge',
        kSoapTemplates.first,
      );
      expect(merged.reason, contains('Chest pain'));
      expect(merged.reason, contains('Symptoms improved'));
      expect(merged.plan, contains('Admit for ECG'));
      expect(merged.plan, contains('Aspirin and clinic review'));
      expect(merged.followUp, contains('Review in one week'));
    });

    test('isStructured separates labelled notes from free text', () {
      final structured = StructuredNote(
        reason: 'Review of diabetes',
        observations: 'HbA1c 8.1%',
        assessment: 'Above target',
        plan: 'Adjust metformin',
        followUp: 'Three months',
      ).narrative(kSoapTemplates[1]);

      expect(StructuredNote.isStructured(structured), isTrue);
      expect(
        StructuredNote.isStructured('Free text: patient reviewed today.'),
        isFalse,
      );
      expect(StructuredNote.isStructured(''), isFalse);
    });
  });

  group('offline ICD-10 reference', () {
    test('searches by code prefix and by label', () {
      expect(
        IcdLookup.search('e11').map((c) => c.code),
        containsAll(['E11.9', 'E11.65']),
      );
      expect(
        IcdLookup.search('malaria').map((c) => c.code),
        containsAll(['B50.9', 'B54']),
      );
      expect(IcdLookup.search(''), kIcd10Catalog);
    });

    test('validates only bundled codes and never guesses a near match', () {
      expect(IcdLookup.isValid(' i10 '), isTrue);
      expect(IcdLookup.isValid('ZZZ'), isFalse);
      expect(IcdLookup.exact('i10')?.label, 'Essential (primary) hypertension');
      expect(IcdLookup.exact('I1'), isNull);
    });
  });

  group('draft and coded documentation writes', () {
    test('draft edits are versioned and stop once the note is signed', () async {
      final db = await AppDatabase().database;
      final draft = (await repo.notesFor(
        'p-102',
      )).firstWhere((n) => n.status == 'draft');
      final versionBefore =
          (await db.query(
                'clinical_notes',
                where: 'id = ?',
                whereArgs: [draft.id],
              )).first['version']
              as int;

      const editedBody =
          'Reason:\nReview of glycaemic control\n\nPlan:\nIncrease review frequency';
      await repo.updateDraftNote(
        draft.id,
        title: 'Revised diabetes review',
        body: editedBody,
        noteType: 'consultation',
        sensitivity: 'high_risk',
      );

      final versionAfter =
          (await db.query(
                'clinical_notes',
                where: 'id = ?',
                whereArgs: [draft.id],
              )).first['version']
              as int;
      expect(versionAfter, versionBefore + 1);

      final updated = (await repo.notesFor(
        'p-102',
      )).firstWhere((n) => n.id == draft.id);
      expect(updated.title, 'Revised diabetes review');
      expect(updated.body, editedBody);
      expect(updated.noteType, 'consultation');
      expect(updated.sensitivity, 'high_risk');

      await repo.signNote(draft.id, signedBy: 'u-doc-b');
      final signed = (await repo.notesFor(
        'p-102',
      )).firstWhere((n) => n.id == draft.id);
      expect(signed.signed, isTrue);
      expect(signed.signedBy, 'u-doc-b');
      expect(signed.body, editedBody);
      expect(
        () => repo.updateDraftNote(
          draft.id,
          title: 'Late edit',
          body: 'Must not overwrite signed content',
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('invalid note types, sensitivities and codes are rejected', () async {
      expect(
        () => repo.createNote(
          patientId: 'p-102',
          noteType: 'unknown',
          title: 'Bad type',
          body: 'Content',
        ),
        throwsA(isA<StateError>()),
      );
      expect(
        () => repo.createNote(
          patientId: 'p-102',
          noteType: 'progress',
          title: 'Bad sensitivity',
          body: 'Content',
          sensitivity: 'public',
        ),
        throwsA(isA<StateError>()),
      );
      expect(
        () => repo.createProblem(
          patientId: 'p-102',
          title: 'Coded problem',
          code: 'ZZZ',
        ),
        throwsA(isA<StateError>()),
      );
      expect(
        () => repo.createProblem(
          patientId: 'p-102',
          title: 'Dated problem',
          onsetDate: 'yesterday',
        ),
        throwsA(isA<StateError>()),
      );

      final problem = await repo.createProblem(
        patientId: 'p-102',
        title: 'Essential hypertension',
        code: 'i10',
        onsetDate: '2026-01-12',
        recordedBy: 'u-nurse-a',
      );
      expect(problem.code, 'i10');
      expect(problem.recordedBy, 'u-nurse-a');
    });
  });

  group('appointment and queue workflow data', () {
    test(
      'overlapping bookings are rejected for the same provider and clinic',
      () async {
        final when = DateTime.now().add(const Duration(days: 3));
        final first = await repo.createAppointment(
          patientId: 'p-102',
          department: 'Eye Clinic',
          scheduledAt: when.toIso8601String(),
          providerId: 'u-doc-a',
          durationMinutes: 30,
        );
        expect(
          () => repo.createAppointment(
            patientId: 'p-204',
            department: 'Eye Clinic',
            scheduledAt: when
                .add(const Duration(minutes: 15))
                .toIso8601String(),
            providerId: 'u-doc-a',
            durationMinutes: 30,
          ),
          throwsA(isA<StateError>()),
        );
        final later = await repo.createAppointment(
          patientId: 'p-204',
          department: 'Eye Clinic',
          scheduledAt: when.add(const Duration(minutes: 30)).toIso8601String(),
          providerId: 'u-doc-a',
          durationMinutes: 30,
        );
        expect(later.id, isNot(first.id));
      },
    );

    test(
      'terminal timestamps and joined worklist views reflect real rows',
      () async {
        final appointment = (await repo.appointmentsFor('p-355')).first;
        await repo.setAppointmentStatus(appointment.id, 'checked_in');
        await repo.setAppointmentStatus(appointment.id, 'completed');

        final db = await AppDatabase().database;
        final appointmentView = (await db.appointmentViews()).firstWhere(
          (view) => view.id == appointment.id,
        );
        expect(appointmentView.checkedInAt, isNotEmpty);
        expect(appointmentView.completedAt, isNotEmpty);
        expect(appointmentView.patientName, isNotEmpty);

        final entry = await repo.checkInToQueue(
          patientId: 'p-278',
          department: 'Review Clinic',
          queueType: 'walk_in',
          priority: 'urgent',
        );
        await repo.setQueueStatus(entry.id, 'called');
        await repo.setQueueStatus(entry.id, 'in_progress');
        await repo.setQueueStatus(entry.id, 'completed');

        final queueView = (await db.queueViews(
          department: 'Review Clinic',
        )).firstWhere((view) => view.id == entry.id);
        expect(queueView.calledAt, isNotNull);
        expect(queueView.currentWait, greaterThanOrEqualTo(Duration.zero));
        expect(queueView.mrn, isNotEmpty);
      },
    );

    test('repeat check-in is rejected while a visit is active', () async {
      final entry = await repo.checkInToQueue(
        patientId: 'p-204',
        department: 'Duplicate Clinic',
        queueType: 'walk_in',
      );
      expect(entry.status, 'waiting');
      expect(
        () => repo.checkInToQueue(
          patientId: 'p-204',
          department: 'Duplicate Clinic',
          queueType: 'walk_in',
        ),
        throwsA(isA<StateError>()),
      );
    });
  });
}

import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/authz/authz_engine.dart';
import 'package:klonn/authz/authz_models.dart';
import 'package:klonn/data/app_repository.dart';
import 'package:klonn/domain/models.dart';

import 'test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppRepository repo;

  setUp(() async {
    repo = await resetAndSeed();
  });

  Future<LabSpecimen> request() => repo.createSpecimen(
        patientId: 'p-102',
        testCode: 'FBC',
        testName: 'Full blood count',
        specimenType: 'Whole blood',
        container: 'EDTA',
        priority: 'urgent',
        actor: 'u-nurse-a',
      );

  test('validates requests before a specimen exists', () async {
    expect(
      () => repo.createSpecimen(
        patientId: 'p-missing',
        testCode: 'FBC',
        testName: 'Full blood count',
        specimenType: 'Whole blood',
        actor: 'u-nurse-a',
      ),
      throwsStateError,
    );
    expect(
      () => repo.createSpecimen(
        patientId: 'p-102',
        testCode: '',
        testName: 'Full blood count',
        specimenType: 'Whole blood',
        actor: 'u-nurse-a',
      ),
      throwsStateError,
    );
    expect(await repo.allSpecimens(), isEmpty);
  });

  test('advances only through documented transitions with durable accessions',
      () async {
    final s = await request();
    expect(s.status, 'requested');
    expect(s.accessionNumber, isNull);
    expect(
      () => repo.accessionSpecimen(s.id, actor: 'u-lab-a'),
      throwsStateError,
    );

    await repo.collectSpecimen(s.id, actor: 'u-nurse-a');
    final first = await repo.accessionSpecimen(s.id, actor: 'u-lab-a');
    final second = await repo.nextAccessionNumber();
    expect(first, matches(RegExp(r'^ACC-\d{4}-\d{6}$')));
    expect(second, isNot(first));

    await repo.receiveSpecimen(s.id, actor: 'u-lab-a', note: 'Received intact');
    final current = (await repo.specimen(s.id))!;
    expect(current.status, 'in_lab');
    expect(current.receivedAt, isNotNull);
    expect((await repo.specimenEvents(s.id)).length, 4);

    await repo.createResult(
      patientId: 'p-102',
      testCode: 'FBC',
      testName: 'Full blood count',
      value: '7.2',
      unit: 'g/dL',
      flag: 'normal',
    );
    final results = await repo.resultsFor('p-102');
    await repo.markSpecimenResulted(
      s.id, resultId: results.first.id, actor: 'u-lab-a');

    final resulted = (await repo.specimen(s.id))!;
    expect(resulted.status, 'resulted');
    expect(resulted.resultId, results.first.id);
    expect(resulted.isTerminal, isTrue);
    final linked = await repo.resultsForSpecimen(s.id);
    expect(linked.length, 1);
    expect(linked.first.id, results.first.id);

    expect(
      () => repo.rejectSpecimen(
        s.id, reason: 'Too late', actor: 'u-lab-a'),
      throwsStateError,
    );
    expect(
      () => repo.collectSpecimen(s.id, actor: 'u-nurse-a'),
      throwsStateError,
    );
  });

  test('rejection is terminal, attributed and audited', () async {
    final s = await request();
    expect(
      () => repo.rejectSpecimen(s.id, reason: '', actor: 'u-lab-a'),
      throwsStateError,
    );
    await repo.collectSpecimen(s.id, actor: 'u-nurse-a');
    await repo.rejectSpecimen(
      s.id, reason: 'Clotted sample', actor: 'u-lab-a');

    final rejected = (await repo.specimen(s.id))!;
    expect(rejected.isRejected, isTrue);
    expect(rejected.rejectionReason, 'Clotted sample');
    expect(rejected.accessionNumber, isNull);
    expect(
      () => repo.accessionSpecimen(s.id, actor: 'u-lab-a'),
      throwsStateError,
    );

    final events = await repo.specimenEvents(s.id);
    expect(events.first.toStatus, 'rejected');
    expect(events.first.actor, 'u-lab-a');
    final audit = await repo.auditEntries(patientId: 'p-102', limit: 200);
    for (final action in const [
      'specimen_requested', 'specimen_collected', 'specimen_rejected',
    ]) {
      expect(audit.any((e) => e.action == action), isTrue,
          reason: 'Missing audit event $action');
    }
    final timeline = await repo.clinicalTimeline('p-102');
    expect(timeline.any((e) => e.kind == 'specimen'), isTrue);
    expect(timeline.any((e) => e.title == 'Full blood count · rejected'), isTrue);
  });

  test('worklist joins patient and order labels without inventing data', () async {
    await request();
    final views = await repo.specimenViews(activeOnly: true);
    expect(views.length, 1);
    expect(views.first.patientName, isNotEmpty);
    expect(views.first.mrn, isNotEmpty);
    expect(views.first.specimen.priority, 'urgent');
    expect((await repo.specimensFor('p-102')).length, 1);
    expect((await repo.specimensFor('p-204')), isEmpty);
  });

  test('specimen writes are patient and role scoped', () {
    final engine = AuthzEngine.sample();
    final ctx = AuthzContext(purposeOfUse: 'treatment');
    expect(
      engine.evaluate(userId: 'u-lab-a', action: 'writeSpecimen',
          patientId: 'p-102', ctx: ctx).allowed,
      isTrue,
    );
    expect(
      engine.evaluate(userId: 'u-nurse-a', action: 'writeSpecimen',
          patientId: 'p-102', ctx: ctx).allowed,
      isTrue,
    );
    expect(
      engine.evaluate(userId: 'u-billing', action: 'writeSpecimen',
          patientId: 'p-102', ctx: ctx).allowed,
      isFalse,
    );
    expect(
      engine.evaluate(userId: 'u-lab-a', action: 'writeSpecimen',
          patientId: 'p-204', ctx: ctx).allowed,
      isFalse,
    );
  });
}

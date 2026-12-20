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

  Future<MedicationOrder> order() => repo.createMedicationOrder(
        patientId: 'p-102', drugName: 'Amoxicillin', strength: '500mg',
        dose: '500mg', route: 'oral', frequency: '8 hourly',
        durationDays: 7, indication: 'Chest infection', priority: 'urgent',
        actor: 'u-doc-a',
      );

  test('validates structured orders before they exist', () async {
    expect(
      () => repo.createMedicationOrder(
        patientId: 'p-missing', drugName: 'X', dose: '1', route: 'oral',
        actor: 'u-doc-a',
      ),
      throwsStateError,
    );
    expect(
      () => repo.createMedicationOrder(
        patientId: 'p-102', drugName: '', dose: '1', route: 'oral',
        actor: 'u-doc-a',
      ),
      throwsStateError,
    );
    expect(await repo.medicationOrderViews(), isEmpty);
  });

  test('advances only through documented transitions with append-only history',
      () async {
    final o = await order();
    expect(o.status, 'pending');
    expect(o.sig, '500mg · oral · 8 hourly');
    expect(
      () => repo.activateMedicationOrder(o.id, actor: 'u-doc-a'),
      throwsStateError,
    );

    await repo.verifyMedicationOrder(o.id, actor: 'u-nurse-a');
    await repo.activateMedicationOrder(o.id, actor: 'u-nurse-a');
    final active = (await repo.medicationOrder(o.id))!;
    expect(active.status, 'active');
    expect(active.verifiedBy, 'u-nurse-a');
    expect(active.verifiedAt, isNotNull);
    expect((await repo.medicationOrderEvents(o.id)).length, 3);

    await repo.completeMedicationOrder(o.id, actor: 'u-doc-a');
    final done = (await repo.medicationOrder(o.id))!;
    expect(done.isTerminal, isTrue);
    expect(
      () => repo.discontinueMedicationOrder(
        o.id, reason: 'Too late', actor: 'u-doc-a'),
      throwsStateError,
    );
  });

  test('discontinuation and cancellation require a reason and are terminal',
      () async {
    final o = await order();
    expect(
      () => repo.discontinueMedicationOrder(o.id, reason: '', actor: 'u-doc-a'),
      throwsStateError,
    );
    await repo.verifyMedicationOrder(o.id, actor: 'u-nurse-a');
    await repo.discontinueMedicationOrder(
      o.id, reason: 'Adverse rash', actor: 'u-doc-a');
    final stopped = (await repo.medicationOrder(o.id))!;
    expect(stopped.status, 'discontinued');
    expect(stopped.discontinueReason, 'Adverse rash');
    expect(stopped.discontinuedAt, isNotNull);
    expect(
      () => repo.activateMedicationOrder(o.id, actor: 'u-doc-a'),
      throwsStateError,
    );

    final o2 = await order();
    await repo.cancelMedicationOrder(
      o2.id, reason: 'Ordered in error', actor: 'u-doc-a');
    expect((await repo.medicationOrder(o2.id))!.status, 'cancelled');
  });

  test('order sets and items can be defined and reused', () async {
    expect(
      () => repo.createOrderSet(code: '', name: 'X', actor: 'u-doc-a'),
      throwsStateError,
    );
    final set = await repo.createOrderSet(
      code: 'CAP-1', name: 'Community-acquired pneumonia',
      category: 'respiratory', actor: 'u-doc-a',
    );
    expect(
      () => repo.createOrderSet(code: 'CAP-1', name: 'Dup', actor: 'u-doc-a'),
      throwsStateError,
    );
    await repo.addOrderSetItem(
      orderSetId: set.id, drugName: 'Amoxicillin', dose: '500mg',
      route: 'oral', frequency: '8 hourly', durationDays: 7,
    );
    await repo.addOrderSetItem(
      orderSetId: set.id, drugName: 'Azithromycin', dose: '500mg',
      route: 'oral', frequency: 'daily', durationDays: 3,
    );
    final items = await repo.orderSetItems(set.id);
    expect(items, hasLength(2));
    expect(items.map((i) => i.sequence), containsAll([0, 1]));
    expect((await repo.orderSets(activeOnly: true)).length, 1);
  });

  test('interaction check is advisory and symmetric', () async {
    await repo.addInteractionRule(
      drugA: 'Warfarin', drugB: 'Aspirin', severity: 'severe',
      description: 'Increased bleeding risk',
      recommendation: 'Review INR and consider alternative',
    );
    final hits = await repo.checkInteractions(['warfarin', 'Aspirin', 'Paracetamol']);
    expect(hits, hasLength(1));
    expect(hits.first.severity, 'severe');
    expect(await repo.checkInteractions(['Warfarin']), isEmpty);
    expect((await repo.interactionRules()).length, 1);
  });

  test('order activity is audited and appears on the chart timeline', () async {
    final o = await order();
    await repo.verifyMedicationOrder(o.id, actor: 'u-nurse-a');
    await repo.activateMedicationOrder(o.id, actor: 'u-nurse-a');
    final audit = await repo.auditEntries(patientId: 'p-102', limit: 200);
    for (final action in const [
      'medication_order_placed', 'medication_order_verified',
      'medication_order_activated',
    ]) {
      expect(audit.any((e) => e.action == action), isTrue,
          reason: 'Missing audit event $action');
    }
    final timeline = await repo.clinicalTimeline('p-102');
    expect(timeline.any((e) => e.kind == 'order' &&
        e.title.contains('Amoxicillin')), isTrue);
  });

  test('order views join patient labels', () async {
    await order();
    final views = await repo.medicationOrderViews(patientId: 'p-102');
    expect(views, hasLength(1));
    expect(views.first.patientName, isNotEmpty);
    expect(views.first.mrn, isNotEmpty);
    expect((await repo.medicationOrderViews(patientId: 'p-204')), isEmpty);
  });

  test('order writes are patient and role scoped', () {
    final engine = AuthzEngine.sample();
    final ctx = AuthzContext(purposeOfUse: 'treatment');
    expect(
      engine.evaluate(userId: 'u-doc-a', action: 'writeOrder',
          patientId: 'p-102', ctx: ctx).allowed,
      isTrue,
    );
    expect(
      engine.evaluate(userId: 'u-nurse-a', action: 'writeOrder',
          patientId: 'p-102', ctx: ctx).allowed,
      isTrue,
    );
    expect(
      engine.evaluate(userId: 'u-lab-a', action: 'writeOrder',
          patientId: 'p-102', ctx: ctx).allowed,
      isFalse,
    );
    expect(
      engine.evaluate(userId: 'u-doc-a', action: 'writeOrder',
          patientId: 'p-204', ctx: ctx).allowed,
      isFalse,
    );
  });
}

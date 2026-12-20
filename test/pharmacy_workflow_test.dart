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

  Future<FormularyItem> drug({String code = 'AMOX-500', bool controlled = false}) =>
      repo.addFormularyItem(
        code: code,
        name: controlled ? 'Morphine' : 'Amoxicillin',
        strength: controlled ? '10mg' : '500mg',
        form: 'tablet',
        controlled: controlled,
        actor: 'u-pharm-a',
      );

  Future<String> futureExpiry() async {
    final d = DateTime.now().add(const Duration(days: 365));
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  test('validates formulary and stock intake', () async {
    expect(
      () => repo.addFormularyItem(code: '', name: 'X', actor: 'u-pharm-a'),
      throwsStateError,
    );
    final d = await drug();
    expect(
      () => repo.addFormularyItem(code: 'AMOX-500', name: 'Dup', actor: 'u-pharm-a'),
      throwsStateError,
    );
    expect(
      () => repo.receiveStock(
        formularyId: d.id, batchNumber: 'B1', expiryDate: 'not-a-date',
        quantity: 5, actor: 'u-pharm-a',
      ),
      throwsStateError,
    );
    final validExpiry = await futureExpiry();
    expect(
      () => repo.receiveStock(
        formularyId: 'missing', batchNumber: 'B1',
        expiryDate: validExpiry, quantity: 5, actor: 'u-pharm-a',
      ),
      throwsStateError,
    );
    expect(await repo.stockViews(), isEmpty);
  });

  test('FEFO dispensing deducts the earliest-expiry batch atomically', () async {
    final d = await drug();
    final expiry = await futureExpiry();
    final later = DateTime.now().add(const Duration(days: 500));
    final laterExpiry = '${later.year}-${later.month.toString().padLeft(2, '0')}-${later.day.toString().padLeft(2, '0')}';
    await repo.receiveStock(
      formularyId: d.id, batchNumber: 'LATE', expiryDate: laterExpiry,
      quantity: 10, actor: 'u-pharm-a', supplier: 'Supplier A',
    );
    final early = await repo.receiveStock(
      formularyId: d.id, batchNumber: 'EARLY', expiryDate: expiry,
      quantity: 4, actor: 'u-pharm-a', supplier: 'Supplier B',
    );

    final dispensed = await repo.dispense(
      patientId: 'p-102', formularyId: d.id, quantity: 3,
      prescriber: 'u-doc-a', actor: 'u-pharm-a',
    );
    expect(dispensed.stockBatchId, early.id);
    expect(dispensed.status, 'dispensed');

    final updated = (await repo.stockViews())
        .firstWhere((s) => s.batch.id == early.id).batch;
    expect(updated.quantityOnHand, 1);
    expect(updated.version, 2);

    final events = await repo.stockEvents(early.id);
    expect(events.length, 2);
    expect(events.first.eventType, 'dispensed');
    expect(events.first.quantityBefore, 4);
    expect(events.first.quantityAfter, 1);
    expect(events.first.quantityDelta, -3);

    final audit = await repo.auditEntries(patientId: 'p-102', limit: 200);
    expect(audit.any((e) => e.action == 'drug_dispensed'), isTrue);
  });

  test('insufficient stock and exhausted batches are rejected', () async {
    final d = await drug();
    final batch = await repo.receiveStock(
      formularyId: d.id, batchNumber: 'B1', expiryDate: await futureExpiry(),
      quantity: 2, actor: 'u-pharm-a',
    );
    expect(
      () => repo.dispense(
        patientId: 'p-102', formularyId: d.id, quantity: 5,
        actor: 'u-pharm-a',
      ),
      throwsStateError,
    );
    await repo.dispense(
      patientId: 'p-102', formularyId: d.id, quantity: 2,
      actor: 'u-pharm-a',
    );
    final exhausted = (await repo.stockViews())
        .firstWhere((s) => s.batch.id == batch.id).batch;
    expect(exhausted.status, 'exhausted');
    expect(
      () => repo.dispense(
        patientId: 'p-102', formularyId: d.id, quantity: 1,
        actor: 'u-pharm-a',
      ),
      throwsStateError,
    );
  });

  test('controlled drugs require a witness and write to the register', () async {
    final d = await drug(code: 'MOR-10', controlled: true);
    await repo.receiveStock(
      formularyId: d.id, batchNumber: 'CD-1', expiryDate: await futureExpiry(),
      quantity: 5, actor: 'u-pharm-a',
    );
    expect(
      () => repo.dispense(
        patientId: 'p-102', formularyId: d.id, quantity: 1,
        prescriber: 'u-doc-a', actor: 'u-pharm-a',
      ),
      throwsStateError,
    );
    await repo.dispense(
      patientId: 'p-102', formularyId: d.id, quantity: 1,
      prescriber: 'u-doc-a', witness: 'u-nurse-a', actor: 'u-pharm-a',
    );
    final register = await repo.controlledDrugRegister();
    expect(register, hasLength(1));
    expect(register.first.witness, 'u-nurse-a');
    expect(register.first.prescriber, 'u-doc-a');
    expect(register.first.formularyId, d.id);
  });

  test('quarantine and adjustment are attributed and append-only', () async {
    final d = await drug();
    final batch = await repo.receiveStock(
      formularyId: d.id, batchNumber: 'B1', expiryDate: await futureExpiry(),
      quantity: 10, actor: 'u-pharm-a',
    );
    expect(
      () => repo.quarantineStock(batch.id, reason: '', actor: 'u-pharm-a'),
      throwsStateError,
    );
    await repo.quarantineStock(
      batch.id, reason: 'Damaged packaging', actor: 'u-pharm-a',
    );
    expect(
      () => repo.dispense(
        patientId: 'p-102', formularyId: d.id, quantity: 1,
        stockBatchId: batch.id, actor: 'u-pharm-a',
      ),
      throwsStateError,
    );
    expect(
      () => repo.quarantineStock(batch.id, reason: 'Again', actor: 'u-pharm-a'),
      throwsStateError,
    );
    await repo.adjustStock(
      batch.id, delta: -2, reason: 'Count correction', actor: 'u-pharm-a',
    );
    final events = await repo.stockEvents(batch.id);
    expect(events.map((e) => e.eventType), containsAll(['received', 'quarantined', 'adjusted']));
    final adjusted = events.firstWhere((e) => e.eventType == 'adjusted');
    expect(adjusted.quantityBefore, 10);
    expect(adjusted.quantityAfter, 8);

    final allAudit = await repo.auditEntries(patientId: '', limit: 400);
    expect(allAudit.any((e) => e.action == 'stock_quarantined'), isTrue);
    expect(allAudit.any((e) => e.action == 'stock_adjusted'), isTrue);
  });

  test('dispense views join drug and patient labels', () async {
    final d = await drug();
    await repo.receiveStock(
      formularyId: d.id, batchNumber: 'B1', expiryDate: await futureExpiry(),
      quantity: 5, actor: 'u-pharm-a',
    );
    await repo.dispense(
      patientId: 'p-102', formularyId: d.id, quantity: 1,
      actor: 'u-pharm-a',
    );
    final views = await repo.dispensationViews(patientId: 'p-102');
    expect(views, hasLength(1));
    expect(views.first.drugName, 'Amoxicillin');
    expect(views.first.patientName, isNotEmpty);
    expect(views.first.mrn, isNotEmpty);
    expect((await repo.dispensationViews(patientId: 'p-204')), isEmpty);
  });

  test('pharmacy writes are patient and role scoped', () {
    final base = AuthzEngine.sample();
    final ctx = AuthzContext(purposeOfUse: 'treatment');
    // A pharmacist on the care team may write; physician and nurse may too.
    final users = Map<String, AuthzUser>.from(base.users)
      ..['u-pharm-a'] = const AuthzUser(
        id: 'u-pharm-a', roleTemplate: 'pharmacist', facility: 'fac-a',
        org: 'org-1', careTeam: ['p-102'],
      );
    final engine = AuthzEngine(users: users, patients: base.patients);
    expect(
      engine.evaluate(userId: 'u-pharm-a', action: 'writePharmacy',
          patientId: 'p-102', ctx: ctx).allowed,
      isTrue,
    );
    expect(
      engine.evaluate(userId: 'u-doc-a', action: 'writePharmacy',
          patientId: 'p-102', ctx: ctx).allowed,
      isTrue,
    );
    expect(
      engine.evaluate(userId: 'u-nurse-a', action: 'writePharmacy',
          patientId: 'p-102', ctx: ctx).allowed,
      isTrue,
    );
    // Lab scientists and billers are denied by default.
    expect(
      engine.evaluate(userId: 'u-lab-a', action: 'writePharmacy',
          patientId: 'p-102', ctx: ctx).allowed,
      isFalse,
    );
    expect(
      engine.evaluate(userId: 'u-billing', action: 'writePharmacy',
          patientId: 'p-102', ctx: ctx).allowed,
      isFalse,
    );
    // Off care team is denied even for a pharmacist.
    expect(
      engine.evaluate(userId: 'u-pharm-a', action: 'writePharmacy',
          patientId: 'p-204', ctx: ctx).allowed,
      isFalse,
    );
  });
}

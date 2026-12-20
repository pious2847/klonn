import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/data/app_database.dart';
import 'test_db_helper.dart';

void main() {
  test('billing: seeded claims join patients and carry NHIA fields', () async {
    final repo = await resetAndSeed();

    final rows = await repo.claimViews();
    expect(rows.length, 5);
    final c1 = rows.firstWhere((c) => c.id == 'c-1');
    expect(c1.patientName, 'Kwame Mensah');
    expect(c1.claimNumber, 'CLM-2026-0412');
    expect(c1.scheme, 'NHIA');
    expect(c1.billType, 'insurance');
    expect(c1.payerMemberId, 'NHIS-0088-4412');
    expect(c1.currency, 'GHS');
    expect(c1.itemCount, 2);

    final full = await repo.claim('c-1');
    expect(full!.providerCode, 'GHS-NHIA-0421');
    expect(full.diagnosisCodes, 'E11.9');
    expect(full.serviceCodes, 'A01;A03');

    final unbilled = await repo.charges(status: 'captured');
    expect(unbilled.length, 3);
    expect(unbilled.every((c) => c.status == 'captured'), isTrue);

    await AppDatabase().close();
  });

  test('billing: charge capture computes amount and rejects invalid prices',
      () async {
    final repo = await resetAndSeed();

    final charge = await repo.createCharge(
      patientId: 'p-118',
      serviceCode: 'C09',
      serviceName: 'Dressing',
      category: 'service',
      quantity: 3,
      unitPrice: 25.5,
    );
    expect(charge.amount, 76.5);
    expect(charge.status, 'captured');
    expect(charge.claimId, isNull);

    final lines = await repo.charges(patientId: 'p-118', status: 'captured');
    expect(lines.length, 2);

    expect(
      () => repo.createCharge(
        patientId: 'p-118',
        serviceCode: 'BAD',
        serviceName: 'Invalid',
        category: 'service',
        quantity: 0,
        unitPrice: 10,
      ),
      throwsA(isA<Exception>()),
    );

    await AppDatabase().close();
  });

  test('billing: grouping charges creates a claim from line totals only',
      () async {
    final repo = await resetAndSeed();

    final ch1 = await repo.createCharge(
      patientId: 'p-355', serviceCode: 'A01', serviceName: 'Consultation',
      category: 'consultation', quantity: 1, unitPrice: 80,
    );
    final ch2 = await repo.createCharge(
      patientId: 'p-355', serviceCode: 'B04', serviceName: 'Urinalysis',
      category: 'lab', quantity: 2, unitPrice: 15,
    );

    final claimId = await repo.createClaimFromCharges(
      patientId: 'p-355',
      scheme: 'NHIA',
      chargeIds: [ch1.id, ch2.id],
      payerMemberId: 'NHIS-0199-0001',
      diagnosisCodes: 'N39.0',
    );
    final claim = await repo.claim(claimId);
    expect(claim!.status, 'draft');
    expect(claim.amount, 110.0);
    expect(claim.billType, 'insurance');
    expect(claim.payerMemberId, 'NHIS-0199-0001');
    expect(claim.diagnosisCodes, 'N39.0');

    final billed = await repo.charges(claimId: claimId);
    expect(billed.length, 2);
    expect(billed.every((c) => c.status == 'billed'), isTrue);

    final views = await repo.claimViews();
    expect(views.firstWhere((c) => c.id == claimId).itemCount, 2);

    // A billed charge cannot be grouped again.
    expect(
      () => repo.createClaimFromCharges(
        patientId: 'p-355', scheme: 'NHIA', chargeIds: [ch1.id],
      ),
      throwsA(isA<Exception>()),
    );

    // Cross-patient grouping is rejected.
    final other = (await repo.charges(status: 'captured'))
        .firstWhere((c) => c.patientId != 'p-355');
    expect(
      () => repo.createClaimFromCharges(
        patientId: 'p-355', scheme: 'NHIA', chargeIds: [other.id],
      ),
      throwsA(isA<Exception>()),
    );

    await AppDatabase().close();
  });

  test('billing: claim workflow is validated and versioned', () async {
    final repo = await resetAndSeed();

    // draft -> submitted -> approved -> paid
    await repo.setClaimStatus('c-3', 'submitted');
    var claim = await repo.claim('c-3');
    expect(claim!.status, 'submitted');
    expect(claim.submittedAt, isNotNull);
    expect(claim.version, 2);

    await repo.setClaimStatus('c-3', 'approved', approvedAmount: 150.25);
    claim = await repo.claim('c-3');
    expect(claim!.status, 'approved');
    expect(claim.approvedAmount, 150.25);
    expect(claim.version, 3);

    await repo.setClaimStatus('c-3', 'paid');
    claim = await repo.claim('c-3');
    expect(claim!.status, 'paid');
    expect(claim.paidAt, isNotNull);
    expect(claim.version, 4);

    // Paid is terminal.
    expect(
      () => repo.setClaimStatus('c-3', 'draft'),
      throwsA(isA<Exception>()),
    );

    // Reject requires a reason; rejected can return to draft.
    await repo.setClaimStatus('c-2', 'submitted');
    expect(
      () => repo.setClaimStatus('c-2', 'rejected'),
      throwsA(isA<Exception>()),
    );
    await repo.setClaimStatus('c-2', 'rejected', reason: 'Missing NHIS number');
    claim = await repo.claim('c-2');
    expect(claim!.rejectionReason, 'Missing NHIS number');
    await repo.setClaimStatus('c-2', 'draft');
    expect((await repo.claim('c-2'))!.status, 'draft');

    await AppDatabase().close();
  });

  test('billing: totals, scheme mix and NHIA export payload', () async {
    final repo = await resetAndSeed();

    final totals = await repo.claimsTotals();
    expect(totals['billed'], 1856.25);
    expect(totals['outstanding'], 1856.25);

    final byScheme = await repo.claimsByScheme();
    expect(byScheme['NHIA'], 1010.5);
    expect(byScheme['Cash'], 155.75);
    expect(byScheme['Private'], 690.0);

    final batch = await repo.exportClaims(status: 'submitted');
    expect(batch['format'], 'klonn-nhia-claim-batch/1');
    expect(batch['currency'], 'GHS');
    expect(batch['claim_count'], 2);
    expect(batch['total_amount'], 690.5);
    final exported = batch['claims'] as List;
    expect(exported.length, 2);
    final first = exported.first as Map<String, dynamic>;
    expect(first.containsKey('member_id'), isTrue);
    expect(first['provider_code'], 'GHS-NHIA-0421');
    expect(first['line_items'], isA<List>());

    final one = await repo.exportClaims(claimId: 'c-1');
    expect(one['claim_count'], 1);
    expect((one['claims'] as List).first['claim_number'], 'CLM-2026-0412');

    await AppDatabase().close();
  });
}

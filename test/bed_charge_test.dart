import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/app_database.dart';
import 'package:klonn/data/app_repository.dart';
import 'package:klonn/data/bed_charge_repository.dart';
import 'package:klonn/data/finance_repository.dart';
import 'package:klonn/data/organisation_repository.dart';

import 'test_db_helper.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('captures one bed-day charge per occupied encounter, by cost centre',
      () async {
    await resetAndSeed();
    await OrganisationRepository().ensureSeed();
    await OrganisationRepository().backfillUnitScopes();
    final app = AppRepository();
    final repo = BedChargeRepository(auditRepo: app);
    const date = '2026-12-22';

    final before = await repo.summary('unit-fmw', serviceDate: date);
    expect(before.unitName, 'Female Medical Ward');
    expect(before.costCentreCode, 'CC-NUR');
    expect(before.costCentreId, 'cc-nursing');
    expect(before.rate, 120.0);
    expect(before.occupiedBeds, 5);
    expect(before.captured, 0);
    expect(before.pending, 5);
    expect(before.pendingAmount, 600.0);

    final first = await repo.captureBedDays(
      unitId: 'unit-fmw',
      actor: 'EMP-00190',
      serviceDate: date,
    );
    expect(first.captured, 5);
    expect(first.skipped, 0);
    expect(first.amount, 600.0);
    expect(first.costCentreCode, 'CC-NUR');
    expect(first.serviceDate, date);

    final db = await AppDatabase().database;
    final rows = await db.query(
      'charges',
      where: 'service_code = ? AND service_date = ?',
      whereArgs: ['BED-DAY', date],
    );
    expect(rows.length, 5);
    for (final row in rows) {
      expect(row['category'], 'bed');
      expect(row['unit_id'], 'unit-fmw');
      expect(row['cost_centre_id'], 'cc-nursing');
      expect(row['amount'], 120.0);
      expect(row['captured_by'], 'EMP-00190');
      expect(row['encounter_id'], isNotNull);
    }

    final after = await repo.summary('unit-fmw', serviceDate: date);
    expect(after.captured, 5);
    expect(after.pending, 0);
    expect(after.isComplete, isTrue);

    // A rerun for the same day is a strict no-op.
    final second = await repo.captureBedDays(
      unitId: 'unit-fmw',
      actor: 'EMP-00190',
      serviceDate: date,
    );
    expect(second.captured, 0);
    expect(second.skipped, 5);
    expect(second.amount, 0.0);
    expect((await db.query('charges', where: "service_code = 'BED-DAY'")).length,
        5);

    // A new service day generates a new set of bed-day charges.
    final nextDay = await repo.captureBedDays(
      unitId: 'unit-fmw',
      actor: 'EMP-00190',
      serviceDate: '2026-12-23',
    );
    expect(nextDay.captured, 5);
    expect((await db.query('charges', where: "service_code = 'BED-DAY'")).length,
        10);

    // The capture is recorded in the hash-chained audit log.
    final actions = (await app.auditEntries()).map((a) => a.action).toList();
    expect(actions, contains('bed_day_charges_captured'));
    final verification = await app.verifyAuditChain();
    expect(verification.valid, isTrue, reason: verification.detail);

    await AppDatabase().close();
  });

  test('captured bed days flow into the unposted ledger and post balanced',
      () async {
    await resetAndSeed();
    await OrganisationRepository().ensureSeed();
    await OrganisationRepository().backfillUnitScopes();
    final charges = BedChargeRepository();
    final finance = FinanceRepository();
    const date = '2026-12-22';

    // 3 seeded captured charges + 5 bed-day charges.
    final capture = await charges.captureBedDays(
      unitId: 'unit-fmw',
      actor: 'EMP-00190',
      serviceDate: date,
    );
    expect(capture.captured, 5);
    expect((await finance.unpostedCharges()).length, 8);

    final unpostedTotal = (await finance.unpostedCharges())
        .fold<double>(0, (sum, c) => sum + c.amount);
    expect(unpostedTotal, closeTo(320.0 + 600.0, 0.01));

    final posted = await finance.postCapturedCharges('u-billing');
    expect(posted, 8);
    expect(await finance.unpostedCharges(), isEmpty);
    final summary = await finance.dailySummary();
    expect(summary.postedAmount, closeTo(320.0 + 600.0, 0.01));
    expect(summary.postedEntries, 8);
    expect((await finance.journalEntries()).every((j) => j.isBalanced), isTrue);

    await AppDatabase().close();
  });

  test('rates follow unit type and capture is scoped to the requested ward',
      () async {
    await resetAndSeed();
    await OrganisationRepository().ensureSeed();
    await OrganisationRepository().backfillUnitScopes();
    final repo = BedChargeRepository();
    const date = '2026-12-22';

    expect((await repo.summary('unit-icu', serviceDate: date)).rate, 350.0);
    expect((await repo.summary('unit-fmw', serviceDate: date)).rate, 120.0);

    // Surgical beds belong to a different unit; capturing in Female Medical
    // Ward must not touch them.
    final result = await repo.captureBedDays(
      unitId: 'unit-fmw',
      actor: 'EMP-00190',
      serviceDate: date,
    );
    expect(result.captured, 5);
    final db = await AppDatabase().database;
    final surgical = await db.query(
      'charges',
      where: 'service_code = ? AND unit_id = ?',
      whereArgs: ['BED-DAY', 'unit-surg'],
    );
    expect(surgical, isEmpty);

    await AppDatabase().close();
  });
}

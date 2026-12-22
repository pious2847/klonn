import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/app_database.dart';
import 'package:klonn/data/supply_repository.dart';

import 'test_db_helper.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('seeds suppliers, cost centres and a requisition pipeline', () async {
    await resetAndSeed();
    final repo = SupplyRepository();
    await repo.ensureSeed();

    expect((await repo.suppliers()).length, 3);
    expect((await repo.costCentres()).length, 5);
    expect((await repo.requisitions()).length, 3);
    expect((await repo.purchaseOrders()).length, 1);
    expect((await repo.itemsFor('req-001')).length, 2);
  });

  test('requires a reason to reject and only submitted requests can be decided', () async {
    await resetAndSeed();
    final repo = SupplyRepository();
    await repo.ensureSeed();

    expect(
      await repo.decideRequisition(
          id: 'req-001', approve: false, actor: 'EMP-00210'),
      contains('reason'),
    );

    expect(
      await repo.decideRequisition(
          id: 'req-003', approve: true, actor: 'EMP-00210'),
      contains('submitted'),
    );

    expect(
      await repo.decideRequisition(
          id: 'req-001', approve: true, actor: 'EMP-00210'),
      isNull,
    );
  });

  test('approval leads to an issued order and a balanced posted receipt', () async {
    await resetAndSeed();
    final repo = SupplyRepository();
    await repo.ensureSeed();

    await repo.decideRequisition(
        id: 'req-001', approve: true, actor: 'EMP-00210');
    final poId = await repo.createPurchaseOrder(
      requisitionId: 'req-001',
      supplierId: 'sup-001',
      actor: 'EMP-00210',
    );

    final db = await AppDatabase().database;
    final order = (await db.query('purchase_orders',
        where: 'id = ?', whereArgs: [poId])).first;
    expect(order['status'], 'issued');

    expect(await repo.receiveOrder(poId, 'EMP-00190'), isNull);
    final received = (await db.query('purchase_orders',
        where: 'id = ?', whereArgs: [poId])).first;
    expect(received['status'], 'received');
    expect(received['grn_id'], isNotNull);

    final journals = await repo.journalEntries();
    expect(journals.length, 1);
    expect(journals.first.status, 'posted');

    final lines = await db.query('journal_entry_lines',
        where: 'journal_entry_id = ?', whereArgs: [journals.first.id]);
    final debit = lines.fold<double>(
        0, (sum, l) => sum + (l['debit'] as num?)!.toDouble());
    final credit = lines.fold<double>(
        0, (sum, l) => sum + (l['credit'] as num?)!.toDouble());
    expect(debit, closeTo(credit, 0.01));
    expect(debit, closeTo(840.0, 0.01));
  });
}

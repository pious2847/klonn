import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/app_database.dart';
import 'package:klonn/data/finance_repository.dart';
import 'package:klonn/design/components.dart';
import 'package:klonn/features/finance/finance_ledger_screen.dart';

import 'test_db_helper.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () async => await Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test(
    'posting captured charges creates balanced, attributed journal entries',
    () async {
      await resetAndSeed();
      final repo = FinanceRepository();

      final posted = await repo.postCapturedCharges('EMP-00190');
      expect(posted, 3);

      final journals = await repo.journalEntries();
      expect(journals.length, 3);
      for (final entry in journals) {
        expect(entry.status, 'posted');
        expect(entry.createdBy, 'EMP-00190');
        expect(entry.isBalanced, isTrue);
        expect(entry.debitTotal, closeTo(entry.creditTotal, 0.01));
        expect(entry.debitTotal, greaterThan(0));
      }
      final total = journals.fold<double>(
        0,
        (sum, entry) => sum + entry.debitTotal,
      );
      // ch-3 bed 120 + ch-4 consultation 80 + ch-5 imaging 120.
      expect(total, closeTo(320.0, 0.01));

      final summary = await repo.dailySummary();
      expect(summary.postedAmount, closeTo(320.0, 0.01));
      expect(summary.postedEntries, 3);
      expect(summary.capturedCharges, 0);

      await AppDatabase().close();
    },
  );

  test(
    'a single charge carries its category mapping and re-posting is a no-op',
    () async {
      await resetAndSeed();
      final repo = FinanceRepository();

      final first = await repo.postCharge('ch-3', 'EMP-00190');
      expect(first, isNotNull);
      expect(await repo.isPosted('ch-3'), isTrue);

      final second = await repo.postCharge('ch-3', 'EMP-00190');
      expect(second, isNull);
      expect((await repo.journalEntries()).length, 1);

      final lines = await repo.journalLines(first!);
      expect(lines.length, 2);
      final debitLine = lines.firstWhere((l) => (l['debit'] as num) > 0);
      final creditLine = lines.firstWhere((l) => (l['credit'] as num) > 0);
      // bed -> Dr 5000 Operating Expenses, Cr 1500 Stores Inventory.
      expect(debitLine['account_code'], '5000');
      expect(creditLine['account_code'], '1500');

      expect(await repo.postCapturedCharges('EMP-00190'), 2);
      expect(await repo.postCapturedCharges('EMP-00190'), 0);
      expect((await repo.journalEntries()).length, 3);

      await AppDatabase().close();
    },
  );

  test(
    'claim reconciliation computes variance and never rewrites approvals',
    () async {
      final app = await resetAndSeed();
      final repo = FinanceRepository();

      await app.setClaimStatus('c-1', 'approved', approvedAmount: 100.0);
      await app.setClaimStatus('c-2', 'submitted');
      await app.setClaimStatus(
        'c-2',
        'rejected',
        reason: 'Missing NHIS number',
      );

      final rows = await repo.claimReconciliation();
      expect(rows.length, 5);

      final c1 = rows.firstWhere((r) => r.claimId == 'c-1');
      // ch-1 80 + ch-2 45 = 125 captured against 100 approved.
      expect(c1.capturedAmount, closeTo(125.0, 0.01));
      expect(c1.chargeCount, 2);
      expect(c1.approvedAmount, closeTo(100.0, 0.01));
      expect(c1.variance, closeTo(25.0, 0.01));

      final c2 = rows.firstWhere((r) => r.claimId == 'c-2');
      expect(c2.isRejected, isTrue);
      expect(c2.rejectionReason, 'Missing NHIS number');

      // An unapproved claim has no variance yet.
      final c3 = rows.firstWhere((r) => r.claimId == 'c-3');
      expect(c3.variance, isNull);

      final before = (await app.claim('c-1'))!.approvedAmount;
      await repo.postCapturedCharges('EMP-00190');
      final after = (await app.claim('c-1'))!.approvedAmount;
      expect(after, before);
      expect(after, closeTo(100.0, 0.01));

      await AppDatabase().close();
    },
  );

  testWidgets('denied permission blocks the posting action', (tester) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.runAsync(resetAndSeed);
    final repo = FinanceRepository();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FinanceLedgerScreen(repo: repo, can: (_) => false),
          ),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('Finance ledger'), findsOneWidget);
    expect(find.text('Read only'), findsOneWidget);
    expect(
      find.widgetWithText(KButton, 'Post captured charges'),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(KButton, 'Post captured charges'));
    await _settle(tester);

    final journals = await tester.runAsync(() => repo.journalEntries());
    final unposted = await tester.runAsync(() => repo.unpostedCharges());
    expect(journals, isEmpty);
    expect(unposted?.length, 3);
  });

  testWidgets('allowed permission posts charges from the screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.runAsync(resetAndSeed);
    final repo = FinanceRepository();
    final actions = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FinanceLedgerScreen(
              repo: repo,
              can: (action) {
                actions.add(action);
                return true;
              },
            ),
          ),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('Can post'), findsOneWidget);
    expect(actions, contains(FinanceRepository.postJournalAction));

    await tester.tap(find.widgetWithText(KButton, 'Post captured charges'));
    await _settle(tester);

    final journals = await tester.runAsync(() => repo.journalEntries());
    final unposted = await tester.runAsync(() => repo.unpostedCharges());
    expect(journals?.length, 3);
    expect(journals!.every((j) => j.isBalanced), isTrue);
    expect(unposted, isEmpty);
    expect(find.text('GH₵ 320.00'), findsWidgets);
  });
}

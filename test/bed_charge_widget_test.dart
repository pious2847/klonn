import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/bed_charge_repository.dart';
import 'package:klonn/data/finance_repository.dart';
import 'package:klonn/data/organisation_repository.dart';
import 'package:klonn/design/components.dart';
import 'package:klonn/features/finance/finance_ledger_screen.dart';
import 'package:klonn/features/ward/ward_board_screen.dart';
import 'package:klonn/state/app_state.dart';

import 'test_db_helper.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () async => await Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await tester.pump();
  }
}

Future<void> _seed(WidgetTester tester) async {
  await tester.runAsync(() async {
    await resetAndSeed();
    await OrganisationRepository().ensureSeed();
    await OrganisationRepository().backfillUnitScopes();
  });
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets('finance role captures bed-day charges from the ledger', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await _seed(tester);
    final toasts = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FinanceLedgerScreen(
              unitId: 'unit-fmw',
              can: (_) => true,
              onToast: toasts.add,
            ),
          ),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('Automatic bed-day capture'), findsOneWidget);
    expect(find.text('5 pending'), findsOneWidget);
    expect(
      find.widgetWithText(KButton, 'Capture bed-day charges'),
      findsOneWidget,
    );

    await tester.tap(
      find.widgetWithText(KButton, 'Capture bed-day charges'),
    );
    await _settle(tester);

    expect(
      toasts.any((t) =>
          t.contains('5 bed-day charge(s) captured') && t.contains('CC-NUR')),
      isTrue,
    );
    expect(find.text('5 captured'), findsOneWidget);
    final summary = await tester.runAsync(
      () => BedChargeRepository().summary('unit-fmw'),
    );
    expect(summary?.captured, 5);
    expect(summary?.pending, 0);
    final unposted = await tester.runAsync(
      () => FinanceRepository().unpostedCharges(),
    );
    expect(unposted?.length, 8); // 3 seeded + 5 bed-day charges
  });

  testWidgets('read-only role cannot capture bed-day charges', (tester) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await _seed(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FinanceLedgerScreen(
              unitId: 'unit-fmw',
              can: (_) => false,
            ),
          ),
        ),
      ),
    );
    await _settle(tester);

    expect(
      find.text('Bed-day capture is a finance act; your role cannot create '
          'billable charges.'),
      findsOneWidget,
    );
    final btn = tester.widget<KButton>(
      find.widgetWithText(KButton, 'Capture bed-day charges'),
    );
    expect(btn.onTap, isNull);
    final summary = await tester.runAsync(
      () => BedChargeRepository().summary('unit-fmw'),
    );
    expect(summary?.captured, 0);
  });

  testWidgets('ward board reflects bed-day capture status', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    SharedPreferences.setMockInitialValues({});
    await _seed(tester);
    final state = AppState();
    await state.load();

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: WardBoardScreen(
                app: state,
                repo: state.repo,
                onToast: (_) {},
                onOpenChart: (_) {},
                onOpenAdt: () {},
                onOpenRoster: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);

    expect(find.textContaining('Bed-day capture'), findsOneWidget);
    expect(find.text('5 pending'), findsOneWidget);
    expect(find.textContaining('CC-NUR'), findsWidgets);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/features/lims/specimen_screen.dart';

import 'test_db_helper.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () async => await Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets('advances a specimen and shows its chain of custody',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final repo = (await tester.runAsync(resetAndSeed))!;
    final specimen = (await tester.runAsync(
      () => repo.createSpecimen(
        patientId: 'p-102',
        testCode: 'FBC',
        testName: 'Full blood count',
        specimenType: 'Whole blood',
        actor: 'u-nurse-a',
      ),
    ))!;
    final toasts = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: SpecimenScreen(
              repo: repo,
              onToast: toasts.add,
              onOpenChart: (_) {},
              actorId: 'u-nurse-a',
              canWrite: (_) => true,
            ),
          ),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('Laboratory specimens'), findsOneWidget);
    expect(find.text('Full blood count'), findsOneWidget);
    expect(find.text('OPEN SPECIMENS'), findsOneWidget);

    await tester.ensureVisible(find.text('Advance').first);
    await tester.pump();
    await tester.tap(find.text('Advance').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Collect').last);
    await _settle(tester);

    expect(toasts, contains('Specimen collected'));
    final current = (await tester.runAsync(
      () => repo.specimen(specimen.id),
    ))!;
    expect(current.status, 'collected');
    expect(current.collectedBy, 'u-nurse-a');

    // Selecting the row opens the chain-of-custody tab.
    await tester.tap(find.text('Full blood count').first);
    await _settle(tester);
    expect(find.text('Chain of custody'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('specimen-events-table')),
        findsOneWidget);
  });
}

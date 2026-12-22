import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/features/nursing/nursing_screen.dart';

import 'test_db_helper.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(
      () async => await Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();
  }
}

TextField _fieldWithLabel(WidgetTester tester, String label) {
  return tester.widget<TextField>(
    find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == label,
    ),
  );
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets('records a risk assessment and fluid entry from the UI', (tester) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final repo = (await tester.runAsync(resetAndSeed))!;
    final toasts = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: NursingScreen(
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

    expect(find.text('Nursing'), findsOneWidget);
    expect(find.text('Risk assessment'), findsOneWidget);

    // Record a high-risk falls assessment for the first patient.
    await tester.tap(find.text('Risk assessment'));
    await _settle(tester);
    expect(find.text('Record risk assessment'), findsOneWidget);
    _fieldWithLabel(tester, 'Score').controller!.text = '30';
    _fieldWithLabel(tester, 'Findings').controller!.text = 'Unsteady gait';
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Record'),
    ));
    await _settle(tester);
    expect(toasts, contains('Risk assessment recorded'));

    // Record a fluid intake entry.
    await tester.tap(find.text('Fluid entry'));
    await _settle(tester);
    expect(find.text('Record fluid balance'), findsOneWidget);
    _fieldWithLabel(tester, 'Intake (ml)').controller!.text = '500';
    _fieldWithLabel(tester, 'Output (ml)').controller!.text = '200';
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Record'),
    ));
    await _settle(tester);
    expect(toasts, contains('Fluid entry recorded'));

    // The saved assessment and derived net fluid exist for the patient chosen
    // in the dialog (the first in the worklist).
    final views = await tester.runAsync(() => repo.nursingViews());
    expect(views!.any((v) => v.highRisks >= 1), isTrue);
    expect(views.any((v) => v.netFluid == 300), isTrue);
  });
}

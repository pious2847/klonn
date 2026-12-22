import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/features/procurement/procurement_screen.dart';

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

  testWidgets('approval authority is derived from the acting employee', (tester) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.runAsync(resetAndSeed);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: ProcurementScreen()),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('Procurement'), findsOneWidget);
    expect(find.text('Can approve'), findsOneWidget);
    expect(find.text('IV fluids restock'), findsAtLeastNWidgets(1));

    // A staff nurse cannot approve, even though they can see the worklist.
    await tester.tap(find.byType(DropdownButton<String>).first);
    await _settle(tester);
    await tester.tap(find.text('EMP-00131').last);
    await _settle(tester);
    expect(find.text('Read only'), findsOneWidget);
  });
}

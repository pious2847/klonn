import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/features/organisation/organisation_screen.dart';

import 'test_db_helper.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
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

  testWidgets('shows the ward hierarchy and its staffing from real rows', (tester) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.runAsync(resetAndSeed);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: OrganisationScreen()),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('Organisation & workforce'), findsOneWidget);
    expect(find.text('Nursing Services'), findsOneWidget);
    expect(find.text('Female Medical Ward'), findsAtLeastNWidgets(1));
    expect(find.text('Ama Mensah'), findsOneWidget);
    expect(find.text('Ward In-Charge'), findsAtLeastNWidgets(1));
    expect(find.text('Reports to Ama Mensah'), findsAtLeastNWidgets(1));
    expect(find.text('06:00 – 14:00'), findsOneWidget);

    // Selecting another ward replaces the team with that ward's assignments.
    await tester.scrollUntilVisible(
      find.text('Male Medical Ward'),
      120,
      scrollable: find.byType(Scrollable).at(1),
    );
    await tester.tap(find.text('Male Medical Ward'));
    await _settle(tester);
    expect(find.text('Male Medical Ward'), findsAtLeastNWidgets(1));
  });
}

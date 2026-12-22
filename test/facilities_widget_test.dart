import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/app_database.dart';
import 'package:klonn/features/facilities/facilities_screen.dart';

import 'test_db_helper.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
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

  testWidgets('shows the physical hierarchy and bed readiness', (tester) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.runAsync(resetAndSeed);
    // Put one bed at the post-discharge hand-off point.
    await tester.runAsync(() async {
      final db = await AppDatabase().database;
      await db.update('beds', {'status': 'awaiting_cleaning'},
          where: 'id = ?', whereArgs: ['bed-M-01']);
    });
    final toasts = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: FacilitiesScreen(onToast: toasts.add),
          ),
        ),
      ),
    );
    await _settle(tester);

    expect(find.byType(CircularProgressIndicator), findsNothing,
        reason: 'screen should have finished loading');
    expect(find.text('Buildings, rooms & equipment'), findsOneWidget);
    expect(find.text('Main Block'), findsOneWidget);
    expect(find.text('Female Medical Ward · Room 1'), findsAtLeastNWidgets(1));
    expect(find.text('Patient Monitor'), findsNothing);

    // Advance the first ready bed through its next state.
    final before = tester.widgetList(find.byTooltip('Advance to Cleaning in progress')).length;
    expect(before, greaterThan(0));
    await tester.tap(find.byTooltip('Advance to Cleaning in progress').first);
    await _settle(tester);
    expect(toasts, contains('Bed advanced to the next readiness state'));
  });
}

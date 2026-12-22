import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/features/organisation/organisation_admin_screen.dart';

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

  testWidgets('configuration authority follows the acting employee', (tester) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.runAsync(resetAndSeed);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: OrganisationAdminScreen()),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('Organisation setup'), findsOneWidget);
    expect(find.text('Can configure'), findsOneWidget);
    expect(find.text('Nursing Services'), findsOneWidget);

    await tester.tap(find.byType(DropdownButton<String>).first);
    await _settle(tester);
    await tester.tap(find.text('EMP-00131').last);
    await _settle(tester);
    expect(find.text('Read only'), findsOneWidget);
  });
}

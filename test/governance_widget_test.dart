import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/features/governance/governance_screen.dart';

import 'test_db_helper.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 24; i++) {
    await tester.runAsync(
      () async => await Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }
}

Widget _subject({void Function(String)? onToast, String? initialActorId}) {
  return MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: GovernanceScreen(
          onToast: onToast ?? (_) {},
          initialActorId: initialActorId,
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets('renders the governance summary and switches between segments',
      (tester) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.runAsync(resetAndSeed);
    await tester.pumpWidget(_subject());
    await _settle(tester);

    expect(find.byType(CircularProgressIndicator), findsNothing,
        reason: 'screen should have finished loading');
    expect(find.text('Governance'), findsOneWidget);
    // KStatStrip renders its labels in caps by design.
    expect(find.text('UNREAD ALERTS'), findsOneWidget);
    expect(find.text('OPEN INCIDENTS'), findsOneWidget);
    expect(find.text('OFF-TRACK INDICATORS'), findsOneWidget);
    expect(find.text('ACTIVE DELEGATIONS'), findsOneWidget);
    expect(find.text('Can manage'), findsOneWidget);

    // Notifications are the default segment.
    expect(find.text('Ward stock alert - IV fluids'), findsAtLeastNWidgets(1));

    await tester.tap(find.text('Incidents'));
    await tester.pumpAndSettle();
    expect(find.text('Patient fall in Female Medical Ward'), findsAtLeastNWidgets(1));

    await tester.tap(find.text('Quality'));
    await tester.pumpAndSettle();
    expect(find.text('Hand hygiene compliance'), findsAtLeastNWidgets(1));

    await tester.tap(find.text('Delegations'));
    await tester.pumpAndSettle();
    expect(find.text('manageOrganisation to EMP-00045'), findsAtLeastNWidgets(1));

    // The expired delegation is stored as active but shown as expired.
    await tester.tap(find.text('manageOrganisation to EMP-00088').first);
    await tester.pumpAndSettle();
    expect(find.text('This delegation has expired.'), findsOneWidget);
  });

  testWidgets('hides actions for an actor without governance authority',
      (tester) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.runAsync(resetAndSeed);
    await tester.pumpWidget(_subject(initialActorId: 'EMP-00045'));
    await _settle(tester);

    expect(find.text('Read only'), findsOneWidget);
    expect(find.text('Mark as read'), findsNothing);
    expect(find.text('Acknowledge'), findsNothing);
    expect(
      find.text('Read only - switch to an authorised account to act.'),
      findsOneWidget,
    );
  });

  testWidgets('authorised actor can mark a notification as read', (tester) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.runAsync(resetAndSeed);
    final toasts = <String>[];
    await tester.pumpWidget(_subject(
      initialActorId: 'EMP-00210',
      onToast: toasts.add,
    ));
    await _settle(tester);

    expect(find.text('Can manage'), findsOneWidget);
    expect(find.text('Mark as read'), findsOneWidget);
    await tester.tap(find.text('Mark as read'));
    await _settle(tester);

    expect(toasts, contains('Notification marked as read'));
    // Once read, the notification offers acknowledgement instead.
    expect(find.text('Acknowledge'), findsOneWidget);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/app_repository.dart';
import 'package:klonn/domain/models.dart';
import 'package:klonn/features/careplans/care_programmes_screen.dart';

import 'test_db_helper.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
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

Future<void> _pump(
  WidgetTester tester,
  AppRepository repo,
  List<String> toasts,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CareProgrammesScreen(
            repo: repo,
            onToast: toasts.add,
            onOpenChart: (_) {},
            actorId: 'u-doc-a',
            canWrite: (_) => true,
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets('opens a plan and adds a goal through the local record',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final repo = (await tester.runAsync(resetAndSeed))!;
    final plan = (await tester.runAsync(
      () => repo.createCarePlan(
        patientId: 'p-102',
        title: 'Diabetes control',
        programmeId: 'ncd-diabetes',
        createdBy: 'u-doc-a',
        ownerId: 'u-doc-a',
      ),
    ))!;
    final toasts = <String>[];
    await _pump(tester, repo, toasts);

    expect(find.text('Care plans & programmes'), findsOneWidget);
    expect(find.text('Diabetes control'), findsOneWidget);
    expect(find.text('ACTIVE PLANS'), findsOneWidget);

    await tester.ensureVisible(find.text('Open').first);
    await _settle(tester);
    await tester.tap(find.text('Open').first);
    await _settle(tester);
    expect(find.text('Add goal'), findsWidgets);

    await tester.tap(find.text('Add goal').last);
    await _settle(tester);
    _fieldWithLabel(tester, 'Goal').controller!.text = 'HbA1c below 7%';
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Add goal'),
    ));
    await _settle(tester);

    expect(toasts, contains('Goal added'));
    final goals = (await tester.runAsync(
      () => repo.carePlanGoals(plan.id),
    ))!;
    expect(goals.length, 1);
    expect(goals.first.description, 'HbA1c below 7%');

    await tester.tap(find.byTooltip('Close'));
    await _settle(tester);
    expect(find.text('Diabetes control'), findsOneWidget);
  });

  testWidgets('enrols a patient from the programme register', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final repo = (await tester.runAsync(resetAndSeed))!;
    final patients = (await tester.runAsync(() => repo.patients()))!;
    final patient = patients.firstWhere((p) => p.id == 'p-102');
    final toasts = <String>[];
    await _pump(tester, repo, toasts);

    await tester.tap(find.text('Enrol patient'));
    await _settle(tester);

    // DropdownButtonFormField validates by identity, so select the item
    // instance that the widget itself built, not a fresh model instance.
    final dropdown = tester.widget<DropdownButton<Patient?>>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('enrol-patient-new')),
        matching: find.byType(DropdownButton<Patient?>),
      ),
    );
    final selectable = dropdown.items!
        .firstWhere((item) => item.value?.id == patient.id)
        .value!;
    tester.widget<DropdownButtonFormField<Patient?>>(
      find.byKey(const ValueKey<String>('enrol-patient-new')),
    ).onChanged!(selectable);
    tester.widget<DropdownButtonFormField<String>>(
      find.byKey(const ValueKey<String>('enrol-programme-ncd-diabetes')),
    ).onChanged!('hiv');
    await _settle(tester);

    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Enrol'),
    ));
    await _settle(tester);

    expect(toasts, contains('Patient enrolled in HIV care'));
    final rows = (await tester.runAsync(
      () => repo.programmeEnrolments(programmeId: 'hiv'),
    ))!;
    expect(rows.length, 1);
    expect(rows.first.patientId, 'p-102');
  });
}

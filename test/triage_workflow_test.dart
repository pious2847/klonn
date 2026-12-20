import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/app_repository.dart';
import 'package:klonn/domain/models.dart';
import 'package:klonn/features/triage/triage_screen.dart';

import 'test_db_helper.dart';

Future<void> _settle(WidgetTester tester) async {
  // FFI database work runs outside the fake widget-test clock. Let real
  // isolates complete, then pump the frames that consume their futures.
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () async => await Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pump();
  }
}

Future<AppRepository> _pumpScreen(
  WidgetTester tester,
  List<String> toasts,
) async {
  final repo = (await tester.runAsync(resetAndSeed))!;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: TriageScreen(
            repo: repo,
            onToast: toasts.add,
            onOpenChart: (_) {},
            actorName: 'Test Nurse',
            actorId: 'u-nurse-a',
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  return repo;
}

Future<List<QueueEntry>> _queue(
  WidgetTester tester,
  AppRepository repo, {
  required String patientId,
  required String department,
  bool activeOnly = false,
}) async {
  return (await tester.runAsync(
    () => repo.queueFor(
      patientId: patientId,
      department: department,
      activeOnly: activeOnly,
    ),
  ))!;
}

Future<List<Appointment>> _appointments(
  WidgetTester tester,
  AppRepository repo,
  String patientId,
) async => (await tester.runAsync(() => repo.appointmentsFor(patientId)))!;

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

  testWidgets(
    'checks in a walk-in and advances it through explicit queue steps',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final toasts = <String>[];
      final repo = await _pumpScreen(tester, toasts);

      expect(find.text('Triage & Queue'), findsOneWidget);
      expect(find.text('Check in walk-in'), findsOneWidget);

      await tester.tap(find.text('Check in walk-in'));
      await tester.pump();
      expect(find.text('Check in a walk-in visit'), findsOneWidget);

      final dropdown = tester.widget<DropdownButton<Patient?>>(
        find.descendant(
          of: find.byKey(const ValueKey('walkin-patient')),
          matching: find.byType(DropdownButton<Patient?>),
        ),
      );
      // Use the dropdown's own item instance: the field validates by identity.
      final patient = dropdown.items!
          .firstWhere((item) => item.value?.id == 'p-204')
          .value!;
      dropdown.onChanged!(patient);
      await tester.pump();

      _fieldWithLabel(tester, 'Clinic / department').controller!.text =
          'Widget Clinic';
      await tester.pump();

      await tester.tap(find.text('Check in'));
      await _settle(tester);
      expect(toasts, contains('Checked in to Widget Clinic'));

      var active = await _queue(
        tester,
        repo,
        patientId: 'p-204',
        department: 'Widget Clinic',
        activeOnly: true,
      );
      expect(active.length, 1);
      expect(active.first.status, 'waiting');

      await tester.tap(find.widgetWithText(ChoiceChip, 'Widget Clinic'));
      await _settle(tester);

      await tester.tap(find.text('Call'));
      await _settle(tester);
      active = await _queue(
        tester,
        repo,
        patientId: 'p-204',
        department: 'Widget Clinic',
        activeOnly: true,
      );
      expect(active.single.status, 'called');

      await tester.tap(find.text('Start'));
      await _settle(tester);
      active = await _queue(
        tester,
        repo,
        patientId: 'p-204',
        department: 'Widget Clinic',
        activeOnly: true,
      );
      expect(active.single.status, 'in_progress');

      await tester.tap(find.text('Complete'));
      await _settle(tester);
      expect(
        (await _queue(
          tester,
          repo,
          patientId: 'p-204',
          department: 'Widget Clinic',
        )).single.status,
        'completed',
      );
    },
  );

  testWidgets(
    'books an appointment and checks it in from the appointments tab',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final toasts = <String>[];
      final repo = await _pumpScreen(tester, toasts);

      await tester.tap(find.text('Book appointment'));
      await tester.pump();
      expect(find.text('Book appointment'), findsNWidgets(2));

      final dropdown = tester.widget<DropdownButton<Patient?>>(
        find.byType(DropdownButton<Patient?>),
      );
      // Use the dropdown's own item instance: the field validates by identity.
      final patient = dropdown.items!
          .firstWhere((item) => item.value?.id == 'p-204')
          .value!;
      dropdown.onChanged!(patient);
      await tester.pump();

      _fieldWithLabel(tester, 'Clinic / department').controller!.text =
          'Booking Clinic';
      await tester.pump();

      await tester.tap(find.text('Book'));
      await _settle(tester);
      expect(toasts.any((m) => m.startsWith('Appointment booked for')), isTrue);

      final booked = (await _appointments(
        tester,
        repo,
        'p-204',
      )).where((a) => a.department == 'Booking Clinic').toList();
      expect(booked.length, 1);
      expect(booked.single.status, 'booked');

      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is Tab && (w.text ?? '').startsWith('Appointments'),
        ),
      );
      await _settle(tester);

      final search = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.decoration?.hintText ?? '').contains('Search patient'),
      );
      await tester.enterText(search, patient.mrn);
      await _settle(tester);

      // The menu overlay is not pointer-hittable in the widget-test harness;
      // invoke the same onSelected callback the menu item uses.
      final menu =
          find
                  .byWidgetPredicate(
                    (w) =>
                        w is PopupMenuButton<String> &&
                        w.tooltip == 'Appointment actions',
                  )
                  .evaluate()
                  .first
                  .widget
              as PopupMenuButton<String>;
      menu.onSelected!('checked_in');
      await _settle(tester);

      final checkedIn = (await _appointments(
        tester,
        repo,
        'p-204',
      )).firstWhere((a) => a.id == booked.single.id);
      expect(checkedIn.status, 'checked_in');
      expect(checkedIn.checkedInAt, isNotNull);

      final queue = await _queue(
        tester,
        repo,
        patientId: 'p-204',
        department: 'Booking Clinic',
        activeOnly: true,
      );
      expect(queue.length, 1);
      expect(queue.single.notes, contains(booked.single.id));
    },
  );

  testWidgets('booking dialog has no overflow at a raised text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.binding.platformDispatcher.clearTextScaleFactorTestValue();
    });
    tester.binding.platformDispatcher.textScaleFactorTestValue = 1.3;

    await _pumpScreen(tester, <String>[]);
    await tester.tap(find.text('Book appointment'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull);
    expect(find.text('Book appointment'), findsNWidgets(2));
  });
}

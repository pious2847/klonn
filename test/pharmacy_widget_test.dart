import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/domain/models.dart';
import 'package:klonn/features/pharmacy/pharmacy_screen.dart';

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

  testWidgets('stock is received and dispensed FEFO from the UI', (tester) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final repo = (await tester.runAsync(resetAndSeed))!;
    final toasts = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PharmacyScreen(
              repo: repo,
              onToast: toasts.add,
              onOpenChart: (_) {},
              actorId: 'u-pharm-a',
              canWrite: (_) => true,
              canManageStock: () => true,
            ),
          ),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('Pharmacy & formulary'), findsOneWidget);
    expect(find.text('Receive stock'), findsOneWidget);

    // Switch to the Formulary tab, then add an item.
    await tester.tap(find.text('Formulary (0)'));
    await _settle(tester);
    await tester.tap(find.text('Add item').first);
    await _settle(tester);
    _fieldWithLabel(tester, 'Code').controller!.text = 'PARA-500';
    _fieldWithLabel(tester, 'Name').controller!.text = 'Paracetamol';
    _fieldWithLabel(tester, 'Strength').controller!.text = '500mg';
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Add item'),
    ));
    await _settle(tester);
    expect(toasts, contains('Formulary item added'));

    // Receive stock.
    await tester.tap(find.text('Receive stock').first);
    await _settle(tester);
    final drugMenu = tester.widget<DropdownButton<FormularyItem>>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('pharmacy-receive-drug')),
        matching: find.byType(DropdownButton<FormularyItem>),
      ),
    );
    final drug = drugMenu.items!
        .firstWhere((item) => item.value?.code == 'PARA-500')
        .value!;
    tester.widget<DropdownButtonFormField<FormularyItem>>(
      find.byKey(const ValueKey<String>('pharmacy-receive-drug')),
    ).onChanged!(drug);
    await _settle(tester);
    _fieldWithLabel(tester, 'Batch number').controller!.text = 'B-100';
    final expiry = DateTime.now().add(const Duration(days: 365));
    _fieldWithLabel(tester, 'Expiry date (YYYY-MM-DD)').controller!.text =
        '${expiry.year}-${expiry.month.toString().padLeft(2, '0')}-${expiry.day.toString().padLeft(2, '0')}';
    _fieldWithLabel(tester, 'Quantity').controller!.text = '20';
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Receive'),
    ));
    await _settle(tester);
    expect(toasts, contains('Stock received'));

    // Dispense FEFO.
    await tester.tap(find.text('Dispense').first);
    await _settle(tester);
    final patientMenu = tester.widget<DropdownButton<Patient>>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('pharmacy-dispense-patient')),
        matching: find.byType(DropdownButton<Patient>),
      ),
    );
    final patient = patientMenu.items!
        .firstWhere((item) => item.value?.id == 'p-102')
        .value!;
    tester.widget<DropdownButtonFormField<Patient>>(
      find.byKey(const ValueKey<String>('pharmacy-dispense-patient')),
    ).onChanged!(patient);
    await _settle(tester);
    final dispenseDrugMenu = tester.widget<DropdownButton<FormularyItem>>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('pharmacy-dispense-drug')),
        matching: find.byType(DropdownButton<FormularyItem>),
      ),
    );
    final dispenseDrug = dispenseDrugMenu.items!
        .firstWhere((item) => item.value?.code == 'PARA-500')
        .value!;
    tester.widget<DropdownButtonFormField<FormularyItem>>(
      find.byKey(const ValueKey<String>('pharmacy-dispense-drug')),
    ).onChanged!(dispenseDrug);
    await _settle(tester);
    _fieldWithLabel(tester, 'Quantity').controller!.text = '4';
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Dispense'),
    ));
    await _settle(tester);
    expect(toasts, contains('Drug dispensed'));

    final dispensations = (await tester.runAsync(
      () => repo.dispensationViews(patientId: 'p-102'),
    ))!;
    expect(dispensations, hasLength(1));
    expect(dispensations.first.dispensation.quantity, 4);
    expect(dispensations.first.drugName, 'Paracetamol');
    final stock = (await tester.runAsync(repo.stockViews))!;
    expect(stock.first.batch.quantityOnHand, 16);
  });
}

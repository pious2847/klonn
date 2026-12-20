import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/domain/models.dart';
import 'package:klonn/features/cpoe/cpoe_screen.dart';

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

  testWidgets('places an order and advances it through the UI', (tester) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final repo = (await tester.runAsync(resetAndSeed))!;
    final toasts = <String>[];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CpoeScreen(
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

    expect(find.text('Computerised physician order entry'), findsOneWidget);
    expect(find.text('New order'), findsOneWidget);

    await tester.tap(find.text('New order').first);
    await _settle(tester);
    final patientMenu = tester.widget<DropdownButton<Patient>>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('cpoe-order-patient')),
        matching: find.byType(DropdownButton<Patient>),
      ),
    );
    final patient = patientMenu.items!
        .firstWhere((item) => item.value?.id == 'p-102')
        .value!;
    tester.widget<DropdownButtonFormField<Patient>>(
      find.byKey(const ValueKey<String>('cpoe-order-patient')),
    ).onChanged!(patient);
    await _settle(tester);
    _fieldWithLabel(tester, 'Drug').controller!.text = 'Ceftriaxone';
    _fieldWithLabel(tester, 'Dose').controller!.text = '1g';
    _fieldWithLabel(tester, 'Route').controller!.text = 'IV';
    _fieldWithLabel(tester, 'Frequency').controller!.text = 'daily';
    _fieldWithLabel(tester, 'Duration (days)').controller!.text = '5';
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Place order'),
    ));
    await _settle(tester);
    expect(toasts, contains('Medication order placed'));

    final orders = (await tester.runAsync(
      () => repo.medicationOrderViews(patientId: 'p-102'),
    ))!;
    expect(orders, hasLength(1));
    expect(orders.first.order.drugName, 'Ceftriaxone');
    expect(orders.first.order.dose, '1g');
    expect(orders.first.order.route, 'IV');
    expect(orders.first.order.status, 'pending');

    // Verify then activate via the popup row actions.
    final menu = tester.widget<PopupMenuButton<String>>(
      find.byWidgetPredicate(
        (w) => w is PopupMenuButton<String> && w.tooltip == 'Order actions',
      ),
    );
    menu.onSelected!('verified');
    await _settle(tester);
    expect(toasts, contains('Order verified'));

    final menu2 = tester.widget<PopupMenuButton<String>>(
      find.byWidgetPredicate(
        (w) => w is PopupMenuButton<String> && w.tooltip == 'Order actions',
      ),
    );
    menu2.onSelected!('active');
    await _settle(tester);
    expect(toasts, contains('Order active'));
    final updated = (await tester.runAsync(
      () => repo.medicationOrder(orders.first.order.id),
    ))!;
    expect(updated.status, 'active');
  });
}

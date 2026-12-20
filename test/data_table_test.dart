import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/design/k_data_table.dart';

void main() {
  for (final pageSize in [6, 10]) {
    testWidgets('KDataTable accepts initialRowsPerPage $pageSize', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      final rows = List<String>.generate(30, (i) => 'Row ${i + 1}');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KDataTable<String>(
              rows: rows,
              columns: [
                KColumn<String>(
                  label: 'Name',
                  value: (row) => row,
                  cell: (row) => Text(row),
                ),
              ],
              initialRowsPerPage: pageSize,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('$pageSize / page'), findsOneWidget);
    });
  }
}

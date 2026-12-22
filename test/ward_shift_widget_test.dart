import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/organisation_repository.dart';
import 'package:klonn/data/ward_shift_repository.dart';
import 'package:klonn/design/components.dart';
import 'package:klonn/features/ward/ward_board_screen.dart';
import 'package:klonn/state/app_state.dart';

import 'test_db_helper.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () async => await Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await tester.pump();
  }
}

Future<AppState> _pumpBoard(WidgetTester tester, {required String role}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.runAsync(() async {
    await resetAndSeed();
    await OrganisationRepository().ensureSeed();
  });
  final state = AppState();
  await state.load();
  state.setRole(role);
  final toasts = <String>[];

  await tester.pumpWidget(
    ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: WardBoardScreen(
              app: state,
              repo: state.repo,
              onToast: toasts.add,
              onOpenChart: (_) {},
              onOpenAdt: () {},
              onOpenRoster: () {},
            ),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  return state;
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets('in-charge opens, hands over and closes a ward shift', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await _pumpBoard(tester, role: 'ward-in-charge');
    expect(find.text('Shift operations'), findsOneWidget);
    expect(find.text('No active shift'), findsOneWidget);
    expect(
      find.widgetWithText(KButton, 'Open shift'),
      findsWidgets,
    );

    // Open the shift from the dialog.
    await tester.tap(
      find.widgetWithText(KButton, 'Open shift').last,
    );
    await _settle(tester);
    await tester.tap(
      find.widgetWithText(KButton, 'Open shift').last,
    );
    await _settle(tester);
    expect(find.text('Shift open'), findsOneWidget);
    final repo = WardShiftRepository();
    final active = await tester.runAsync(
      () => repo.activeSession('unit-fmw'),
    );
    expect(active?.state, 'open');

    // Record a handover with a summary.
    await tester.tap(find.widgetWithText(KButton, 'Record handover'));
    await _settle(tester);
    await tester.enterText(
      find.byType(TextField),
      'Two post-op patients need review',
    );
    await tester.tap(find.widgetWithText(KButton, 'Record handover').last);
    await _settle(tester);
    expect(find.text('Awaiting acknowledgement'), findsOneWidget);
    final handed = await tester.runAsync(
      () => repo.activeSession('unit-fmw'),
    );
    expect(handed?.state, 'closing');
    expect(handed?.handoverSummary, 'Two post-op patients need review');

    // The named recipient acknowledges and closes the shift.
    await tester.tap(find.widgetWithText(KButton, 'Acknowledge handover'));
    await _settle(tester);
    await tester.tap(find.widgetWithText(KButton, 'Acknowledge & close'));
    await _settle(tester);
    expect(find.text('No active shift'), findsOneWidget);
    expect(find.text('Acknowledged'), findsWidgets);
    expect(
      await tester.runAsync(() => repo.activeSession('unit-fmw')),
      isNull,
    );
  });

  testWidgets('a clinician cannot open or close a ward shift', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await _pumpBoard(tester, role: 'physician');
    expect(find.text('Shift operations'), findsOneWidget);
    expect(
      find.widgetWithText(KButton, 'Open shift'),
      findsNothing,
    );
    expect(
      find.text('Shift transitions require unit in-charge authority.'),
      findsOneWidget,
    );
  });
}

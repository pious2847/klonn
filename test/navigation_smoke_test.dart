import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:klonn/screens/klonn_shell.dart';
import 'package:klonn/state/app_state.dart';
import 'package:klonn/theme/klonn_theme.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  testWidgets('shell navigates every module without widget-tree errors',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final state = AppState();
    await state.load();
    // Deliberately do NOT dismiss the guide — exercise the first-run path.

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(theme: KlonnTheme.light, home: const KlonnShell()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);

    // Dismiss the guide, then walk the modules that render live DB data.
    await tester.tap(find.text('Got it'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);

    for (final page in [
      'patients', 'chart', 'triage', 'careplans', 'adt', 'orders', 'meds',
      'results', 'lims', 'pharmacy', 'billing', 'vault', 'conflicts',
      'sync', 'authz', 'continuity', 'audit', 'users', 'settings', 'dashboard',
    ]) {
      state.go(page);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final error = tester.takeException();
      expect(error, isNull, reason: 'Page $page threw $error');
    }
  });
}

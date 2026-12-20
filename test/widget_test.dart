import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:klonn/screens/klonn_shell.dart';
import 'package:klonn/state/app_state.dart';
import 'package:klonn/theme/klonn_theme.dart';

Widget _wrap(AppState state) => ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(theme: KlonnTheme.light, home: const KlonnShell()),
    );

void main() {
  testWidgets('Klonn shell renders and the sidebar collapses on tap',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final state = AppState();
    await state.load();
    state.dismissGuide(); // suppress the first-run dialog in this test

    await tester.pumpWidget(_wrap(state));
    await tester.pumpAndSettle();

    // The brand and the Command Center screen are visible.
    expect(find.text('Klonn'), findsWidgets);
    expect(find.text('Command Center'), findsWidgets);

    // The sidebar is expanded initially.
    expect(state.railCollapsed, isFalse);

    // Tap the collapse button; the rail flips to collapsed (icon-only + tooltips).
    await tester.tap(find.byTooltip('Collapse sidebar (Ctrl+B)').first);
    await tester.pumpAndSettle();
    expect(state.railCollapsed, isTrue);
  });
}

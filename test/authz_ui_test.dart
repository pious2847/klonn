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
  testWidgets('policy context changes the live decision on the chart',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final state = AppState();
    await state.load();
    state.dismissGuide();

    await tester.pumpWidget(_wrap(state));
    await tester.pumpAndSettle();

    // Default physician + treatment + trusted + MFA: viewSensitive is allowed.
    final d1 = state.decide(action: 'viewSensitive', patientId: 'p-102');
    expect(d1.allowed, isTrue);
    expect(d1.policyId, 'perm-treatment-sensitive');

    // Turn MFA off: the forbid must now win.
    state.toggleMfa();
    await tester.pumpAndSettle();
    final d2 = state.decide(action: 'viewSensitive', patientId: 'p-102');
    expect(d2.allowed, isFalse);
    expect(d2.policyId, 'forbid-sensitive-no-mfa');

    // A stale policy blocks routine treatment but keeps emergency access.
    state.toggleMfa(); // restore MFA
    state.toggleStale();
    final routine = state.decide(action: 'viewRecord', patientId: 'p-102');
    expect(routine.allowed, isFalse);
    expect(routine.policyId, 'forbid-expired-policy');

    state.setPurpose('emergency');
    final emergency = state.decide(action: 'viewRecord', patientId: 'p-102');
    expect(emergency.allowed, isTrue);
    expect(emergency.policyId, 'stale-fallback-emergency');

    // Every decision above was appended to the audit trail.
    expect(state.audit.length, greaterThanOrEqualTo(4));
    expect(state.audit.first.policyId, 'stale-fallback-emergency');
  });
}

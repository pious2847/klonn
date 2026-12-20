import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/design/klonn_tokens.dart';
import 'package:klonn/screens/login_screen.dart';

Widget _wrap() => MaterialApp(
      theme: KlonnTheme.light(),
      home: const LoginScreen(onSignIn: _noop),
    );

void _noop() {}

void main() {
  for (final size in [
    const Size(1080, 620), // the reported overflow size
    const Size(1280, 720),
    const Size(900, 500), // very short
    const Size(700, 900), // stacked (narrow)
  ]) {
    testWidgets('login has no overflow at ${size.width.toInt()}x${size.height.toInt()}',
        (WidgetTester tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(_wrap());
      await tester.pumpAndSettle();

      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Sign in securely'), findsOneWidget);
      // Flutter records render overflow as a FlutterError; takeException must be null.
      expect(tester.takeException(), isNull,
          reason: 'Login layout overflowed at ${size.width.toInt()}x${size.height.toInt()}');
    });
  }
}

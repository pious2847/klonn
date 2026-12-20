import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:klonn/design/klonn_tokens.dart';
import 'package:klonn/state/app_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('settings persist across a fresh AppState load', () async {
    SharedPreferences.setMockInitialValues({});
    final first = AppState();
    await first.load();

    first.setFontScale(1.25);
    first.setHighContrast(true);
    first.setReduceMotion(true);
    first.setDensity(KDensity.compact);
    first.setNotification('criticalResults', false);
    first.setFacilityField('code', 'FAC-TEST');
    // Preference writes are fire-and-forget on the UI path.
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final second = AppState();
    await second.load();
    expect(second.a11y.fontScale, 1.25);
    expect(second.a11y.highContrast, isTrue);
    expect(second.a11y.reduceMotion, isTrue);
    expect(second.density, KDensity.compact);
    expect(second.notifications['criticalResults'], isFalse);
    expect(second.notifications['syncEvents'], isTrue);
    expect(second.facility['code'], 'FAC-TEST');
  });

  test('accessibility settings change the actual theme', () {
    final normal = KlonnTheme.light();
    final adjusted = KlonnTheme.light(
      a11y: const KAccessibility(
        fontScale: 1.4,
        highContrast: true,
        reduceMotion: true,
      ),
      density: KDensity.compact,
    );

    expect(adjusted.textTheme.bodyMedium!.fontSize,
        greaterThan(normal.textTheme.bodyMedium!.fontSize!));
    expect(adjusted.scaffoldBackgroundColor, Colors.white);
    expect(adjusted.visualDensity, VisualDensity.compact);
    expect(adjusted.materialTapTargetSize, MaterialTapTargetSize.shrinkWrap);
    expect(adjusted.dividerTheme.thickness, 2);
  });

  test('invalid settings fail closed', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.load();
    state.setFontScale(9.0);
    state.setNotification('unknownKey', true);
    state.setFacilityField('unknownField', 'x');
    expect(state.a11y.fontScale, 1.0);
    expect(state.notifications.containsKey('unknownKey'), isFalse);
    expect(state.facility.containsKey('unknownField'), isFalse);
  });
}

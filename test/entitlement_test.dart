import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:klonn/data/app_repository.dart';
import 'package:klonn/entitlement/entitlement.dart';
import 'package:klonn/state/app_state.dart';

import 'test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppRepository repo;

  setUp(() async {
    repo = await resetAndSeed();
    SharedPreferences.setMockInitialValues({});
  });

  test('starts ACTIVE with a full clinical and commercial capability set',
      () async {
    final e = await repo.entitlement();
    expect(e.state, EntitlementEngine.active);
    for (final c in EntitlementEngine.guaranteedInEveryState) {
      expect(EntitlementEngine.can(e.state, c), isTrue, reason: c);
    }
    for (final c in EntitlementEngine.commercialOnly) {
      expect(EntitlementEngine.can(e.state, c), isTrue, reason: c);
    }
  });

  test('all four states preserve every guaranteed clinical capability', () {
    for (final state in EntitlementEngine.states) {
      final expected = state == EntitlementEngine.safeMode
          ? EntitlementEngine.safeMinimum
          : EntitlementEngine.guaranteedInEveryState;
      for (final c in expected) {
        expect(EntitlementEngine.can(state, c), isTrue,
            reason: '$state lost $c');
      }
      expect(
        EntitlementEngine.can(state, 'break_glass_emergency_access'),
        isTrue,
        reason: '$state disabled break-glass',
      );
    }
  });

  test('commercial capabilities degrade only in EXPIRED and SAFE mode', () {
    for (final state in EntitlementEngine.states) {
      final expected = state == EntitlementEngine.active ||
          state == EntitlementEngine.grace;
      for (final c in EntitlementEngine.commercialOnly) {
        expect(EntitlementEngine.can(state, c), expected,
            reason: '$state / $c');
      }
    }
  });

  test('every prohibited control is recognised in every state', () {
    for (final control in EntitlementEngine.prohibitedAlways) {
      expect(EntitlementEngine.isProhibited(control), isTrue);
    }
    expect(EntitlementEngine.isProhibited('rotate_encryption_key'), isFalse);
  });

  test('state transitions are validated and audited', () async {
    var e = await repo.entitlement();
    expect(EntitlementEngine.canTransition(e.state, EntitlementEngine.expired),
        isTrue);

    e = await repo.setEntitlement(
      EntitlementEngine.expired,
      reason: 'Test expiry',
      changedBy: 'u-director',
    );
    expect(e.state, EntitlementEngine.expired);
    expect(e.version, 2);
    expect(e.changedBy, 'u-director');

    final events = await repo.auditEntries(search: 'entitlement_changed');
    expect(events.length, 1);
    expect(events.first.reason, contains('ACTIVE → EXPIRED_CONTINUITY'));

    e = await repo.setEntitlement(
      EntitlementEngine.safeMode,
      reason: 'Test recall',
      changedBy: 'u-director',
    );
    expect(e.state, EntitlementEngine.safeMode);

    try {
      await repo.setEntitlement(
        EntitlementEngine.expired,
        reason: 'Invalid backward transition',
        changedBy: 'u-director',
      );
      fail('REGULATORY_SAFE_MODE → EXPIRED_CONTINUITY must be rejected');
    } on StateError catch (error) {
      expect(error.message, contains('Invalid transition'));
    }
  });

  test('changing entitlement never signs a user out or clears state',
      () async {
    final state = AppState();
    await state.load();
    state.signIn();
    expect(state.signedIn, isTrue);

    await state.changeEntitlement(
      EntitlementEngine.expired,
      reason: 'Continuity test',
    );
    expect(state.signedIn, isTrue);
    expect(state.expired, isTrue);
    expect(state.commercialReadOnly, isTrue);
    expect(state.can('view_patient_chart'), isTrue);
    expect(state.can('medication_administration'), isTrue);
    expect(state.can('break_glass_emergency_access'), isTrue);
    expect(state.can('vendor_hosted_analytics'), isFalse);

    await state.changeEntitlement(EntitlementEngine.active);
    expect(state.signedIn, isTrue);
    expect(state.expired, isFalse);
    expect((await repo.entitlement()).state, EntitlementEngine.active);
  });
}

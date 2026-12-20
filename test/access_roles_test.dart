import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/authz/authz_engine.dart';
import 'package:klonn/authz/authz_models.dart';
import 'package:klonn/data/app_repository.dart';
import 'package:klonn/domain/models.dart';

import 'test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppRepository repo;

  setUp(() async {
    repo = await resetAndSeed();
  });

  test('seeds facility rules with reproducible dry-run vectors', () async {
    final rules = await repo.facilityRules();
    expect(rules.length, 12);
    expect(rules.where((r) => r.critical).length, 8);
    expect(rules.where((r) => !r.critical).length, 4);
    expect(rules.every((r) => r.enabled), isTrue);
    expect(rules.every((r) => r.testAction.isNotEmpty), isTrue);
    expect(rules.every((r) => r.policyId.isNotEmpty), isTrue);
    expect(rules.firstWhere((r) => r.id == 'fr-11').testContext,
        contains('billing'));
  });

  test('critical safety rules cannot be disabled through the repository',
      () async {
    final rules = await repo.facilityRules();
    final critical = rules.firstWhere((r) => r.critical);
    try {
      await repo.setFacilityRuleEnabled(critical.id, false);
      fail('A critical rule must never be disableable');
    } on StateError catch (e) {
      expect(e.message, contains('Critical safety rules'));
    }
    final after = await repo.facilityRules();
    expect(after.firstWhere((r) => r.id == critical.id).enabled, isTrue);
  });

  test('a configurable permit can be disabled and changes the live decision',
      () async {
    final engine = AuthzEngine.sample();
    const ctx = AuthzContext(purposeOfUse: 'billing');

    final before = engine.evaluate(
      userId: 'u-billing',
      action: 'viewRecord',
      patientId: 'p-102',
      ctx: ctx,
    );
    expect(before.allowed, isTrue);
    expect(before.policyId, 'perm-billing-record');

    final initial = await repo.facilityRules();
    final rule = initial.firstWhere((r) => r.id == 'fr-11');
    expect(rule.version, 1);

    await repo.setFacilityRuleEnabled(rule.id, false);

    final disabled = await repo.disabledPolicyIds();
    expect(disabled, contains('perm-billing-record'));
    // Critical rules are excluded even if a direct write flipped them.
    expect(disabled.where((id) => AuthzEngine.criticalPolicies.contains(id)),
        isEmpty);

    engine.setDisabledPolicies(disabled);
    final after = engine.evaluate(
      userId: 'u-billing',
      action: 'viewRecord',
      patientId: 'p-102',
      ctx: ctx,
    );
    expect(after.allowed, isFalse);
    expect(after.policyId, 'implicit-deny');

    final reloaded = await repo.facilityRules();
    expect(reloaded.firstWhere((r) => r.id == rule.id).enabled, isFalse);
    expect(reloaded.firstWhere((r) => r.id == rule.id).version, 2);
  });

  test('a re-enabled permit restores the decision', () async {
    final engine = AuthzEngine.sample();
    await repo.setFacilityRuleEnabled('fr-11', false);
    engine.setDisabledPolicies(await repo.disabledPolicyIds());
    await repo.setFacilityRuleEnabled('fr-11', true);
    engine.setDisabledPolicies(await repo.disabledPolicyIds());

    final d = engine.evaluate(
      userId: 'u-billing',
      action: 'viewRecord',
      patientId: 'p-102',
      ctx: const AuthzContext(purposeOfUse: 'billing'),
    );
    expect(d.allowed, isTrue);
    expect(d.policyId, 'perm-billing-record');
  });

  test('critical policies cannot be disabled even by a direct engine caller',
      () async {
    final engine = AuthzEngine.sample();
    engine.setDisabledPolicies(const {
      'forbid-cross-tenant',
      'forbid-sensitive-no-mfa',
      'perm-emergency-breakglass',
    });
    expect(engine.disabledPolicies, isEmpty);

    final crossTenant = engine.evaluate(
      userId: 'u-nurse-b',
      action: 'viewRecord',
      patientId: 'p-301',
    );
    expect(crossTenant.policyId, 'forbid-cross-tenant');

    final sensitive = engine.evaluate(
      userId: 'u-doc-a',
      action: 'viewSensitive',
      patientId: 'p-102',
      ctx: const AuthzContext(mfa: false),
    );
    expect(sensitive.policyId, 'forbid-sensitive-no-mfa');
  });

  test('every seeded vector evaluates to its policy under the live engine',
      () async {
    final engine = AuthzEngine.sample();
    engine.setDisabledPolicies(await repo.disabledPolicyIds());
    final rules = await repo.facilityRules();

    for (final rule in rules) {
      final ctx = _contextFor(rule);
      final d = engine.evaluate(
        userId: rule.testUser ?? 'u-nurse-a',
        action: rule.testAction,
        patientId: rule.testPatient,
        facility: rule.testFacility,
        ctx: ctx,
      );
      expect(d.policyId, rule.policyId,
          reason: 'Vector ${rule.id} (${rule.name}) fired ${d.policyId}');
    }
  });
}

AuthzContext _contextFor(FacilityRule rule) {
  // Mirrors the UI dry-run parser without importing a widget library.
  final raw = rule.testContext;
  if (raw == '{}') return const AuthzContext();
  bool isTrue(String key) => raw.contains('"$key":true');
  final purpose = RegExp(r'"purposeOfUse":"([a-z]+)"').firstMatch(raw)?.group(1);
  BreakGlass? bg;
  final bgMatch = RegExp(r'"breakGlass":"([^"]+)"').firstMatch(raw);
  if (bgMatch != null) {
    bg = BreakGlass(
      resourceId: bgMatch.group(1)!,
      expiresAt: AuthzEngine.defaultNow + 3600,
      mfaVerified: true,
      reason: 'test vector',
    );
  }
  return AuthzContext(
    purposeOfUse: purpose ?? 'treatment',
    trustedDevice: !raw.contains('"trustedDevice":false'),
    mfa: !raw.contains('"mfa":false'),
    stalePolicy: isTrue('stalePolicy'),
    inactive: isTrue('inactive'),
    breakGlass: bg,
  );
}

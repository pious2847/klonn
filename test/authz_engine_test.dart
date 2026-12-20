import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/authz/authz_engine.dart';
import 'package:klonn/authz/authz_models.dart';

/// The 18 authorization vectors from research/spikes/test-cases.json, exercised
/// against the Dart engine. Passing proves the Flutter app's decisions match
/// the reference PDP the spike validated.
void main() {
  final engine = AuthzEngine.sample();

  AuthzContext ctx(Map<String, dynamic> m) {
    final bg = m['breakGlass'] as Map<String, dynamic>?;
    return AuthzContext(
      purposeOfUse: (m['purposeOfUse'] as String?) ?? 'treatment',
      trustedDevice: (m['trustedDevice'] as bool?) ?? false,
      mfa: (m['mfa'] as bool?) ?? false,
      stalePolicy: (m['stalePolicy'] as bool?) ?? false,
      inactive: (m['inactive'] as bool?) ?? false,
      now: m['now'] as int?,
      breakGlass: bg == null
          ? null
          : BreakGlass(
              resourceId: bg['resourceId'] as String,
              expiresAt: bg['expiresAt'] as int,
              mfaVerified: bg['mfaVerified'] as bool,
              reason: bg['reason'] as String? ?? '',
            ),
    );
  }

  // A thin vector wrapper keeps each case readable and independent.
  void decisionCase(
    String id,
    String userId,
    String action,
    String? patientId,
    Map<String, dynamic> c,
    bool expected,
    String expectedPolicy,
    {String? facility}
  ) {
    test('$id $userId $action ${patientId ?? ''} -> $expected ($expectedPolicy)', () {
      final d = engine.evaluate(
        userId: userId,
        action: action,
        patientId: patientId,
        ctx: ctx(c),
        facility: facility,
      );
      expect([d.allowed, d.policyId], [expected, expectedPolicy]);
    });
  }

  decisionCase('TC01', 'u-nurse-a', 'viewRecord', 'p-102',
      {'purposeOfUse': 'treatment', 'trustedDevice': true, 'mfa': true},
      true, 'perm-treatment-record');
  decisionCase('TC02', 'u-nurse-a', 'viewRecord', 'p-204',
      {'purposeOfUse': 'treatment', 'trustedDevice': true, 'mfa': true},
      false, 'forbid-facility-mismatch');
  decisionCase('TC03', 'u-billing', 'viewSensitive', 'p-118',
      {'purposeOfUse': 'billing', 'trustedDevice': true, 'mfa': true},
      false, 'forbid-billing-behavioral');
  decisionCase('TC04', 'u-billing', 'viewRecord', 'p-102',
      {'purposeOfUse': 'billing', 'trustedDevice': true, 'mfa': true},
      true, 'perm-billing-record');
  decisionCase('TC05', 'u-nurse-b', 'viewRecord', 'p-102',
      {'purposeOfUse': 'treatment', 'trustedDevice': true, 'mfa': true},
      false, 'forbid-facility-mismatch');
  decisionCase('TC06', 'u-doc-a', 'viewRecord', 'p-301',
      {'purposeOfUse': 'treatment', 'trustedDevice': true, 'mfa': true},
      false, 'forbid-cross-tenant');
  decisionCase('TC07', 'u-director', 'viewFacilityMetadata', null,
      {'purposeOfUse': 'administration', 'trustedDevice': true, 'mfa': true},
      true, 'perm-facility-metadata', facility: 'fac-a');
  decisionCase('TC08', 'u-director', 'viewRecord', 'p-102',
      {'purposeOfUse': 'administration', 'trustedDevice': true, 'mfa': true},
      false, 'implicit-deny');
  decisionCase('TC09', 'u-doc-a', 'viewRecord', 'p-102',
      {'purposeOfUse': 'treatment', 'trustedDevice': false, 'mfa': true},
      false, 'forbid-untrusted-device');
  decisionCase('TC10', 'u-doc-a', 'viewSensitive', 'p-102',
      {'purposeOfUse': 'treatment', 'trustedDevice': true, 'mfa': false},
      false, 'forbid-sensitive-no-mfa');
  decisionCase('TC11', 'u-nurse-b', 'viewRecord', 'p-102',
      {
        'purposeOfUse': 'emergency', 'trustedDevice': true, 'mfa': true,
        'breakGlass': {
          'active': true, 'resourceId': 'p-102', 'expiresAt': 1765952400,
          'mfaVerified': true, 'reason': 'cardiac arrest, covering nurse',
        }
      },
      true, 'perm-emergency-breakglass');
  decisionCase('TC12', 'u-nurse-b', 'viewRecord', 'p-102',
      {
        'purposeOfUse': 'emergency', 'trustedDevice': true, 'mfa': true,
        'breakGlass': {
          'active': true, 'resourceId': 'p-102', 'expiresAt': 1765948800,
          'mfaVerified': true, 'reason': 'test',
        }
      },
      false, 'forbid-facility-mismatch');
  decisionCase('TC13', 'u-nurse-b', 'viewRecord', 'p-118',
      {
        'purposeOfUse': 'emergency', 'trustedDevice': true, 'mfa': true,
        'breakGlass': {
          'active': true, 'resourceId': 'p-102', 'expiresAt': 1765952400,
          'mfaVerified': true, 'reason': 'test',
        }
      },
      false, 'forbid-facility-mismatch');
  decisionCase('TC14', 'u-nurse-a', 'viewRecord', 'p-102',
      {'purposeOfUse': 'emergency', 'trustedDevice': true, 'mfa': true, 'stalePolicy': true},
      true, 'stale-fallback-emergency');
  decisionCase('TC15', 'u-nurse-a', 'viewRecord', 'p-102',
      {'purposeOfUse': 'treatment', 'trustedDevice': true, 'mfa': true, 'stalePolicy': true},
      false, 'forbid-expired-policy');
  decisionCase('TC16', 'u-nurse-a', 'viewRecord', 'p-102',
      {'purposeOfUse': 'treatment', 'trustedDevice': true, 'mfa': true, 'inactive': true},
      false, 'forbid-inactive-user');
  // TC17 / TC18 are search vectors.
  test('TC17 search: nurse care-team scope', () {
    final results = engine.resourceSearch(
      userId: 'u-nurse-a',
      action: 'viewRecord',
      ctx: ctx({'purposeOfUse': 'treatment', 'trustedDevice': true, 'mfa': true}),
    );
    expect(results, ['p-102', 'p-118']);
  });
  test('TC18 search: biller scope', () {
    final results = engine.resourceSearch(
      userId: 'u-billing',
      action: 'viewRecord',
      ctx: ctx({'purposeOfUse': 'billing', 'trustedDevice': true, 'mfa': true}),
    );
    expect(results, ['p-102']);
  });
}

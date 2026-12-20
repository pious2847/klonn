import 'authz_models.dart';

/// The reference authorization engine — semantics identical to
/// `research/spikes/pdp_spike.py` (18/18 vectors). Forbids are evaluated
/// first and any forbid wins; otherwise at least one permit is required;
/// the default is deny.
class AuthzEngine {
  static const int defaultNow = 1765948800; // fixed clock matching the vectors

  final Map<String, AuthzUser> users;
  final Map<String, AuthzPatient> patients;

  /// Safety policies that a facility can never switch off, even if a direct
  /// database write or a caller tries to disable them.
  static const Set<String> criticalPolicies = {
    'forbid-cross-tenant',
    'forbid-untrusted-device',
    'forbid-inactive-user',
    'forbid-expired-policy',
    'forbid-sensitive-no-mfa',
    'forbid-billing-behavioral',
    'forbid-facility-mismatch',
    'perm-emergency-breakglass',
  };

  /// Facility-disabled policy ids. Empty by default, so every reference vector
  /// evaluates exactly as before. Critical safety policies are never disabled.
  Set<String> disabledPolicies;

  AuthzEngine({
    required this.users,
    required this.patients,
    Set<String>? disabledPolicies,
  }) : disabledPolicies = Set<String>.unmodifiable(
            (disabledPolicies ?? const <String>{})
                .where((id) => !criticalPolicies.contains(id)));

  void setDisabledPolicies(Set<String> ids) {
    disabledPolicies = Set<String>.unmodifiable(
        ids.where((id) => !criticalPolicies.contains(id)));
  }

  bool _active(String policyId) => !disabledPolicies.contains(policyId);

  /// Sample graph = exactly the data in test-cases.json, so the same vectors
  /// can be run against this Dart engine.
  factory AuthzEngine.sample() {
    return AuthzEngine(
      users: const {
        'u-nurse-a': AuthzUser(id: 'u-nurse-a', roleTemplate: 'nurse', facility: 'fac-a', org: 'org-1', careTeam: ['p-102', 'p-118']),
        'u-doc-a': AuthzUser(id: 'u-doc-a', roleTemplate: 'physician', facility: 'fac-a', org: 'org-1', careTeam: ['p-102']),
        'u-billing': AuthzUser(id: 'u-billing', roleTemplate: 'biller', facility: 'fac-a', org: 'org-1'),
        'u-director': AuthzUser(id: 'u-director', roleTemplate: 'facility_director', facility: 'fac-a', org: 'org-1', directorOf: 'fac-a'),
        'u-nurse-b': AuthzUser(id: 'u-nurse-b', roleTemplate: 'nurse', facility: 'fac-b', org: 'org-1'),
        'u-other-org': AuthzUser(id: 'u-other-org', roleTemplate: 'physician', facility: 'fac-b', org: 'org-1', careTeam: []),
        'u-lab-a': AuthzUser(id: 'u-lab-a', roleTemplate: 'lab_scientist', facility: 'fac-a', org: 'org-1', careTeam: ['p-102', 'p-118']),
      },
      patients: const {
        'p-102': AuthzPatient(id: 'p-102', facility: 'fac-a', org: 'org-1', sensitivity: 'normal', careTeam: ['u-nurse-a', 'u-doc-a']),
        'p-118': AuthzPatient(id: 'p-118', facility: 'fac-a', org: 'org-1', sensitivity: 'behavioral_health', careTeam: ['u-nurse-a']),
        'p-204': AuthzPatient(id: 'p-204', facility: 'fac-b', org: 'org-1', sensitivity: 'normal', careTeam: []),
        'p-301': AuthzPatient(id: 'p-301', facility: 'fac-c', org: 'org-2', sensitivity: 'normal', careTeam: ['u-nurse-b']),
      },
    );
  }

  static bool _bgValid(BreakGlass? bg, String patientId, int now) {
    return bg != null &&
        bg.resourceId == patientId &&
        bg.expiresAt > now &&
        bg.mfaVerified;
  }

  static const _clinicalRoles = {'nurse', 'physician', 'lab_scientist', 'pharmacist'};

  /// Evaluate a policy decision. Mirrors pdp_spike.evaluate().
  AuthzDecision evaluate({
    required String userId,
    required String action, // viewRecord | viewSensitive | viewFacilityMetadata
    String? patientId,
    AuthzContext ctx = const AuthzContext(),
    String? facility,
  }) {
    final rawUser = users[userId];
    final now = ctx.now ?? defaultNow;
    // The test vectors express deactivation via ctx['inactive']; honour it the
    // same way the reference PDP's effective_user() does.
    final user = (rawUser != null && ctx.inactive && rawUser.active)
        ? AuthzUser(
            id: rawUser.id,
            roleTemplate: rawUser.roleTemplate,
            facility: rawUser.facility,
            org: rawUser.org,
            active: false,
            careTeam: rawUser.careTeam,
            directorOf: rawUser.directorOf,
          )
        : rawUser;
    final patient = patientId == null ? null : patients[patientId];

    // ---- EVALUATE FORBIDS FIRST (explicit deny always overrides permit) ----
    if (patient != null &&
        user != null &&
        user.org != patient.org &&
        _active('forbid-cross-tenant')) {
      return const AuthzDecision(false, 'forbid-cross-tenant', 'Cross-tenant access is never permitted');
    }
    if (!ctx.trustedDevice && _active('forbid-untrusted-device')) {
      return const AuthzDecision(false, 'forbid-untrusted-device', 'Untrusted device');
    }
    if (user != null && !user.active && _active('forbid-inactive-user')) {
      return const AuthzDecision(false, 'forbid-inactive-user', 'User is not active');
    }
    if (ctx.stalePolicy &&
        ctx.purposeOfUse != 'emergency' &&
        _active('forbid-expired-policy')) {
      return const AuthzDecision(false, 'forbid-expired-policy', 'Policy snapshot is stale — emergency only');
    }
    if (action == 'viewSensitive' && !ctx.mfa && _active('forbid-sensitive-no-mfa')) {
      return const AuthzDecision(false, 'forbid-sensitive-no-mfa', 'Sensitive field requires MFA');
    }
    if (patient != null &&
        ctx.purposeOfUse == 'billing' &&
        patient.sensitivity == 'behavioral_health' &&
        _active('forbid-billing-behavioral')) {
      return const AuthzDecision(false, 'forbid-billing-behavioral', 'Behavioral health records are not billable');
    }
    if (patient != null &&
        user != null &&
        user.facility != patient.facility &&
        !_bgValid(ctx.breakGlass, patientId!, now) &&
        _active('forbid-facility-mismatch')) {
      return const AuthzDecision(false, 'forbid-facility-mismatch', 'Facility mismatch — not on this care team');
    }

    // ---- PERMITS ----
    if (user != null &&
        action == 'viewFacilityMetadata' &&
        _active('perm-facility-metadata')) {
      if (user.directorOf == facility && user.active) {
        return const AuthzDecision(true, 'perm-facility-metadata', 'Facility director metadata');
      }
    }

    if (patient == null) {
      return const AuthzDecision(false, 'implicit-deny', 'Default deny');
    }

    if (action == 'viewRecord' ||
        action == 'viewSensitive' ||
        action == 'writePlan' ||
        action == 'writeSpecimen' ||
        action == 'writeVault' ||
        action == 'writePharmacy' ||
        action == 'writeOrder') {
      // Break-glass permit (scoped, expired-checked, MFA, within tenant)
      if (_bgValid(ctx.breakGlass, patientId!, now) &&
          ctx.purposeOfUse == 'emergency' &&
          _active('perm-emergency-breakglass')) {
        return const AuthzDecision(true, 'perm-emergency-breakglass', 'Emergency break-glass granted');
      }

      // Stale policy fallback: only emergency is allowed while offline-stale
      if (ctx.stalePolicy) {
        if (ctx.purposeOfUse == 'emergency') {
          return const AuthzDecision(true, 'stale-fallback-emergency', 'Stale policy emergency fallback');
        }
        if (_active('forbid-expired-policy')) {
          return const AuthzDecision(false, 'forbid-expired-policy', 'Policy snapshot is stale — emergency only');
        }
      }

      if (user != null &&
          user.active &&
          _clinicalRoles.contains(user.roleTemplate) &&
          ctx.purposeOfUse == 'treatment' &&
          user.careTeam.contains(patientId)) {
        if ((action == 'viewSensitive' ||
            action == 'writePlan' ||
            action == 'writeVault') &&
            !{'nurse', 'physician'}.contains(user.roleTemplate)) {
          return const AuthzDecision(false, 'implicit-deny', 'Default deny');
        }
        if (action == 'writePharmacy' &&
            !{'nurse', 'physician', 'pharmacist'}.contains(user.roleTemplate)) {
          return const AuthzDecision(false, 'implicit-deny', 'Default deny');
        }
        if (action == 'writeOrder' &&
            !{'nurse', 'physician'}.contains(user.roleTemplate)) {
          return const AuthzDecision(false, 'implicit-deny', 'Default deny');
        }
        final decision = switch (action) {
          'viewRecord' => const AuthzDecision(
              true, 'perm-treatment-record', 'Care-team treatment access'),
          'viewSensitive' => const AuthzDecision(
              true, 'perm-treatment-sensitive', 'Care-team sensitive access'),
          'writePlan' => const AuthzDecision(
              true, 'perm-treatment-plan-write', 'Care-team plan write access'),
          'writeVault' => const AuthzDecision(
              true, 'perm-treatment-vault-write', 'Care-team vault write access'),
          'writePharmacy' => const AuthzDecision(
              true, 'perm-treatment-pharmacy-write', 'Care-team pharmacy write access'),
          'writeOrder' => const AuthzDecision(
              true, 'perm-treatment-order-write', 'Care-team order write access'),
          _ => const AuthzDecision(
              true, 'perm-treatment-specimen-write', 'Care-team specimen write access'),
        };
        if (_active(decision.policyId)) return decision;
      }

      // Billing may view the record (not sensitive) for coding, same org,
      // non-behavioral (behavioral already forbidden above).
      if (user != null &&
          user.roleTemplate == 'biller' &&
          ctx.purposeOfUse == 'billing' &&
          action == 'viewRecord' &&
          user.org == patient.org &&
          _active('perm-billing-record')) {
        return const AuthzDecision(true, 'perm-billing-record', 'Billing record access');
      }
    }

    return const AuthzDecision(false, 'implicit-deny', 'Default deny');
  }

  /// Row-level visibility: which records survive policy evaluation.
  List<String> resourceSearch({
    required String userId,
    required String action,
    AuthzContext ctx = const AuthzContext(),
  }) {
    final visible = <String>[];
    for (final pid in patients.keys) {
      final d = evaluate(userId: userId, action: action, patientId: pid, ctx: ctx);
      if (d.allowed) visible.add(pid);
    }
    return visible;
  }

  /// Evaluate every patient for the current context and partition them.
  AuthzSearchResult partition({
    required String userId,
    required String action,
    AuthzContext ctx = const AuthzContext(),
  }) {
    final yes = <String>[];
    final no = <String>[];
    for (final pid in patients.keys) {
      final d = evaluate(userId: userId, action: action, patientId: pid, ctx: ctx);
      (d.allowed ? yes : no).add(pid);
    }
    return AuthzSearchResult(yes, no);
  }
}

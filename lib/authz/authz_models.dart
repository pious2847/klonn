// Authorization models — a faithful port of research/spikes/pdp_spike.py.
//
// Two engines, one decision:
//   1. the relationship graph (who is on the care team, which facility a
//      record belongs to) supplies record scope;
//   2. the policy rules (forbid always wins, default deny) supply the
//      conditions and the human-readable reason.
//
// The Dart engine here is the reference implementation used by the Flutter UI.
// In production Cedar + OpenFGA replace the evaluator but the decision shape
// (allowed + policyId + reason) stays identical.

/// The shared scope value object used by authorization, queries and UI.
/// One definition of "my ward", "my department" and "my hospital".
class ScopeContext {
  final String orgId;
  final String facilityId;
  final String? divisionId;
  final String? departmentId;
  final String? unitId;
  final String? patientId;

  const ScopeContext({
    required this.orgId,
    required this.facilityId,
    this.divisionId,
    this.departmentId,
    this.unitId,
    this.patientId,
  });

  ScopeContext copyWith({
    String? orgId,
    String? facilityId,
    String? divisionId,
    String? departmentId,
    String? unitId,
    String? patientId,
  }) {
    return ScopeContext(
      orgId: orgId ?? this.orgId,
      facilityId: facilityId ?? this.facilityId,
      divisionId: divisionId ?? this.divisionId,
      departmentId: departmentId ?? this.departmentId,
      unitId: unitId ?? this.unitId,
      patientId: patientId ?? this.patientId,
    );
  }
}

/// A user in the authorization graph. Identifiers mirror test-cases.json.
class AuthzUser {
  final String id;
  final String roleTemplate; // nurse | physician | biller | facility_director | lab_scientist | pharmacist
  final String facility; // facility the user works at
  final String org; // tenant
  final bool active;
  final List<String> careTeam; // patient ids this user is on the care team for
  final String? directorOf; // facility this user directs, if any

  // Organisational scope. Empty units means "legacy user" — no unit-level
  // restriction is applied, so the validated reference vectors are unchanged.
  final String? employeeId;
  final String? department;
  final List<String> units;
  final List<String> positions;
  final List<String> delegatedUnits;

  const AuthzUser({
    required this.id,
    required this.roleTemplate,
    required this.facility,
    required this.org,
    this.active = true,
    this.careTeam = const [],
    this.directorOf,
    this.employeeId,
    this.department,
    this.units = const [],
    this.positions = const [],
    this.delegatedUnits = const [],
  });
}

/// A patient record in the authorization graph.
class AuthzPatient {
  final String id;
  final String facility;
  final String org;
  final String sensitivity; // normal | behavioral_health
  final List<String> careTeam; // user ids on the care team
  final String? unitId;
  final String? departmentId;

  const AuthzPatient({
    required this.id,
    required this.facility,
    required this.org,
    this.sensitivity = 'normal',
    this.careTeam = const [],
    this.unitId,
    this.departmentId,
  });
}

/// Context supplied with a decision request (the AuthZEN-shaped envelope).
class AuthzContext {
  final String purposeOfUse; // treatment | billing | administration | emergency
  final bool trustedDevice;
  final bool mfa;
  final bool stalePolicy;
  final bool inactive; // deactivation expressed as a context override (test vectors)
  final int? now; // unix seconds; null -> engine default
  final BreakGlass? breakGlass;
  final ScopeContext? scope;

  const AuthzContext({
    this.purposeOfUse = 'treatment',
    this.trustedDevice = true,
    this.mfa = true,
    this.stalePolicy = false,
    this.inactive = false,
    this.now,
    this.breakGlass,
    this.scope,
  });

  String? get unitId => scope?.unitId;
  String? get departmentId => scope?.departmentId;

  AuthzContext copyWith({
    String? purposeOfUse,
    bool? trustedDevice,
    bool? mfa,
    bool? stalePolicy,
    bool? inactive,
    int? now,
    BreakGlass? breakGlass,
    ScopeContext? scope,
  }) {
    return AuthzContext(
      purposeOfUse: purposeOfUse ?? this.purposeOfUse,
      trustedDevice: trustedDevice ?? this.trustedDevice,
      mfa: mfa ?? this.mfa,
      stalePolicy: stalePolicy ?? this.stalePolicy,
      inactive: inactive ?? this.inactive,
      now: now ?? this.now,
      breakGlass: breakGlass ?? this.breakGlass,
      scope: scope ?? this.scope,
    );
  }
}

/// A time-limited emergency grant (break-glass). Scoped to one patient and
/// bounded in time; never crosses a tenant boundary.
class BreakGlass {
  final String resourceId;
  final int expiresAt;
  final bool mfaVerified;
  final String reason;

  const BreakGlass({
    required this.resourceId,
    required this.expiresAt,
    required this.mfaVerified,
    required this.reason,
  });
}

/// The decision returned to the UI and written to the audit log.
class AuthzDecision {
  final bool allowed;
  final String policyId;
  final String reason; // human-readable, shown in the UI/audit

  const AuthzDecision(this.allowed, this.policyId, this.reason);
}

/// Result of a row-level search: which records survive policy evaluation.
class AuthzSearchResult {
  final List<String> visibleIds;
  final List<String> deniedIds;
  const AuthzSearchResult(this.visibleIds, this.deniedIds);
}

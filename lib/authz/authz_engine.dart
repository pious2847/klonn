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
    'forbid-unit-mismatch',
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
         (disabledPolicies ?? const <String>{}).where(
           (id) => !criticalPolicies.contains(id),
         ),
       );

  void setDisabledPolicies(Set<String> ids) {
    disabledPolicies = Set<String>.unmodifiable(
      ids.where((id) => !criticalPolicies.contains(id)),
    );
  }

  /// Hydrate the live organisation spine into the decision graph. Employee IDs
  /// carry their active units, positions and delegated units from
  /// `OrganisationRepository.authzUsers()`, so a transfer or delegation changes
  /// decisions on the next evaluation. Sample identities that are not in the
  /// live employee table are preserved for the reference policy vectors.
  void hydrateUsers(Map<String, AuthzUser> live) {
    users.addAll(live);
  }

  bool _active(String policyId) => !disabledPolicies.contains(policyId);

  /// Sample graph = exactly the data in test-cases.json, so the same vectors
  /// can be run against this Dart engine.
  factory AuthzEngine.sample() {
    return AuthzEngine(
      // Mutable so the live organisation spine can be hydrated into it.
      users: {
        'u-nurse-a': AuthzUser(
          id: 'u-nurse-a',
          roleTemplate: 'nurse',
          facility: 'fac-a',
          org: 'org-1',
          careTeam: ['p-102', 'p-118'],
        ),
        'u-doc-a': AuthzUser(
          id: 'u-doc-a',
          roleTemplate: 'physician',
          facility: 'fac-a',
          org: 'org-1',
          careTeam: ['p-102'],
        ),
        'u-billing': AuthzUser(
          id: 'u-billing',
          roleTemplate: 'biller',
          facility: 'fac-a',
          org: 'org-1',
        ),
        'u-director': AuthzUser(
          id: 'u-director',
          roleTemplate: 'facility_director',
          facility: 'fac-a',
          org: 'org-1',
          directorOf: 'fac-a',
        ),
        'u-nurse-b': AuthzUser(
          id: 'u-nurse-b',
          roleTemplate: 'nurse',
          facility: 'fac-b',
          org: 'org-1',
        ),
        'u-other-org': AuthzUser(
          id: 'u-other-org',
          roleTemplate: 'physician',
          facility: 'fac-b',
          org: 'org-1',
          careTeam: [],
        ),
        'u-lab-a': AuthzUser(
          id: 'u-lab-a',
          roleTemplate: 'lab_scientist',
          facility: 'fac-a',
          org: 'org-1',
          careTeam: ['p-102', 'p-118'],
        ),
      },
      patients: const {
        'p-102': AuthzPatient(
          id: 'p-102',
          facility: 'fac-a',
          org: 'org-1',
          sensitivity: 'normal',
          careTeam: ['u-nurse-a', 'u-doc-a'],
        ),
        'p-118': AuthzPatient(
          id: 'p-118',
          facility: 'fac-a',
          org: 'org-1',
          sensitivity: 'behavioral_health',
          careTeam: ['u-nurse-a'],
        ),
        'p-204': AuthzPatient(
          id: 'p-204',
          facility: 'fac-b',
          org: 'org-1',
          sensitivity: 'normal',
          careTeam: [],
        ),
        'p-301': AuthzPatient(
          id: 'p-301',
          facility: 'fac-c',
          org: 'org-2',
          sensitivity: 'normal',
          careTeam: ['u-nurse-b'],
        ),
      },
    );
  }

  static bool _bgValid(BreakGlass? bg, String patientId, int now) {
    return bg != null &&
        bg.resourceId == patientId &&
        bg.expiresAt > now &&
        bg.mfaVerified;
  }

  static const _clinicalRoles = {
    'nurse',
    'physician',
    'lab_scientist',
    'pharmacist',
  };

  /// A unit manager is an active in-charge position in that unit, an explicit
  /// delegation during leave, or a facility director. A senior clinician is
  /// not automatically a manager of the ward where they treat patients.
  /// Public view of the unit-manager rule so UI entitlement derivation and
  /// policy decisions agree on who manages a unit.
  static bool isUnitManager(AuthzUser user, String unitId, String facilityId) =>
      _isUnitManager(user, unitId, facilityId);

  static bool _isUnitManager(AuthzUser user, String unitId, String facilityId) {
    final isDirector =
        user.roleTemplate == 'facility_director' &&
        user.directorOf == facilityId;
    if (!isDirector &&
        !user.units.contains(unitId) &&
        !user.delegatedUnits.contains(unitId)) {
      return false;
    }
    if (isDirector || user.delegatedUnits.contains(unitId)) return true;
    return user.positions.any((position) {
      final code = position.toUpperCase();
      return code.contains('IN-CHARGE') ||
          code.endsWith('-IC') ||
          code == 'WARD_MANAGER';
    });
  }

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
            employeeId: rawUser.employeeId,
            department: rawUser.department,
            units: rawUser.units,
            positions: rawUser.positions,
            delegatedUnits: rawUser.delegatedUnits,
          )
        : rawUser;
    final patient = patientId == null ? null : patients[patientId];

    // ---- EVALUATE FORBIDS FIRST (explicit deny always overrides permit) ----
    if (patient != null &&
        user != null &&
        user.org != patient.org &&
        _active('forbid-cross-tenant')) {
      return const AuthzDecision(
        false,
        'forbid-cross-tenant',
        'Cross-tenant access is never permitted',
      );
    }
    if (!ctx.trustedDevice && _active('forbid-untrusted-device')) {
      return const AuthzDecision(
        false,
        'forbid-untrusted-device',
        'Untrusted device',
      );
    }
    if (user != null && !user.active && _active('forbid-inactive-user')) {
      return const AuthzDecision(
        false,
        'forbid-inactive-user',
        'User is not active',
      );
    }
    if (ctx.stalePolicy &&
        ctx.purposeOfUse != 'emergency' &&
        _active('forbid-expired-policy')) {
      return const AuthzDecision(
        false,
        'forbid-expired-policy',
        'Policy snapshot is stale — emergency only',
      );
    }
    if (action == 'viewSensitive' &&
        !ctx.mfa &&
        _active('forbid-sensitive-no-mfa')) {
      return const AuthzDecision(
        false,
        'forbid-sensitive-no-mfa',
        'Sensitive field requires MFA',
      );
    }
    if (patient != null &&
        ctx.purposeOfUse == 'billing' &&
        patient.sensitivity == 'behavioral_health' &&
        _active('forbid-billing-behavioral')) {
      return const AuthzDecision(
        false,
        'forbid-billing-behavioral',
        'Behavioral health records are not billable',
      );
    }
    if (patient != null &&
        user != null &&
        user.facility != patient.facility &&
        !_bgValid(ctx.breakGlass, patientId!, now) &&
        _active('forbid-facility-mismatch')) {
      return const AuthzDecision(
        false,
        'forbid-facility-mismatch',
        'Facility mismatch — not on this care team',
      );
    }

    // A scoped user may not reach a patient in a different unit through a
    // back door. Care team and valid break-glass still win: clinical authority
    // is deliberately separate from the administrative reporting line.
    if (patient != null &&
        user != null &&
        patient.unitId != null &&
        user.units.isNotEmpty &&
        !user.units.contains(patient.unitId) &&
        !user.careTeam.contains(patientId) &&
        !_bgValid(ctx.breakGlass, patientId!, now) &&
        _active('forbid-unit-mismatch')) {
      return const AuthzDecision(
        false,
        'forbid-unit-mismatch',
        'Patient belongs to another unit — not on the care team',
      );
    }

    // ---- PERMITS ----
    if (user != null &&
        action == 'viewFacilityMetadata' &&
        _active('perm-facility-metadata')) {
      if (user.directorOf == facility && user.active) {
        return const AuthzDecision(
          true,
          'perm-facility-metadata',
          'Facility director metadata',
        );
      }
    }

    // ---- UNIT-SCOPED PERMITS ----
    // No patient is required: these are worklist and roster actions.
    if (user != null && user.active && ctx.trustedDevice) {
      final unitId = ctx.scope?.unitId;
      if (unitId != null) {
        final facilityId = ctx.scope?.facilityId ?? user.facility;
        final inUnit = user.units.contains(unitId);
        final manages = _isUnitManager(user, unitId, facilityId);
        if (inUnit &&
            action == 'viewUnitRoster' &&
            _active('perm-unit-roster-view')) {
          return const AuthzDecision(
            true,
            'perm-unit-roster-view',
            'Unit roster access',
          );
        }
        if (inUnit &&
            _clinicalRoles.contains(user.roleTemplate) &&
            action == 'viewUnitPatients' &&
            _active('perm-unit-patients-view')) {
          return const AuthzDecision(
            true,
            'perm-unit-patients-view',
            'Unit patient list access',
          );
        }
        if (manages &&
            action == 'manageUnitStaff' &&
            _active('perm-unit-staff-manage')) {
          return const AuthzDecision(
            true,
            'perm-unit-staff-manage',
            'Unit manager staff access',
          );
        }
        if (manages &&
            action == 'writeShiftRoster' &&
            _active('perm-unit-roster-write')) {
          return const AuthzDecision(
            true,
            'perm-unit-roster-write',
            'Unit manager roster write',
          );
        }
      }
    }

    // Ledger posting is a finance act, not a clinical one. It comes from a
    // biller account, a held finance/cashier position, or a facility
    // directorship. Clinical staff do not gain it from seniority.
    if (user != null &&
        user.active &&
        ctx.trustedDevice &&
        action == 'postJournal' &&
        (user.roleTemplate == 'biller' ||
            user.roleTemplate == 'facility_director' ||
            user.positions.any((position) {
              final code = position.toUpperCase();
              return code.contains('FIN') ||
                  code.contains('ACCOUNT') ||
                  code.contains('CASHIER');
            })) &&
        _active('perm-finance-post')) {
      return const AuthzDecision(
        true,
        'perm-finance-post',
        'Approved finance authority for posting',
      );
    }

    // Procurement approval is a governance act, not a clinical one. It comes
    // from a held head/director position or a facility directorship.
    if (user != null &&
        user.active &&
        ctx.trustedDevice &&
        (action == 'approveRequisition' || action == 'manageOrganisation') &&
        (user.roleTemplate == 'facility_director' ||
            user.positions.any((position) {
              final code = position.toUpperCase();
              return code.contains('HEAD') || code.contains('DIRECTOR');
            })) &&
        _active('perm-procurement-approve')) {
      return AuthzDecision(
        true,
        action == 'manageOrganisation'
            ? 'perm-manage-organisation'
            : 'perm-procurement-approve',
        'Approved authority for governance',
      );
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
        action == 'writeOrder' ||
        action == 'writeNursing') {
      // Break-glass permit (scoped, expired-checked, MFA, within tenant)
      if (_bgValid(ctx.breakGlass, patientId!, now) &&
          ctx.purposeOfUse == 'emergency' &&
          _active('perm-emergency-breakglass')) {
        return const AuthzDecision(
          true,
          'perm-emergency-breakglass',
          'Emergency break-glass granted',
        );
      }

      // Stale policy fallback: only emergency is allowed while offline-stale
      if (ctx.stalePolicy) {
        if (ctx.purposeOfUse == 'emergency') {
          return const AuthzDecision(
            true,
            'stale-fallback-emergency',
            'Stale policy emergency fallback',
          );
        }
        if (_active('forbid-expired-policy')) {
          return const AuthzDecision(
            false,
            'forbid-expired-policy',
            'Policy snapshot is stale — emergency only',
          );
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
        if (action == 'writeNursing' &&
            !{'nurse', 'physician', 'midwife'}.contains(user.roleTemplate)) {
          return const AuthzDecision(false, 'implicit-deny', 'Default deny');
        }
        final decision = switch (action) {
          'viewRecord' => const AuthzDecision(
            true,
            'perm-treatment-record',
            'Care-team treatment access',
          ),
          'viewSensitive' => const AuthzDecision(
            true,
            'perm-treatment-sensitive',
            'Care-team sensitive access',
          ),
          'writePlan' => const AuthzDecision(
            true,
            'perm-treatment-plan-write',
            'Care-team plan write access',
          ),
          'writeVault' => const AuthzDecision(
            true,
            'perm-treatment-vault-write',
            'Care-team vault write access',
          ),
          'writePharmacy' => const AuthzDecision(
            true,
            'perm-treatment-pharmacy-write',
            'Care-team pharmacy write access',
          ),
          'writeOrder' => const AuthzDecision(
            true,
            'perm-treatment-order-write',
            'Care-team order write access',
          ),
          'writeNursing' => const AuthzDecision(
            true,
            'perm-treatment-nursing-write',
            'Care-team nursing write access',
          ),
          _ => const AuthzDecision(
            true,
            'perm-treatment-specimen-write',
            'Care-team specimen write access',
          ),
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
        return const AuthzDecision(
          true,
          'perm-billing-record',
          'Billing record access',
        );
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
      final d = evaluate(
        userId: userId,
        action: action,
        patientId: pid,
        ctx: ctx,
      );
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
      final d = evaluate(
        userId: userId,
        action: action,
        patientId: pid,
        ctx: ctx,
      );
      (d.allowed ? yes : no).add(pid);
    }
    return AuthzSearchResult(yes, no);
  }
}

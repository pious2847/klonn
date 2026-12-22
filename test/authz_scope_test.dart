import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/authz/authz_engine.dart';
import 'package:klonn/authz/authz_models.dart';

/// Organisational scope does not replace the validated two-engine model — it
/// adds ward-level relationships on top. These tests pin the new behaviour
/// while `authz_engine_test.dart` continues to pin the original 18 vectors.
void main() {
  AuthzEngine engine() => AuthzEngine(
        users: const {
          'ic': AuthzUser(
            id: 'ic', roleTemplate: 'nurse', facility: 'fac-a', org: 'org-1',
            employeeId: 'EMP-00045', units: ['unit-fmw'],
            positions: ['pos-fmw-ic'],
          ),
          'rn': AuthzUser(
            id: 'rn', roleTemplate: 'nurse', facility: 'fac-a', org: 'org-1',
            employeeId: 'EMP-00131', units: ['unit-fmw'],
            positions: ['pos-fmw-rn'],
          ),
          'aic': AuthzUser(
            id: 'aic', roleTemplate: 'nurse', facility: 'fac-a', org: 'org-1',
            employeeId: 'EMP-00088', units: ['unit-fmw'],
            positions: ['pos-fmw-aic'],
          ),
          'locum': AuthzUser(
            id: 'locum', roleTemplate: 'nurse', facility: 'fac-a', org: 'org-1',
            employeeId: 'EMP-00202', units: ['unit-icu'],
            delegatedUnits: ['unit-fmw'], positions: ['pos-fmw-rn'],
          ),
          'director': AuthzUser(
            id: 'director', roleTemplate: 'facility_director',
            facility: 'fac-a', org: 'org-1', directorOf: 'fac-a',
          ),
          'consultant': AuthzUser(
            id: 'consultant', roleTemplate: 'physician',
            facility: 'fac-a', org: 'org-1', units: ['unit-fmw'],
            careTeam: ['p-icu'],
          ),
        },
        patients: const {
          'p-fmw': AuthzPatient(
            id: 'p-fmw', facility: 'fac-a', org: 'org-1', unitId: 'unit-fmw',
            careTeam: ['ic', 'rn'],
          ),
          'p-icu': AuthzPatient(
            id: 'p-icu', facility: 'fac-a', org: 'org-1', unitId: 'unit-icu',
            careTeam: ['consultant'],
          ),
        },
      );

  AuthzContext ctx(String unitId) => AuthzContext(
        purposeOfUse: 'treatment',
        trustedDevice: true,
        mfa: true,
        scope: ScopeContext(
          orgId: 'org-1',
          facilityId: 'fac-a',
          unitId: unitId,
        ),
      );

  test('a scoped user cannot reach a patient in another unit', () {
    final d = engine().evaluate(
      userId: 'rn',
      action: 'viewRecord',
      patientId: 'p-icu',
      ctx: ctx('unit-fmw'),
    );
    expect([d.allowed, d.policyId], [false, 'forbid-unit-mismatch']);
  });

  test('care team overrides the unit boundary for clinical authority', () {
    final d = engine().evaluate(
      userId: 'consultant',
      action: 'viewRecord',
      patientId: 'p-icu',
      ctx: ctx('unit-fmw'),
    );
    expect([d.allowed, d.policyId], [true, 'perm-treatment-record']);
  });

  test('the unit forbid cannot be disabled by a facility', () {
    final e = engine();
    e.setDisabledPolicies(const {'forbid-unit-mismatch'});
    final d = e.evaluate(
      userId: 'rn',
      action: 'viewRecord',
      patientId: 'p-icu',
      ctx: ctx('unit-fmw'),
    );
    expect(d.allowed, isFalse);
  });

  test('in-charge manages staff and rosters, assistant does not', () {
    final e = engine();
    final inCharge = e.evaluate(
      userId: 'ic', action: 'manageUnitStaff', ctx: ctx('unit-fmw'));
    expect([inCharge.allowed, inCharge.policyId],
        [true, 'perm-unit-staff-manage']);

    final roster = e.evaluate(
      userId: 'ic', action: 'writeShiftRoster', ctx: ctx('unit-fmw'));
    expect(roster.policyId, 'perm-unit-roster-write');

    final assistant = e.evaluate(
      userId: 'aic', action: 'manageUnitStaff', ctx: ctx('unit-fmw'));
    expect(assistant.allowed, isFalse);
  });

  test('delegation and facility directorship grant scoped management', () {
    final e = engine();
    final locum = e.evaluate(
      userId: 'locum', action: 'manageUnitStaff', ctx: ctx('unit-fmw'));
    expect(locum.policyId, 'perm-unit-staff-manage');

    final director = e.evaluate(
      userId: 'director', action: 'writeShiftRoster', ctx: ctx('unit-fmw'));
    expect(director.policyId, 'perm-unit-roster-write');
  });

  test('organisation configuration requires a governance position', () {
    final e = engine();
    final director = e.evaluate(
      userId: 'director',
      action: 'manageOrganisation',
      ctx: const AuthzContext(trustedDevice: true, mfa: true),
    );
    expect(director.policyId, 'perm-manage-organisation');

    final nurse = e.evaluate(
      userId: 'rn',
      action: 'manageOrganisation',
      ctx: const AuthzContext(trustedDevice: true, mfa: true),
    );
    expect(nurse.allowed, isFalse);
  });

  test('roster and patient worklists are unit scoped', () {
    final e = engine();
    final own = e.evaluate(
      userId: 'rn', action: 'viewUnitRoster', ctx: ctx('unit-fmw'));
    expect(own.policyId, 'perm-unit-roster-view');

    final patients = e.evaluate(
      userId: 'rn', action: 'viewUnitPatients', ctx: ctx('unit-fmw'));
    expect(patients.policyId, 'perm-unit-patients-view');

    final other = e.evaluate(
      userId: 'rn', action: 'viewUnitRoster', ctx: ctx('unit-icu'));
    expect(other.allowed, isFalse);
  });
}

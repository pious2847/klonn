import '../authz/authz_engine.dart';
import '../authz/authz_models.dart';
import 'nav_catalog.dart';

/// Derives the *visible menu* for an employee from their live organisational
/// assignment — job title, configured unit type, held position and delegation.
///
/// This is job responsibility, NOT a permission grant. Every read and write
/// still goes through [AuthzEngine.evaluate]; the menu simply avoids offering
/// a workstation capabilities the incumbent has no legitimate remit for. A
/// transfer or delegation therefore changes both what the person can do and
/// what the rail offers, without editing any role profile.
///
/// Everything here is keyed on configured `units.unit_type` and position
/// codes, never on hardcoded ward or department names, so a facility can add
/// its own units without a code change.

/// Always available on a workstation: the landing page, patient directory and
/// local preferences. Directory visibility does not grant chart access.
const _baseline = <String>{'dashboard', 'patients', 'settings'};

/// Service lines derived from the employee's job title (role template).
const _byRoleTemplate = <String, Set<String>>{
  // Professional identity supplies the clinical record and ordering tools;
  // the configured unit type below decides which operational worklists appear,
  // so a rotation or transfer visibly changes the menu.
  'physician': {
    'chart',
    'triage',
    'orders',
    'careplans',
    'vault',
    'conflicts',
    'audit',
  },
  'nurse': {
    'chart',
    'triage',
    'careplans',
    'roster',
    'vault',
  },
  'lab_scientist': {'chart', 'results', 'lims', 'vault'},
  'pharmacist': {'chart', 'pharmacy', 'meds', 'results', 'lims', 'vault'},
  'biller': {'billing', 'finance-ledger'},
  'facility_director': {
    'chart',
    'triage',
    'ward',
    'adt',
    'orders',
    'meds',
    'nursing',
    'careplans',
    'lims',
    'results',
    'pharmacy',
    'roster',
    'organisation',
    'org-setup',
    'facilities',
    'procurement',
    'billing',
    'finance-ledger',
    'vault',
    'conflicts',
    'governance',
    'executive',
    'authz',
    'users',
    'audit',
    'continuity',
    'sync',
    'sync-transport',
  },
};

/// Service lines derived from the configured `units.unit_type` of an active
/// assignment. Adding a new unit of an existing type needs no code change.
const _byUnitType = <String, Set<String>>{
  'ward': {'ward', 'adt', 'nursing', 'meds', 'lims', 'results', 'roster'},
  'icu': {'ward', 'adt', 'nursing', 'meds', 'lims', 'results'},
  'maternity': {'ward', 'adt', 'nursing', 'meds', 'lims', 'results'},
  'emergency': {'triage', 'ward', 'adt', 'nursing', 'meds', 'lims', 'results'},
  'theatre': {'ward', 'adt', 'orders', 'nursing', 'meds', 'lims', 'results'},
  'clinic': {'triage', 'adt', 'chart', 'orders', 'meds', 'lims', 'results'},
  'laboratory': {'lims', 'results'},
  'pharmacy': {'pharmacy', 'meds'},
  'office': <String>{},
};

/// Unit leadership worklist — shown to an in-charge position, an acting
/// in-charge delegation, or a facility director.
const _unitLeadership = <String>{
  'roster',
  'organisation',
  'facilities',
  'procurement',
  'governance',
  'conflicts',
  'audit',
};

/// Hospital-wide governance worklist — shown to a held head/director position.
const _governanceLeadership = <String>{
  'org-setup',
  'executive',
  'authz',
  'users',
  'continuity',
  'sync',
  'sync-transport',
};

const _financeWork = <String>{'billing', 'finance-ledger'};

bool _isManagerPosition(String position) {
  final code = position.toUpperCase();
  return code.contains('IN-CHARGE') ||
      code.endsWith('-IC') ||
      code == 'WARD_MANAGER';
}

bool _isHeadPosition(String position) {
  final code = position.toUpperCase();
  return code.contains('HEAD') ||
      code.contains('DIRECTOR') ||
      code.contains('MANAGER');
}

bool _isFinancePosition(String position) {
  final code = position.toUpperCase();
  return code.contains('FIN') ||
      code.contains('ACCOUNT') ||
      code.contains('CASHIER');
}

/// Returns the ordered page ids that the live [user]'s assignment entitles
/// them to see in the rail. [unitTypes] maps configured unit ids to their
/// `unit_type`; when a unit is not yet loaded, role-template and position
/// signals still apply.
List<String> navForAssignment(
  AuthzUser user, {
  Map<String, String> unitTypes = const {},
}) {
  final allowed = <String>{..._baseline};
  allowed.addAll(_byRoleTemplate[user.roleTemplate] ?? const <String>{});

  void addUnitSignals(String unitId) {
    final type = unitTypes[unitId]?.toLowerCase();
    if (type != null) allowed.addAll(_byUnitType[type] ?? const <String>{});
  }

  for (final unitId in user.units) {
    addUnitSignals(unitId);
  }
  // A delegated acting in-charge gains the manager worklist and the unit's
  // clinical worklist even though their substantive position is not in-charge.
  for (final unitId in user.delegatedUnits) {
    addUnitSignals(unitId);
    allowed.addAll(_unitLeadership);
  }

  final managesAUnit = user.units.isNotEmpty || user.delegatedUnits.isNotEmpty;
  if (managesAUnit && user.positions.any(_isManagerPosition)) {
    allowed.addAll(_unitLeadership);
  }
  if (user.positions.any(_isHeadPosition) ||
      (user.directorOf != null && user.directorOf!.isNotEmpty)) {
    allowed.addAll(_unitLeadership);
    allowed.addAll(_governanceLeadership);
  }
  if (user.roleTemplate == 'biller' ||
      user.positions.any(_isFinancePosition)) {
    allowed.addAll(_financeWork);
  }
  if (user.roleTemplate == 'facility_director') {
    allowed.addAll(_unitLeadership);
    allowed.addAll(_governanceLeadership);
    allowed.addAll(_financeWork);
  }

  return kNavItems
      .where((item) => allowed.contains(item.id))
      .map((item) => item.id)
      .toList(growable: false);
}

/// Whether this user's live assignment gives them unit-management authority
/// over [unitId]. Mirrors [AuthzEngine.isUnitManager] so the rail's leadership
/// items and the write decisions never diverge.
bool managesUnit(AuthzUser user, String unitId, String facilityId) =>
    AuthzEngine.isUnitManager(user, unitId, facilityId);

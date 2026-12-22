import 'package:flutter/material.dart';

import 'models.dart';

/// Navigation groups follow the way a hospital actually operates, not the
/// internal package layout. A clinical workstation opens on care delivery;
/// workforce, finance and governance are separate service lines even though a
/// district hospital may put several of them on one physical workstation.
class NavGroups {
  static const care = 'Care Delivery';
  static const operations = 'Workforce & Facilities';
  static const finance = 'Finance';
  static const governance = 'Governance & System';

  static const order = [care, operations, finance, governance];
}

/// The full navigation catalogue. All existing page ids are preserved so
/// saved preferences and deep links from earlier builds keep working.
const List<NavItem> kNavItems = [
  // ---- Care delivery ----
  NavItem(
    id: 'dashboard',
    label: 'Command Center',
    icon: Icons.dashboard_outlined,
    group: NavGroups.care,
  ),
  NavItem(
    id: 'patients',
    label: 'Patients',
    icon: Icons.people_alt_outlined,
    group: NavGroups.care,
  ),
  NavItem(
    id: 'chart',
    label: 'Patient Chart',
    icon: Icons.folder_shared_outlined,
    group: NavGroups.care,
  ),
  NavItem(
    id: 'triage',
    label: 'Triage & Queue',
    icon: Icons.queue_play_next_outlined,
    group: NavGroups.care,
  ),
  NavItem(
    id: 'ward',
    label: 'Ward Board',
    icon: Icons.local_hospital_outlined,
    group: NavGroups.care,
  ),
  NavItem(
    id: 'adt',
    label: 'ADT / Bed Board',
    icon: Icons.king_bed_outlined,
    group: NavGroups.care,
  ),
  NavItem(
    id: 'orders',
    label: 'Orders (CPOE)',
    icon: Icons.edit_note_outlined,
    group: NavGroups.care,
  ),
  NavItem(
    id: 'meds',
    label: 'Medication Admin',
    icon: Icons.medication_outlined,
    group: NavGroups.care,
  ),
  NavItem(
    id: 'nursing',
    label: 'Nursing',
    icon: Icons.monitor_heart_outlined,
    group: NavGroups.care,
  ),
  NavItem(
    id: 'careplans',
    label: 'Care Plans',
    icon: Icons.folder_special_outlined,
    group: NavGroups.care,
  ),
  NavItem(
    id: 'lims',
    label: 'Specimens (LIMS)',
    icon: Icons.biotech_outlined,
    group: NavGroups.care,
  ),
  NavItem(
    id: 'results',
    label: 'Lab Results',
    icon: Icons.science_outlined,
    group: NavGroups.care,
    badge: '3',
  ),
  NavItem(
    id: 'pharmacy',
    label: 'Pharmacy',
    icon: Icons.local_pharmacy_outlined,
    group: NavGroups.care,
  ),

  // ---- Workforce & facilities ----
  NavItem(
    id: 'roster',
    label: 'Duty Roster',
    icon: Icons.calendar_month_outlined,
    group: NavGroups.operations,
  ),
  NavItem(
    id: 'organisation',
    label: 'Organisation',
    icon: Icons.account_tree_outlined,
    group: NavGroups.operations,
  ),
  NavItem(
    id: 'org-setup',
    label: 'Organisation setup',
    icon: Icons.settings_outlined,
    group: NavGroups.operations,
  ),
  NavItem(
    id: 'facilities',
    label: 'Facilities',
    icon: Icons.apartment_outlined,
    group: NavGroups.operations,
  ),
  NavItem(
    id: 'procurement',
    label: 'Procurement',
    icon: Icons.shopping_cart_outlined,
    group: NavGroups.operations,
  ),

  // ---- Finance ----
  NavItem(
    id: 'billing',
    label: 'Billing / Claims',
    icon: Icons.receipt_long_outlined,
    group: NavGroups.finance,
  ),
  NavItem(
    id: 'finance-ledger',
    label: 'Finance Ledger',
    icon: Icons.account_balance_outlined,
    group: NavGroups.finance,
  ),

  // ---- Governance & system ----
  NavItem(
    id: 'vault',
    label: 'Document Vault',
    icon: Icons.lock_outlined,
    group: NavGroups.governance,
  ),
  NavItem(
    id: 'conflicts',
    label: 'Conflict Review',
    icon: Icons.balance_outlined,
    group: NavGroups.governance,
    badge: '2',
    badgeSoft: true,
  ),
  NavItem(
    id: 'governance',
    label: 'Governance',
    icon: Icons.shield_outlined,
    group: NavGroups.governance,
  ),
  NavItem(
    id: 'executive',
    label: 'Executive Overview',
    icon: Icons.insights_outlined,
    group: NavGroups.governance,
  ),
  NavItem(
    id: 'authz',
    label: 'Access & Roles',
    icon: Icons.verified_user_outlined,
    group: NavGroups.governance,
  ),
  NavItem(
    id: 'users',
    label: 'Users & Access',
    icon: Icons.group_outlined,
    group: NavGroups.governance,
  ),
  NavItem(
    id: 'audit',
    label: 'Audit Log',
    icon: Icons.format_list_bulleted_outlined,
    group: NavGroups.governance,
  ),
  NavItem(
    id: 'continuity',
    label: 'Entitlement',
    icon: Icons.timelapse_outlined,
    group: NavGroups.governance,
  ),
  NavItem(
    id: 'sync',
    label: 'Sync & Nodes',
    icon: Icons.swap_horiz_outlined,
    group: NavGroups.governance,
  ),
  NavItem(
    id: 'sync-transport',
    label: 'Sync Transport',
    icon: Icons.bolt_outlined,
    group: NavGroups.governance,
  ),
  NavItem(
    id: 'settings',
    label: 'Settings',
    icon: Icons.tune_outlined,
    group: NavGroups.governance,
  ),
];

/// Common sets, composed into the role previews below. In a real facility the
/// set comes from the signed policy snapshot and the employee's active
/// assignment — these are the safe defaults for the demo workstation.
const _clinicalWork = <String>[
  'dashboard',
  'patients',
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
];

const _unitLeadership = <String>[
  'roster',
  'organisation',
  'facilities',
  'procurement',
  'governance',
];

const _systemBaseline = <String>['settings'];

/// Sample role previews for the workstation selector.
///
/// These are deliberately NOT permission grants: every write still goes
/// through the two-engine authorization decision. The point of narrowing the
/// lists is that a biller is not offered a CPOE screen and a nurse is not
/// offered the general ledger — a hospital workstation should not present
/// capabilities the incumbent has no legitimate job responsibility for.
const Map<String, RoleProfile> kRoles = {
  'physician': RoleProfile(
    id: 'physician',
    name: 'Dr. A. Kofi',
    initials: 'AK',
    role: 'Consultant · Medical Ward',
    authzUserId: 'u-doc-a',
    nav: [
      ..._clinicalWork,
      'vault',
      'conflicts',
      'audit',
      ..._systemBaseline,
    ],
    sensitive: true,
  ),
  'ward-in-charge': RoleProfile(
    id: 'ward-in-charge',
    name: 'Sr. M. Adjei',
    initials: 'MA',
    role: 'Ward In-Charge · Female Medical Ward',
    // Authority comes from the active in-charge assignment of this employee
    // (EMP-00045 → Female Medical Ward / Ward In-Charge), hydrated from the
    // organisation spine — not from a hardcoded role name.
    authzUserId: 'u-nurse-a',
    liveEmployeeId: 'EMP-00045',
    nav: [
      ..._clinicalWork,
      ..._unitLeadership,
      'vault',
      'conflicts',
      'audit',
      ..._systemBaseline,
    ],
    sensitive: true,
  ),
  'nurse': RoleProfile(
    id: 'nurse',
    name: 'Sr. A. Mensah',
    initials: 'AM',
    role: 'Staff Nurse · Female Medical Ward',
    authzUserId: 'u-nurse-a',
    nav: [
      'dashboard',
      'patients',
      'chart',
      'triage',
      'ward',
      'adt',
      'meds',
      'nursing',
      'careplans',
      'lims',
      'results',
      'roster',
      'vault',
      ..._systemBaseline,
    ],
    sensitive: true,
  ),
  'lab': RoleProfile(
    id: 'lab',
    name: 'S. Boateng',
    initials: 'SB',
    role: 'Laboratory Scientist',
    authzUserId: 'u-lab-a',
    nav: [
      'dashboard',
      'patients',
      'chart',
      'results',
      'lims',
      'vault',
      ..._systemBaseline,
    ],
    sensitive: true,
  ),
  'biller': RoleProfile(
    id: 'biller',
    name: 'K. Owusu',
    initials: 'KO',
    role: 'Biller · Accounts',
    authzUserId: 'u-billing',
    nav: [
      'dashboard',
      'patients',
      'billing',
      'finance-ledger',
      ..._systemBaseline,
    ],
    sensitive: false,
  ),
  'director': RoleProfile(
    id: 'director',
    name: 'Mrs. E. Danso',
    initials: 'ED',
    role: 'Facility Director',
    authzUserId: 'u-director',
    nav: [
      'dashboard',
      'ward',
      'adt',
      'organisation',
      'org-setup',
      'roster',
      'facilities',
      'procurement',
      'billing',
      'finance-ledger',
      'governance',
      'executive',
      'authz',
      'users',
      'audit',
      'continuity',
      'sync',
      'sync-transport',
      ..._systemBaseline,
    ],
    sensitive: false,
  ),
};

/// All page ids, used by the navigation smoke test to open every module even
/// though individual roles intentionally see a narrower set.
const List<String> kAllPageIds = [
  ..._clinicalWork,
  ..._unitLeadership,
  'org-setup',
  'billing',
  'finance-ledger',
  'vault',
  'conflicts',
  'executive',
  'authz',
  'users',
  'audit',
  'continuity',
  'sync',
  'sync-transport',
  ..._systemBaseline,
];

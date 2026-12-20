import 'package:flutter/material.dart';

import 'models.dart';

/// The full navigation catalogue — order + grouping matches the prototype.
const List<NavItem> kNavItems = [
  // Clinical
  NavItem(id: 'dashboard', label: 'Command Center', icon: Icons.dashboard_outlined, group: 'Clinical'),
  NavItem(id: 'patients', label: 'Patients', icon: Icons.people_alt_outlined, group: 'Clinical'),
  NavItem(id: 'chart', label: 'Patient Chart', icon: Icons.folder_shared_outlined, group: 'Clinical'),
  NavItem(id: 'triage', label: 'Triage & Queue', icon: Icons.queue_play_next_outlined, group: 'Clinical'),
  NavItem(id: 'careplans', label: 'Care Plans', icon: Icons.folder_special_outlined, group: 'Clinical'),
  NavItem(id: 'adt', label: 'ADT / Bed Board', icon: Icons.king_bed_outlined, group: 'Clinical'),
  NavItem(id: 'orders', label: 'Orders (CPOE)', icon: Icons.edit_note_outlined, group: 'Clinical'),
  NavItem(id: 'meds', label: 'Medication Admin', icon: Icons.medication_outlined, group: 'Clinical'),
  NavItem(id: 'results', label: 'Lab Results', icon: Icons.science_outlined, group: 'Clinical', badge: '3'),
  NavItem(id: 'lims', label: 'Specimens (LIMS)', icon: Icons.biotech_outlined, group: 'Clinical'),
  NavItem(id: 'pharmacy', label: 'Pharmacy', icon: Icons.local_pharmacy_outlined, group: 'Clinical'),
  NavItem(id: 'billing', label: 'Billing / Claims', icon: Icons.receipt_long_outlined, group: 'Clinical'),
  // Foundation
  NavItem(id: 'vault', label: 'Document Vault', icon: Icons.lock_outlined, group: 'Foundation'),
  NavItem(id: 'conflicts', label: 'Conflict Review', icon: Icons.balance_outlined, group: 'Foundation', badge: '2', badgeSoft: true),
  NavItem(id: 'sync', label: 'Sync & Nodes', icon: Icons.swap_horiz_outlined, group: 'Foundation'),
  NavItem(id: 'authz', label: 'Access & Roles', icon: Icons.verified_user_outlined, group: 'Foundation'),
  NavItem(id: 'continuity', label: 'Entitlement', icon: Icons.timelapse_outlined, group: 'Foundation'),
  NavItem(id: 'audit', label: 'Audit Log', icon: Icons.format_list_bulleted_outlined, group: 'Foundation'),
  // Administration
  NavItem(id: 'users', label: 'Users & Access', icon: Icons.group_outlined, group: 'Administration'),
  NavItem(id: 'settings', label: 'Settings', icon: Icons.settings_outlined, group: 'Administration'),
];

/// Sample facility roles mirrored from the prototype. These stand in for the
/// facility-rule intake (research/spikes/CLINICAL_CONTINUITY_KIT.html § intake).
const Map<String, RoleProfile> kRoles = {
  'physician': RoleProfile(
    id: 'physician',
    name: 'Dr. A. Kofi',
    initials: 'AK',
    role: 'Physician · Medical Ward',
    authzUserId: 'u-doc-a',
    nav: ['dashboard', 'patients', 'chart', 'triage', 'careplans', 'adt', 'orders', 'meds', 'results', 'lims', 'pharmacy', 'billing', 'vault', 'conflicts', 'sync', 'authz', 'continuity', 'audit', 'users', 'settings'],
    sensitive: true,
  ),
  'nurse': RoleProfile(
    id: 'nurse',
    name: 'Sr. M. Adjei',
    initials: 'MA',
    role: 'Nurse · Medical Ward',
    authzUserId: 'u-nurse-a',
    nav: ['dashboard', 'patients', 'chart', 'triage', 'careplans', 'adt', 'meds', 'results', 'lims', 'pharmacy', 'vault', 'conflicts', 'sync', 'continuity', 'audit', 'users', 'settings'],
    sensitive: true,
  ),
  'biller': RoleProfile(
    id: 'biller',
    name: 'K. Owusu',
    initials: 'KO',
    role: 'Biller · Accounts',
    authzUserId: 'u-billing',
    nav: ['dashboard', 'patients', 'chart', 'billing', 'results', 'conflicts', 'sync', 'continuity', 'audit', 'users', 'settings'],
    sensitive: false,
  ),
  'director': RoleProfile(
    id: 'director',
    name: 'Mrs. E. Danso',
    initials: 'ED',
    role: 'Facility Director',
    authzUserId: 'u-director',
    nav: ['dashboard', 'careplans', 'vault', 'adt', 'authz', 'sync', 'continuity', 'audit', 'users', 'settings'],
    sensitive: false,
  ),
  'lab': RoleProfile(
    id: 'lab',
    name: 'S. Boateng',
    initials: 'SB',
    role: 'Lab Scientist',
    authzUserId: 'u-nurse-b',
    nav: ['dashboard', 'patients', 'chart', 'results', 'lims', 'vault', 'conflicts', 'sync', 'audit', 'users', 'settings'],
    sensitive: true,
  ),
};

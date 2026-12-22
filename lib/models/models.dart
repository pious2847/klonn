import 'package:flutter/material.dart';

/// A navigation destination shown in the sidebar.
class NavItem {
  final String id;
  final String label;
  final IconData icon;
  final String group; // "Clinical" | "Foundation"
  final String? badge;
  final bool badgeSoft;

  const NavItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.group,
    this.badge,
    this.badgeSoft = false,
  });
}

/// A facility-defined role. In the prototype this is static sample data;
/// in the built app it is hydrated from the signed policy snapshot.
class RoleProfile {
  final String id;
  final String name;
  final String initials;
  final String role;
  final String authzUserId; // maps to a user in the authorization graph
  /// When set and hydrated from the organisation spine, live assignments
  /// (unit, position, delegation) drive authority instead of the sample user.
  final String? liveEmployeeId;
  final List<String> nav; // page ids this role can open
  final bool sensitive; // may view sensitive fields (legacy flag; decisions now come from the engine)

  const RoleProfile({
    required this.id,
    required this.name,
    required this.initials,
    required this.role,
    required this.authzUserId,
    this.liveEmployeeId,
    required this.nav,
    required this.sensitive,
  });
}

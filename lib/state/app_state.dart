import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../authz/authz_engine.dart';
import '../data/app_repository.dart';
import '../data/organisation_repository.dart';
import '../authz/authz_models.dart';
import '../design/klonn_tokens.dart';
import '../domain/organisation.dart';
import '../entitlement/entitlement.dart';
import '../models/models.dart';
import '../models/nav_catalog.dart';
import '../models/nav_entitlement.dart';

/// One recorded authorization decision, shown in the Audit Log screen.
class AuditEntry {
  final String time;
  final String actor;
  final String action;
  final String patient;
  final bool allowed;
  final String policyId;

  const AuditEntry({
    required this.time,
    required this.actor,
    required this.action,
    required this.patient,
    required this.allowed,
    required this.policyId,
  });

  String get label =>
      '$action · ${allowed ? 'allow' : 'deny'} · $policyId';
}

/// Holds the app shell state: who is signed in (role preview), which page is
/// open, whether the licence is simulated-expired, sidebar collapse, whether
/// the first-run guide has been seen, and the live authorization context.
class AppState extends ChangeNotifier {
  /// Roles are injectable so a facility can hydrate its own signed catalogue,
  /// and so the navigation smoke test can open every module in one session.
  AppState({Map<String, RoleProfile>? roles}) : _roles = roles ?? kRoles;

  final Map<String, RoleProfile> _roles;
  Map<String, RoleProfile> get roles => Map.unmodifiable(_roles);

  bool _loaded = false;
  bool get loaded => _loaded;

  String _roleId = 'physician';
  RoleProfile get role => _roles[_roleId]!;
  String get roleId => _roleId;

  String _page = 'dashboard';
  String get page => _page;

  /// Patient whose chart is open. Selecting a row in the directory changes
  /// this before navigation, so the chart is never tied to a hard-coded id.
  String _selectedPatientId = 'p-102';
  String get selectedPatientId => _selectedPatientId;
  bool selectPatient(String id, {bool openChart = true}) {
    if (id.isEmpty) return false;
    _selectedPatientId = id;
    if (openChart) return go('chart');
    notifyListeners();
    return true;
  }

  /// Commercial entitlement state. This is deliberately NOT a session or
  /// clinical access control — it only affects commercial capability.
  String _entitlement = EntitlementEngine.active;
  String get entitlement => _entitlement;
  bool get expired =>
      _entitlement != EntitlementEngine.active &&
      _entitlement != EntitlementEngine.grace;
  bool get commercialReadOnly => expired;
  bool can(String capability) => EntitlementEngine.can(_entitlement, capability);

  bool _railCollapsed = false;
  bool get railCollapsed => _railCollapsed;

  bool _guideSeen = false;
  bool get guideSeen => _guideSeen;

  bool _signedIn = false;
  bool get signedIn => _signedIn;
  void signIn() {
    _signedIn = true;
    notifyListeners();
  }
  void signOut() {
    _signedIn = false;
    notifyListeners();
  }

  // ---- Live authorization context (drives the two-engine decision) ----
  final AuthzEngine authz = AuthzEngine.sample();
  final AppRepository repo = AppRepository();

  /// Configured unit id -> unit_type, loaded with the organisation spine.
  /// Lets the rail derive service lines from unit types rather than ward names.
  Map<String, String> _unitTypes = const {};
  Map<String, String> get unitTypes => _unitTypes;

  /// True when the current preview maps to a hydrated live employee, so the
  /// rail menu is derived from that employee's active assignment.
  bool get liveNavActive =>
      role.liveEmployeeId != null && authz.users.containsKey(role.liveEmployeeId!);

  /// The menu items offered for the current incumbent. Where a live employee
  /// assignment is available, this is derived from the organisation spine
  /// (job title, unit type, held position, delegation); otherwise the static
  /// role profile is used as the demo fallback.
  ///
  /// Menu visibility is job responsibility, not a permission grant — every
  /// action still goes through [decide].
  List<String> get visibleNav {
    final live = role.liveEmployeeId;
    if (live != null && authz.users.containsKey(live)) {
      return navForAssignment(authz.users[live]!, unitTypes: _unitTypes);
    }
    return role.nav;
  }

  String _purposeOfUse = 'treatment';
  String get purposeOfUse => _purposeOfUse;

  bool _mfa = true;
  bool get mfa => _mfa;

  bool _trustedDevice = true;
  bool get trustedDevice => _trustedDevice;

  bool _stalePolicy = false;
  bool get stalePolicy => _stalePolicy;

  String? _breakGlassPatient;
  String? get breakGlassPatient => _breakGlassPatient;

  /// Recent decisions in this session, for immediate UI feedback. The durable
  /// record is the hash-chained `audit_log` table; this list is only a cache.
  final List<AuditEntry> _audit = [];
  List<AuditEntry> get audit => List.unmodifiable(_audit);

  Future<void>? _auditWrite;

  /// Completes when all durable audit writes issued so far have finished.
  /// Used by tests; the app never blocks a clinical decision on a disk write.
  Future<void> get auditFlushed => _auditWrite ?? Future.value();

  static const _kRole = 'klonn_role';
  static const _kRail = 'klonn_rail_collapsed';
  static const _kGuide = 'klonn_guide_seen';
  static const _kDisabledPolicies = 'klonn_disabled_policies';
  static const _kEntitlement = 'klonn_entitlement';
  static const _kSettings = 'klonn_settings';
  static const _kUnit = 'klonn_active_unit';
  static const _kDepartment = 'klonn_active_department';

  // ---- Active practice context -------------------------------------------
  // The unit a user is currently working in. This is a *work context*, not a
  // permission grant: authorization still comes from the active assignment in
  // the organisation spine. It makes "my ward" explicit in every module.
  String _activeUnitId = 'unit-fmw';
  String get activeUnitId => _activeUnitId;
  String _activeDepartmentId = 'dep-nursing';
  String get activeDepartmentId => _activeDepartmentId;

  ScopeContext get scope => ScopeContext(
        orgId: OrganisationRepository.defaultOrgId,
        facilityId: OrganisationRepository.defaultFacilityId,
        departmentId: _activeDepartmentId,
        unitId: _activeUnitId,
      );

  bool setPracticeUnit(String unitId, String departmentId) {
    if (unitId.isEmpty || departmentId.isEmpty) return false;
    if (_activeUnitId == unitId && _activeDepartmentId == departmentId) {
      return true;
    }
    _activeUnitId = unitId;
    _activeDepartmentId = departmentId;
    SharedPreferences.getInstance().then((p) {
      p.setString(_kUnit, unitId);
      p.setString(_kDepartment, departmentId);
    });
    notifyListeners();
    return true;
  }

  // ---- User-customisable presentation and notification settings ----
  KAccessibility _a11y = const KAccessibility();
  KAccessibility get a11y => _a11y;

  KDensity _density = KDensity.comfortable;
  KDensity get density => _density;

  final Map<String, bool> _notifications = {
    'criticalResults': true,
    'criticalConflicts': true,
    'syncEvents': true,
    'licenceNotices': true,
    'systemMaintenance': false,
  };
  Map<String, bool> get notifications => Map.unmodifiable(_notifications);

  final Map<String, String> _facility = {
    'name': "St. Aidan's District Hospital",
    'code': 'SADH',
    'address': 'Accra, Ghana',
    'phone': '+233 30 000 0000',
  };
  Map<String, String> get facility => Map.unmodifiable(_facility);

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _roleId = prefs.getString(_kRole) ?? 'physician';
      if (!_roles.containsKey(_roleId)) _roleId = _roles.keys.first;
      _activeUnitId = prefs.getString(_kUnit) ?? _activeUnitId;
      _activeDepartmentId = prefs.getString(_kDepartment) ?? _activeDepartmentId;
      _railCollapsed = prefs.getBool(_kRail) ?? false;
      _guideSeen = prefs.getBool(_kGuide) ?? false;
      // Apply the last committed rule set without touching SQLite at startup.
      authz.setDisabledPolicies(
          (prefs.getStringList(_kDisabledPolicies) ?? const <String>[]).toSet());
      final storedEntitlement = prefs.getString(_kEntitlement);
      if (EntitlementEngine.isValidState(storedEntitlement ?? '')) {
        _entitlement = storedEntitlement!;
      }
      _restoreSettings(prefs.getString(_kSettings));
    } catch (_) {
      // Storage unavailable (e.g. a headless test harness): fall back to defaults.
      // A preference read must never prevent the app from starting.
    }
    _loaded = true;
    notifyListeners();
  }

  void _restoreSettings(String? raw) {
    if (raw == null || raw.isEmpty) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      final scale = (m['fontScale'] as num?)?.toDouble();
      if (scale != null && scale >= 0.8 && scale <= 1.6) {
        _a11y = _a11y.copyWith(fontScale: scale);
      }
      _a11y = _a11y.copyWith(
        highContrast: m['highContrast'] as bool? ?? false,
        reduceMotion: m['reduceMotion'] as bool? ?? false,
      );
      final storedDensity = m['density'] as String?;
      if (storedDensity != null) {
        _density = KDensity.values.firstWhere(
          (d) => d.name == storedDensity,
          orElse: () => KDensity.comfortable,
        );
      }
      final notifications = m['notifications'] as Map<String, dynamic>?;
      if (notifications != null) {
        for (final entry in notifications.entries) {
          if (_notifications.containsKey(entry.key)) {
            _notifications[entry.key] = entry.value == true;
          }
        }
      }
      final facility = m['facility'] as Map<String, dynamic>?;
      if (facility != null) {
        for (final entry in facility.entries) {
          if (_facility.containsKey(entry.key)) {
            _facility[entry.key] = '${entry.value}';
          }
        }
      }
    } catch (_) {
      // Malformed preferences fall back to defaults. Settings never block start.
    }
  }

  void _saveSettings() {
    final payload = jsonEncode({
      'fontScale': _a11y.fontScale,
      'highContrast': _a11y.highContrast,
      'reduceMotion': _a11y.reduceMotion,
      'density': _density.name,
      'notifications': _notifications,
      'facility': _facility,
    });
    SharedPreferences.getInstance()
        .then<bool>((p) => p.setString(_kSettings, payload))
        .catchError((_) => false);
  }

  void setFontScale(double value) {
    if (value < 0.8 || value > 1.6) return;
    _a11y = _a11y.copyWith(fontScale: value);
    _saveSettings();
    notifyListeners();
  }

  void setHighContrast(bool value) {
    _a11y = _a11y.copyWith(highContrast: value);
    _saveSettings();
    notifyListeners();
  }

  void setReduceMotion(bool value) {
    _a11y = _a11y.copyWith(reduceMotion: value);
    _saveSettings();
    notifyListeners();
  }

  void setDensity(KDensity value) {
    _density = value;
    _saveSettings();
    notifyListeners();
  }

  void setNotification(String key, bool value) {
    if (!_notifications.containsKey(key)) return;
    _notifications[key] = value;
    _saveSettings();
    notifyListeners();
  }

  void setFacilityField(String key, String value) {
    if (!_facility.containsKey(key)) return;
    _facility[key] = value;
    _saveSettings();
    notifyListeners();
  }

  /// Apply facility rule toggles to the live engine and persist the set for
  /// the next start. A rule change in Access & Roles must affect decisions in
  /// every other module, not just its own UI. Never called during startup —
  /// reading SQLite there would block the app shell on a slow local disk.
  Future<void> reloadFacilityRules() async {
    try {
      final disabled = await repo.disabledPolicyIds();
      authz.setDisabledPolicies(disabled);
      await syncLiveAssignments();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _kDisabledPolicies,
        disabled.toList()..sort(),
      );
      notifyListeners();
    } catch (_) {
      // A local rule read/write failure must never alter the current decision
      // set or prevent the app from continuing.
    }
  }

  /// The identity used for authorization decisions. Where a preview maps to a
  /// real employee in the organisation spine, their active assignment decides
  /// authority; otherwise the sample reference identity is used.
  String get effectiveAuthzUserId {
    final live = role.liveEmployeeId;
    if (live != null && authz.users.containsKey(live)) return live;
    return role.authzUserId;
  }

  /// Reload employee assignments, positions, units and delegations from the
  /// organisation spine into the live authorization graph.
  Future<void> syncLiveAssignments() async {
    final org = OrganisationRepository();
    final results = await Future.wait([
      org.authzUsers(),
      org.units(),
    ]);
    authz.hydrateUsers(results[0] as Map<String, AuthzUser>);
    _unitTypes = {
      for (final unit in results[1] as List<Unit>) unit.id: unit.unitType,
    };
    notifyListeners();
  }

  /// Build the current AuthZEN-shaped context from the live controls.
  AuthzContext get context {
    final bg = _breakGlassPatient == null
        ? null
        : BreakGlass(
            resourceId: _breakGlassPatient!,
            expiresAt: AuthzEngine.defaultNow + 3600, // 1 hour grant
            mfaVerified: true,
            reason: 'Emergency access — audit recorded',
          );
    return AuthzContext(
      purposeOfUse: _purposeOfUse,
      trustedDevice: _trustedDevice,
      mfa: _mfa,
      stalePolicy: _stalePolicy,
      breakGlass: bg,
      scope: scope,
    );
  }

  /// Ask the engine for a decision and record it in the audit trail.
  AuthzDecision decide({
    required String action,
    String? patientId,
    String? facility,
  }) {
    final d = authz.evaluate(
      userId: effectiveAuthzUserId,
      action: action,
      patientId: patientId,
      ctx: context,
      facility: facility,
    );
    final now = DateTime.now();
    _audit.insert(
      0,
      AuditEntry(
        time: '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}',
        actor: role.name,
        action: action,
        patient: patientId ?? '—',
        allowed: d.allowed,
        policyId: d.policyId,
      ),
    );
    if (_audit.length > 50) _audit.removeLast();

    // Durable, hash-chained write. Serialised so concurrent decisions cannot
    // fork the chain, and never awaited on the clinical interaction path.
    final previous = _auditWrite ?? Future.value();
    _auditWrite = previous.then((_) async {
      try {
        await repo.appendAudit(
          actorId: effectiveAuthzUserId,
          actorName: role.name,
          action: action,
          patientId: patientId ?? '',
          policyId: d.policyId,
          allowed: d.allowed,
          reason: d.reason,
          context: jsonEncode({
            'purposeOfUse': _purposeOfUse,
            'mfa': _mfa,
            'trustedDevice': _trustedDevice,
            'stalePolicy': _stalePolicy,
            'facility': facility,
            'unitId': _activeUnitId,
            'departmentId': _activeDepartmentId,
          }),
        );
      } catch (_) {
        // A failed audit write must never interrupt patient care. The chain
        // verification in the Audit screen exposes any gap for investigation.
      }
    });
    return d;
  }

  /// Which records survive policy evaluation for the current context.
  AuthzSearchResult visibleRecords(String action) => authz.partition(
        userId: effectiveAuthzUserId,
        action: action,
        ctx: context,
      );

  // ---- Context controls ----
  void setPurpose(String value) {
    _purposeOfUse = value;
    notifyListeners();
  }

  void toggleMfa() {
    _mfa = !_mfa;
    notifyListeners();
  }

  void toggleTrusted() {
    _trustedDevice = !_trustedDevice;
    notifyListeners();
  }

  void toggleStale() {
    _stalePolicy = !_stalePolicy;
    notifyListeners();
  }

  void grantBreakGlass(String patientId) {
    _breakGlassPatient = patientId;
    _purposeOfUse = 'emergency';
    decide(action: 'viewRecord', patientId: patientId);
    notifyListeners();
  }

  void revokeBreakGlass() {
    _breakGlassPatient = null;
    if (_purposeOfUse == 'emergency') _purposeOfUse = 'treatment';
    notifyListeners();
  }

  /// Returns true if navigation was allowed for the current role.
  bool go(String id) {
    if (!visibleNav.contains(id)) return false;
    _page = id;
    notifyListeners();
    return true;
  }

  void setRole(String id) {
    if (!_roles.containsKey(id)) return;
    _roleId = id;
    if (!visibleNav.contains(_page)) _page = 'dashboard';
    SharedPreferences.getInstance().then((p) => p.setString(_kRole, id));
    decide(action: 'viewFacilityMetadata', facility: 'fac-a');
    notifyListeners();
  }

  /// Change the commercial state. Never signs out, never clears work, never
  /// removes a clinical capability. The repository writes an audit event.
  Future<void> changeEntitlement(String state, {String? reason}) async {
    if (!EntitlementEngine.isValidState(state)) return;
    _entitlement = state;
    notifyListeners();
    try {
      await repo.setEntitlement(
        state,
        reason: reason,
        changedBy: role.authzUserId,
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kEntitlement, state);
    } catch (_) {
      // Continuity never depends on a successful commercial write.
    }
  }

  void toggleExpiry() {
    changeEntitlement(
      expired ? EntitlementEngine.active : EntitlementEngine.expired,
      reason: 'Shell simulation — commercial state only',
    );
  }

  void toggleRail() {
    _railCollapsed = !_railCollapsed;
    SharedPreferences.getInstance()
        .then((p) => p.setBool(_kRail, _railCollapsed));
    notifyListeners();
  }

  void dismissGuide() {
    _guideSeen = true;
    SharedPreferences.getInstance().then((p) => p.setBool(_kGuide, true));
    notifyListeners();
  }

  bool canSee(String pageId) => visibleNav.contains(pageId);

  /// Facility metadata for the practice-context strip. Settings can edit the
  /// display name; the org/facility ids stay tied to the seeded structure.
  String get facilityName => _facility['name'] ?? 'Facility A · Medical Ward';
  String get facilityCode => _facility['code'] ?? 'FAC-A';
}

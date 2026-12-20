/// Clinical continuity / entitlement state machine.
///
/// Ported from the validated `research/spikes/continuity-model.json`. The
/// governing rule: a commercial control may never remove clinical capability.
/// Entitlement changes presentation and commercial features only — never a
/// session, never a patient record, never an emergency path.
class EntitlementEngine {
  const EntitlementEngine._();

  static const String active = 'ACTIVE';
  static const String grace = 'GRACE';
  static const String expired = 'EXPIRED_CONTINUITY';
  static const String safeMode = 'REGULATORY_SAFE_MODE';

  static const List<String> states = [active, grace, expired, safeMode];

  static const Map<String, Map<String, dynamic>> details = {
    active: {
      'clinical': 'full',
      'commercial': 'full',
      'banner': false,
      'note': 'Normal operation.',
    },
    grace: {
      'clinical': 'full',
      'commercial': 'full',
      'banner': true,
      'note': 'Lease expired, within grace days. Non-blocking banner; care unchanged.',
    },
    expired: {
      'clinical': 'full',
      'commercial': 'degraded',
      'banner': true,
      'note': 'Care continues exactly as normal. Only commercial capabilities pause.',
    },
    safeMode: {
      'clinical': 'safe_minimum_plus_emergency',
      'commercial': 'none',
      'banner': true,
      'note': 'Recall or safety notice. A usable minimum remains; never a blank screen.',
    },
  };

  /// Guaranteed in every state, including regulatory safe mode.
  static const Set<String> guaranteedInEveryState = {
    'view_patient_chart',
    'document_clinical_notes',
    'place_and_administer_orders',
    'view_and_record_results',
    'record_vitals',
    'allergy_checks',
    'medication_administration',
    'break_glass_emergency_access',
    'local_offline_sync',
    'audit_logging',
    'data_export_of_own_records',
    'patient_search_by_identifier',
  };

  /// The subset retained if a regulator forces safe mode.
  static const Set<String> safeMinimum = {
    'view_patient_chart',
    'document_clinical_notes',
    'place_and_administer_orders',
    'view_and_record_results',
    'record_vitals',
    'allergy_checks',
    'medication_administration',
    'break_glass_emergency_access',
    'local_offline_sync',
    'audit_logging',
  };

  /// Only these may be withheld. None is a clinical capability.
  static const Set<String> commercialOnly = {
    'activate_new_licensed_modules',
    'vendor_hosted_analytics',
    'premium_support_sla',
    'multi_site_cloud_expansion',
    'third_party_marketplace_apps',
  };

  /// These controls are forbidden in every state, without exception.
  static const Set<String> prohibitedAlways = {
    'auto_logout_on_entitlement_change',
    'lock_user_out_on_subscription_expiry',
    'delete_or_encrypt_away_patient_data_on_expiry',
    'discard_unsaved_clinical_work_on_timeout',
    'terminate_session_mid_procedure',
    'disable_break_glass_in_any_state',
    'require_internet_for_license_validation',
  };

  static const Map<String, List<String>> allowedTransitions = {
    active: [grace, expired, safeMode],
    grace: [active, expired, safeMode],
    expired: [active, safeMode],
    safeMode: [active],
  };

  static bool isValidState(String state) => states.contains(state);

  static bool canTransition(String from, String to) =>
      (allowedTransitions[from] ?? const <String>[]).contains(to);

  /// True if a capability is available in the given entitlement state.
  static bool can(String state, String capability) {
    if (!isValidState(state)) return false;
    if (guaranteedInEveryState.contains(capability)) {
      return state != safeMode || safeMinimum.contains(capability);
    }
    if (commercialOnly.contains(capability)) {
      return state == active || state == grace;
    }
    return false;
  }

  static bool isProhibited(String control) => prohibitedAlways.contains(control);

  static List<String> capabilitiesFor(String state) => [
        ...guaranteedInEveryState.where((c) => can(state, c)),
        ...commercialOnly.where((c) => can(state, c)),
      ];

  static String label(String state) => switch (state) {
        active => 'Active',
        grace => 'Grace period',
        expired => 'Expired · continuity',
        safeMode => 'Regulatory safe mode',
        _ => 'Unknown',
      };

  static Map<String, dynamic> detail(String state) =>
      details[state] ?? details[active]!;
}

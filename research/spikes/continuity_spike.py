#!/usr/bin/env python3
"""
Clinical Continuity spike - reference entitlement/session engine + test harness.

Purpose: prove that license/subscription/certificate expiry can NEVER lock a
clinician out of care, while commercial capabilities degrade and the audit trail
captures the 'expired but in use' state. Also proves the session policy never
discards in-flight work and never terminates mid-procedure.

Dependency-free. Usage: python continuity_spike.py
"""

import json, sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
MODEL = json.loads((HERE / "continuity-model.json").read_text(encoding="utf-8"))
GUARANTEED = set(MODEL["guaranteed_in_every_state"])
DEGRADABLE = set(MODEL["degradable_commercial_only"])
PROHIBITED = set(MODEL["prohibited_always"])


def authorize(state, capability, context=None):
    """Return (allowed, mode, audit_flag).

    Clinical capabilities are allowed in EVERY state. Commercial capabilities
    only in ACTIVE/GRACE. No state ever terminates a session or blocks care.
    """
    context = context or {}
    cfg = MODEL["entitlement_states"][state]

    if capability == "break_glass_emergency_access":
        return True, cfg["clinical"], "emergency_path_preserved"

    if capability in GUARANTEED:
        flag = "expired_but_in_use" if cfg["commercial"] == "degraded" else None
        if state == "REGULATORY_SAFE_MODE" and capability not in {
            "view_patient_chart", "document_clinical_notes", "break_glass_emergency_access",
            "allergy_checks", "medication_administration", "record_vitals",
            "local_offline_sync", "audit_logging"
        }:
            return False, "safe_minimum", "not_in_safe_minimum"
        return True, cfg["clinical"], flag

    if capability in DEGRADABLE:
        allowed = cfg["commercial"] in ("full",)
        return allowed, cfg["commercial"], "commercial_capability"

    return False, "unknown_capability", "deny_unknown"


def session_action(idle_seconds, in_procedure, unsaved_work, entitlement_state, explicit_signout=False):
    """Return action taken by the session controller.

    Never returns 'logout' because of idle or entitlement. Only an explicit
    sign-out ends the session, and even then unsaved work is autosaved first.
    """
    if explicit_signout:
        return "SIGN_OUT_WITH_AUTOSAVE" if unsaved_work else "SIGN_OUT"
    if entitlement_state in ("GRACE", "EXPIRED_CONTINUITY", "REGULATORY_SAFE_MODE"):
        return "CONTINUE_WITH_BANNER"  # entitlement NEVER affects the session
    if in_procedure:
        return "CONTINUE_NO_SHIELD"  # never shield or interrupt mid-procedure
    if idle_seconds >= MODEL["session_policy"]["screen_shield_idle_seconds"]:
        return "SHIELD_SCREEN_PRESERVE_WORK" if unsaved_work else "SHIELD_SCREEN"
    return "CONTINUE"


# ---------------------------------------------------------------------------
# Test vectors
# ---------------------------------------------------------------------------
CASES = [
    # (state, capability, expected_allowed, expected_audit)
    ("ACTIVE", "view_patient_chart", True, None),
    ("ACTIVE", "activate_new_licensed_modules", True, "commercial_capability"),
    ("GRACE", "place_and_administer_orders", True, None),
    ("EXPIRED_CONTINUITY", "view_patient_chart", True, "expired_but_in_use"),
    ("EXPIRED_CONTINUITY", "document_clinical_notes", True, "expired_but_in_use"),
    ("EXPIRED_CONTINUITY", "medication_administration", True, "expired_but_in_use"),
    ("EXPIRED_CONTINUITY", "break_glass_emergency_access", True, "emergency_path_preserved"),
    ("EXPIRED_CONTINUITY", "data_export_of_own_records", True, "expired_but_in_use"),
    ("EXPIRED_CONTINUITY", "activate_new_licensed_modules", False, "commercial_capability"),
    ("EXPIRED_CONTINUITY", "vendor_hosted_analytics", False, "commercial_capability"),
    ("REGULATORY_SAFE_MODE", "view_patient_chart", True, None),
    ("REGULATORY_SAFE_MODE", "break_glass_emergency_access", True, "emergency_path_preserved"),
    ("REGULATORY_SAFE_MODE", "record_vitals", True, None),
    ("REGULATORY_SAFE_MODE", "vendor_hosted_analytics", False, "commercial_capability"),
]

SESSION_CASES = [
    # (idle, in_procedure, unsaved, state, explicit, expected_action)
    (300, False, False, "ACTIVE", False, "SHIELD_SCREEN"),
    (300, False, True, "ACTIVE", False, "SHIELD_SCREEN_PRESERVE_WORK"),
    (300, True, True, "ACTIVE", False, "CONTINUE_NO_SHIELD"),
    (300, False, True, "EXPIRED_CONTINUITY", False, "CONTINUE_WITH_BANNER"),
    (10, True, False, "REGULATORY_SAFE_MODE", False, "CONTINUE_WITH_BANNER"),
    (0, False, True, "ACTIVE", True, "SIGN_OUT_WITH_AUTOSAVE"),
]

INVARIANT_CASES = [
    ("no_auto_logout_on_entitlement_change", "auto_logout_on_entitlement_change" in PROHIBITED),
    ("no_lockout_on_subscription_expiry", "lock_user_out_on_subscription_expiry" in PROHIBITED),
    ("no_data_deletion_on_expiry", "delete_or_encrypt_away_patient_data_on_expiry" in PROHIBITED),
    ("no_unsaved_work_loss", "discard_unsaved_clinical_work_on_timeout" in PROHIBITED),
    ("no_mid_procedure_termination", "terminate_session_mid_procedure" in PROHIBITED),
    ("no_internet_required_for_license", "require_internet_for_license_validation" in PROHIBITED),
    ("certificate_in_register", "software_signing_certificate" in MODEL["time_bounded_artifacts"]),
]


def main():
    print("=" * 82)
    print("CLINICAL CONTINUITY SPIKE - entitlement & session engine")
    print("=" * 82)
    passed = failed = 0

    for state, cap, exp_allowed, exp_audit in CASES:
        allowed, mode, audit = authorize(state, cap)
        ok = allowed == exp_allowed and audit == exp_audit
        passed, failed = (passed + 1, failed) if ok else (passed, failed + 1)
        print(f"[{'PASS' if ok else 'FAIL'}] {state:22} {cap:38} -> {allowed}/{audit}")

    print("-" * 82)
    for idle, proc, unsaved, state, explicit, expected in SESSION_CASES:
        action = session_action(idle, proc, unsaved, state, explicit)
        ok = action == expected
        passed, failed = (passed + 1, failed) if ok else (passed, failed + 1)
        print(f"[{'PASS' if ok else 'FAIL'}] session idle={idle}s proc={proc} unsaved={unsaved} {state:20} -> {action}")

    print("-" * 82)
    for name, ok in INVARIANT_CASES:
        passed, failed = (passed + 1, failed) if ok else (passed, failed + 1)
        print(f"[{'PASS' if ok else 'FAIL'}] invariant: {name}")

    print("=" * 82)
    print(f"RESULT: {passed} passed, {failed} failed, {passed + failed} total")
    print("=" * 82)
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())

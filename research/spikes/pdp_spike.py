#!/usr/bin/env python3
"""
Authorization spike - reference PDP + test harness.

Purpose: prove the two-engine authorization model before clinical code exists.
This is a REFERENCE IMPLEMENTATION of the semantics expressed in policies.cedar.
It is deliberately dependency-free (standard library only) so it runs anywhere.
In production the policy decisions are made by Cedar and the relationship scope
by OpenFGA; this harness exists to validate the RULE SHAPE and the test vectors.

Usage:  python pdp_spike.py
"""

import json, sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
DATA = json.loads((HERE / "test-cases.json").read_text(encoding="utf-8"))

USERS = DATA["users"]
PATIENTS = DATA["patients"]
CASES = DATA["cases"]

DEFAULT_NOW = 1765948800  # fixed clock so break-glass TTL tests are deterministic


def effective_user(user_id, ctx):
    u = dict(USERS[user_id])
    if ctx.get("inactive"):
        u["active"] = False
    return u


def bg_valid(ctx, patient_id, now):
    bg = ctx.get("breakGlass") or {}
    return bool(
        bg.get("active")
        and bg.get("resourceId") == patient_id
        and bg.get("expiresAt", 0) > now
        and bg.get("mfaVerified")
    )


def evaluate(user_id, action, patient_id, ctx, facility=None, now=None):
    """Return (decision: bool, policy_id: str). Cedar semantics: any forbid wins;
    otherwise at least one permit required; default is deny."""
    now = now if now is not None else ctx.get("now", DEFAULT_NOW)
    u = effective_user(user_id, ctx)
    p = PATIENTS.get(patient_id) if patient_id else None
    purpose = ctx.get("purposeOfUse")
    trusted = ctx.get("trustedDevice", False)
    mfa = ctx.get("mfa", False)
    role = u["roleTemplate"]
    care_team = p["careTeam"] if p else []

    # ---- EVALUATE FORBIDS FIRST (explicit deny always overrides permit) ----
    if p and u["org"] != p["org"]:
        return False, "forbid-cross-tenant"
    if not trusted:
        return False, "forbid-untrusted-device"
    if not u["active"]:
        return False, "forbid-inactive-user"
    if ctx.get("stalePolicy") and purpose != "emergency":
        return False, "forbid-expired-policy"
    if action == "viewSensitive" and not mfa:
        return False, "forbid-sensitive-no-mfa"
    if p and (purpose == "billing" and p["sensitivity"] == "behavioral_health"):
        return False, "forbid-billing-behavioral"
    if p and u["facility"] != p["facility"] and not bg_valid(ctx, patient_id, now):
        return False, "forbid-facility-mismatch"

    # ---- PERMITS ----
    if action == "viewFacilityMetadata":
        if u.get("directorOf") == facility and u["active"]:
            return True, "perm-facility-metadata"

    if not p:
        return False, "implicit-deny"

    clinical_roles = ("nurse", "physician", "lab_scientist", "pharmacist")

    if action in ("viewRecord", "viewSensitive"):
        # Break-glass permit (scoped, expired-checked, MFA, within tenant)
        if bg_valid(ctx, patient_id, now) and purpose == "emergency":
            return True, "perm-emergency-breakglass"

        # Stale policy fallback: only emergency is allowed while offline-stale
        if ctx.get("stalePolicy"):
            if purpose == "emergency":
                return True, "stale-fallback-emergency"
            return False, "forbid-expired-policy"

        if u["active"] and role in clinical_roles and purpose == "treatment" and user_id in care_team:
            if action == "viewSensitive" and role not in ("nurse", "physician"):
                return False, "implicit-deny"
            return True, "perm-treatment-record" if action == "viewRecord" else "perm-treatment-sensitive"

        # Billing may view the record (not sensitive) for coding, same org,
        # non-behavioral (behavioral already forbidden above).
        if role == "biller" and purpose == "billing" and action == "viewRecord" and u["org"] == p["org"]:
            return True, "perm-billing-record"

    return False, "implicit-deny"


def resource_search(user_id, action, ctx):
    """Row-level visibility: which records would survive policy evaluation."""
    visible = []
    for pid in PATIENTS:
        allowed, _ = evaluate(user_id, action, pid, ctx)
        if allowed:
            visible.append(pid)
    return visible


def main():
    passed = failed = 0
    print("=" * 78)
    print("AUTHORIZATION SPIKE - reference PDP against test vectors")
    print("=" * 78)
    for c in CASES:
        ctx = dict(c["ctx"])
        if "now" in c:
            ctx["now"] = c["now"]
        if c.get("kind") == "search":
            actual = resource_search(c["user"], c["action"], ctx) if False else None
        # separate branch to avoid syntax confusion
        if c.get("kind") == "search":
            results = resource_search(c["user"], c["action"], ctx)
            ok = results == c["expectedResults"]
            status = "PASS" if ok else "FAIL"
            if ok:
                passed += 1
            else:
                failed += 1
            print(f"[{status}] {c['id']} {c['name'] if False else c['name']}")
            print(f"        expected {c['expectedResults']}  got {results}")
        else:
            decision, policy = evaluate(c["user"], c["action"], c.get("patient"), ctx, c.get("facility"))
            ok = (decision == c["expectedDecision"] and policy == c["expectedPolicyId"])
            status = "PASS" if ok else "FAIL"
            if ok:
                passed += 1
            else:
                failed += 1
            print(f"[{status}] {c['id']} {c['name']}")
            print(f"        expected ({c['expectedDecision']}, {c['expectedPolicyId']})  got ({decision}, {policy})")

    print("=" * 78)
    print(f"RESULT: {passed} passed, {failed} failed, {len(CASES)} total")
    print("=" * 78)
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())

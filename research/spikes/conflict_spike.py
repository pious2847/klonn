#!/usr/bin/env python3
"""
Conflict-rule registry spike - reference arbiter + test harness.

Purpose: prove the conflict rules from conflict-rules.json before clinical code
exists. Three mechanisms are deliberately separate and NOT interchangeable:
  transport_conflict : two replicas wrote the same field while partitioned
  reconciliation     : two sources disagree about a clinical fact
  amendment          : a finalized entry is later corrected

This is a dependency-free REFERENCE implementation of the rule registry's
semantics. Production resolves at the sync boundary with versionId (FHIR
If-Match / 412) and records Provenance; this harness validates the RULE SHAPE.

Usage:  python conflict_spike.py
"""

import json, sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REG = json.loads((HERE / "conflict-rules.json").read_text(encoding="utf-8"))
RULES = {r["id"]: r for r in REG["rules"]}

REVIEW = "HUMAN_REVIEW"   # the arbiter's explicit abstention value


def arbitrate(rule_id, candidates, context=None):
    """Apply a registry rule to candidate values.

    candidates: list of dicts with at least {'value', 'source', 'time', 'version'}
    Returns (resolution, detail_string).
    """
    context = context or {}
    rule = RULES[rule_id]

    if not candidates:
        return None, "no candidates"

    # ---- AMENDMENT mechanism: status precedence, retain original ----
    if rule["mechanism"] == "amendment":
        if rule_id == "R-LAB_RESULT":
            precedence = rule["statusPrecedence"]
            ranked = sorted(candidates, key=lambda c: precedence.get(c["value"], 0))
            winner = ranked[-1]
            losers = [c for c in candidates if c is not winner]
            regressed = any(precedence.get(c["value"], 0) < precedence.get(winner["value"], 0) for c in losers)
            detail = "winner=" + str(winner["value"]) + " original_retained=" + str(bool(rule.get("retainOriginal")))
            if regressed:
                detail += " status_regression_flagged"
            return winner["value"], detail
        # R-CLINICAL_NOTE and generic amendments: append, never overwrite
        return "APPEND_ONLY", "original_retained category=" + str(context.get("category", "amended"))

    # ---- TRANSPORT CONFLICT mechanism ----
    strat = rule["strategy"]

    if strat == "add_wins_or_review":  # allergy
        ops = {c.get("op") for c in candidates}
        if "add" in ops and "remove" in ops:
            return "ADDITION_WINS", "addition wins, removal requires evidence"
        values = {json.dumps(c["value"], sort_keys=True) for c in candidates}
        if len(values) > 1:
            return REVIEW, "multi-value conflict held for clinician"
        return candidates[0]["value"], "single value"

    if strat == "state_machine_plus_field_merge":  # medication
        rank = rule["statusRank"]
        if all("status" in c["value"] for c in candidates):
            statuses = {c["value"]["status"] for c in candidates}
            doses = {c["value"].get("dose") for c in candidates}
            # Same status but different dose => field-level conflict, not a
            # status transition. Stale active must not silently win a dose edit.
            if len(statuses) == 1 and len(doses) > 1:
                return REVIEW, "dose conflict held for pharmacist"
            winner = max(candidates, key=lambda c: rank.get(c["value"]["status"], 0))
            return winner["value"]["status"], "highest status rank wins and is flagged"
        return REVIEW, "dose conflict held for pharmacist"

    if strat == "field_lww_server_receipt_time_plus_mpi":  # demographics
        collision = context.get("identifier_collision")
        if collision:
            return REVIEW, "identifier collision with disagreeing values - error"
        # use server receipt time, never device clock
        winner = max(candidates, key=lambda c: c.get("serverReceipt", c.get("time", 0)))
        return winner["value"], "server receipt time authority"

    if strat == "append_all_measurements":  # vitals
        return "KEEP_ALL", "two readings are two observations, not a conflict"

    if strat == "version_check_412_to_review":  # order
        expected = context.get("expectedVersion")
        stale = [c for c in candidates if c.get("version") != expected]
        if stale:
            return REVIEW, "stale version -> 412 Precondition Failed to review"
        return candidates[0]["value"], "version matched"

    if strat == "server_authoritative_ledger":  # inventory
        total = sum(c["value"] for c in candidates)
        if total < 0:
            return REVIEW, "ledger would produce negative balance - invariant violation"
        return total, "ledger appended, balance recomputed server-side"

    if strat == "server_authoritative_idempotent":  # billing
        keys = [c.get("idempotencyKey") for c in candidates]
        if len(set(keys)) == 1 and len(keys) > 1:
            return keys[0], "duplicate replay deduped by idempotency key"
        if len(set(keys)) > 1:
            return REVIEW, "distinct charges - no dedupe"
        return candidates[0]["value"], "single charge"

    if strat == "state_machine_monotonic":  # ADT
        rank = rule["statusRank"]
        winner = max(candidates, key=lambda c: rank.get(c["value"], 0))
        return winner["value"], "monotonic state, stale status cannot reopen"

    return REVIEW, "no matching strategy - abstain"


# ---------------------------------------------------------------------------
# Test vectors: (rule, candidates, context, expected_resolution, must_contain)
# ---------------------------------------------------------------------------
CASES = [
    ("R-ALLERGY", [
        {"op": "add", "value": "penicillin", "source": "nurse", "time": 1},
        {"op": "remove", "value": "penicillin", "source": "doctor", "time": 2}],
     {}, "ADDITION_WINS", "evidence"),

    ("R-ALLERGY", [
        {"op": "set", "value": {"reaction": "rash"}, "source": "a", "time": 1},
        {"op": "set", "value": {"reaction": "anaphylaxis"}, "source": "b", "time": 2}],
     {}, REVIEW, "multi-value"),

    ("R-MEDICATION", [
        {"value": {"status": "active", "dose": "10mg"}, "source": "offline", "time": 1},
        {"value": {"status": "stopped", "dose": "10mg"}, "source": "server", "time": 2}],
     {}, "stopped", "flagged"),

    ("R-MEDICATION", [
        {"value": {"status": "active", "dose": "10mg"}, "source": "a", "time": 1},
        {"value": {"status": "active", "dose": "20mg"}, "source": "b", "time": 2}],
     {}, REVIEW, "pharmacist"),

    ("R-LAB_RESULT", [
        {"value": "final", "source": "lab", "time": 1},
        {"value": "corrected", "source": "lab", "time": 2}],
     {}, "corrected", "original_retained=True"),

    ("R-LAB_RESULT", [
        {"value": "corrected", "source": "lab", "time": 1},
        {"value": "preliminary", "source": "lab", "time": 2}],
     {}, "corrected", "status_regression_flagged"),

    # demographics: identifier collision must abstain, not guess
    ("R-DEMOGRAPHICS", [
        {"value": "patient-A", "time": 1, "serverReceipt": 100},
        {"value": "patient-B", "time": 2, "serverReceipt": 200}],
     {"identifier_collision": True}, REVIEW, "error"),

    ("R-DEMOGRAPHICS", [
        {"value": "Patient [updated]", "time": 100, "serverReceipt": 200},
        {"value": "Patient [old]", "time": 500, "serverReceipt": 100}],
     {}, "Patient [updated]", "server receipt"),

    # vitals: keep both
    ("R-VITALS", [
        {"value": 72, "source": "monitor-1", "time": 1},
        {"value": 78, "source": "monitor-2", "time": 2}],
     {}, "KEEP_ALL", "two observations"),

    # order: stale version -> 412
    ("R-ORDER", [
        {"value": "give 10mg", "version": 3, "time": 1},
        {"value": "give 20mg", "version": 4, "time": 2}],
     {"expectedVersion": 4}, REVIEW, "412"),

    # inventory: negative balance is an invariant violation
    ("R-INVENTORY", [
        {"value": -2, "source": "a", "time": 1},
        {"value": -3, "source": "b", "time": 2}],
     {}, REVIEW, "negative"),

    ("R-INVENTORY", [
        {"value": 5, "source": "a", "time": 1},
        {"value": -2, "source": "b", "time": 2}],
     {}, 3, "recomputed"),

    # billing: duplicate replay deduped
    ("R-BILLING", [
        {"value": "charge", "idempotencyKey": "claim-77", "time": 1},
        {"value": "charge", "idempotencyKey": "claim-77", "time": 2}],
     {}, "claim-77", "deduped"),

    # ADT: stale admitted cannot reopen discharged
    ("R-ADT", [
        {"value": "admitted", "source": "offline", "time": 1},
        {"value": "discharged", "source": "server", "time": 2}],
     {}, "discharged", "monotonic"),

    # note: append only
    ("R-CLINICAL_NOTE", [
        {"value": "original note", "source": "a", "time": 1},
        {"value": "edited note", "source": "b", "time": 2}],
     {"category": "corrected"}, "APPEND_ONLY", "original_retained")
]


def main():
    print("=" * 80)
    print("CONFLICT-RULE REGISTRY SPIKE - reference arbiter")
    print("=" * 80)
    passed = failed = 0
    for i, (rid, cands, ctx, expected, fragment) in enumerate(CASES, 1):
        try:
            resolution, detail = arbitrate(rid, cands, ctx)
        except Exception as exc:
            resolution, detail = "ERROR", str(exc)
        ok = resolution == expected and fragment.lower() in detail.lower()
        if ok:
            passed += 1
        else:
            failed += 1
        status = "PASS" if ok else "FAIL"
        print(f"[{status}] C{i:02d} {rid}")
        print(f"        expected='{expected}' contains='{fragment}' | got='{resolution}' detail='{detail}'")
    print("=" * 80)
    print(f"RESULT: {passed} passed, {failed} failed, {len(CASES)} total")
    print("=" * 80)
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    sys.exit(main())

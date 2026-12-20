import 'dart:convert';

import '../domain/models.dart';

/// A single rule from the conflict-rule registry. The registry of record is
/// `research/spikes/conflict-rules.json`; this typed copy is the runtime port
/// used by the review UI. Keep the two in step when a rule changes.
class ConflictRule {
  final String id;
  final String type;
  final String mechanism;
  final String strategy;
  final String reviewRole;
  final Map<String, int> statusRank;
  final Map<String, int> statusPrecedence;
  final bool retainOriginal;

  const ConflictRule({
    required this.id,
    required this.type,
    required this.mechanism,
    required this.strategy,
    required this.reviewRole,
    this.statusRank = const <String, int>{},
    this.statusPrecedence = const <String, int>{},
    this.retainOriginal = false,
  });
}

const Map<String, ConflictRule> kConflictRules = <String, ConflictRule>{
  'R-ALLERGY': ConflictRule(
    id: 'R-ALLERGY', type: 'allergy', mechanism: 'transport_conflict',
    strategy: 'add_wins_or_review', reviewRole: 'clinician',
  ),
  'R-MEDICATION': ConflictRule(
    id: 'R-MEDICATION', type: 'medication_order', mechanism: 'transport_conflict',
    strategy: 'state_machine_plus_field_merge', reviewRole: 'pharmacist',
    statusRank: <String, int>{'stopped': 3, 'held': 2, 'active': 1},
  ),
  'R-LAB_RESULT': ConflictRule(
    id: 'R-LAB_RESULT', type: 'lab_result', mechanism: 'amendment',
    strategy: 'immutable_value_plus_status', reviewRole: 'lab',
    statusPrecedence: <String, int>{
      'preliminary': 1, 'final': 2, 'amended': 3, 'corrected': 4,
    },
    retainOriginal: true,
  ),
  'R-DEMOGRAPHICS': ConflictRule(
    id: 'R-DEMOGRAPHICS', type: 'patient_identity', mechanism: 'transport_conflict',
    strategy: 'field_lww_server_receipt_time_plus_mpi', reviewRole: 'records_clerk',
  ),
  'R-CLINICAL_NOTE': ConflictRule(
    id: 'R-CLINICAL_NOTE', type: 'clinical_note', mechanism: 'amendment',
    strategy: 'append_only_addenda_or_sequence_crdt', reviewRole: 'none_append_only',
  ),
  'R-VITALS': ConflictRule(
    id: 'R-VITALS', type: 'vital_sign', mechanism: 'transport_conflict',
    strategy: 'append_all_measurements', reviewRole: 'device_with_time_sync',
  ),
  'R-ORDER': ConflictRule(
    id: 'R-ORDER', type: 'order', mechanism: 'transport_conflict',
    strategy: 'version_check_412_to_review', reviewRole: 'ordering_clinician',
  ),
  'R-INVENTORY': ConflictRule(
    id: 'R-INVENTORY', type: 'stock_level', mechanism: 'transport_conflict',
    strategy: 'server_authoritative_ledger', reviewRole: 'pharmacy_ledger',
  ),
  'R-BILLING': ConflictRule(
    id: 'R-BILLING', type: 'claim_charge', mechanism: 'transport_conflict',
    strategy: 'server_authoritative_idempotent', reviewRole: 'billing_ledger',
  ),
  'R-ADT': ConflictRule(
    id: 'R-ADT', type: 'encounter_status', mechanism: 'transport_conflict',
    strategy: 'state_machine_monotonic', reviewRole: 'admissions',
    statusRank: <String, int>{'discharged': 3, 'inpatient': 2, 'admitted': 1},
  ),
};

/// The arbiter's explicit abstention. It is never a value that can be stored
/// as a clinical fact — a case with this result must reach a human queue.
class Arbitration {
  final Object? resolution;
  final String detail;

  const Arbitration(this.resolution, this.detail);

  bool get needsReview => resolution == ConflictArbiter.review;

  @override
  String toString() => '${resolution ?? 'none'} — $detail';
}

/// Faithful Dart port of the validated Python reference arbiter.
/// Three mechanisms are deliberately separate: transport conflict,
/// reconciliation and amendment. The arbiter only ADVISES; the UI applies a
/// resolution exclusively through an accountable human decision.
class ConflictArbiter {
  static const String review = 'HUMAN_REVIEW';
  static const String keepAll = 'KEEP_ALL';
  static const String appendOnly = 'APPEND_ONLY';
  static const String additionWins = 'ADDITION_WINS';

  static Arbitration arbitrate(
    String ruleId,
    List<ConflictCandidate> candidates, {
    Map<String, dynamic> context = const <String, dynamic>{},
  }) {
    final rule = kConflictRules[ruleId];
    if (rule == null) {
      return Arbitration(review, 'unknown rule $ruleId - abstain');
    }
    if (candidates.isEmpty) return Arbitration(null, 'no candidates');

    // Amendment: status precedence for results, append-only for notes.
    if (rule.mechanism == 'amendment') {
      if (ruleId == 'R-LAB_RESULT') {
        final ranked = List<ConflictCandidate>.from(candidates)
          ..sort((a, b) => _rank(rule.statusPrecedence, a.value)
              .compareTo(_rank(rule.statusPrecedence, b.value)));
        final winner = ranked.last;
        final winnerRank = _rank(rule.statusPrecedence, winner.value);
        final regressed = candidates.any(
          (c) => !identical(c, winner) &&
              _rank(rule.statusPrecedence, c.value) < winnerRank,
        );
        var detail = 'winner=${winner.value} original_retained=${rule.retainOriginal}';
        if (regressed) detail += ' status_regression_flagged';
        return Arbitration(winner.value, detail);
      }
      return Arbitration(
        appendOnly,
        'original_retained category=${context['category'] ?? 'amended'}',
      );
    }

    switch (rule.strategy) {
      // Allergy: an add wins over a remove; differing values abstain.
      case 'add_wins_or_review':
        final ops = candidates.map((c) => c.op).toSet();
        if (ops.contains('add') && ops.contains('remove')) {
          return Arbitration(
            additionWins, 'addition wins, removal requires evidence',
          );
        }
        final values = candidates.map((c) => _stableJson(c.value)).toSet();
        if (values.length > 1) {
          return Arbitration(review, 'multi-value conflict held for clinician');
        }
        return Arbitration(candidates.first.value, 'single value');

      // Medication: status is a state machine; dose edits are field conflicts.
      case 'state_machine_plus_field_merge':
        final allHaveStatus = candidates.every(
          (c) => c.value is Map && (c.value as Map).containsKey('status'),
        );
        if (!allHaveStatus) {
          return Arbitration(review, 'dose conflict held for pharmacist');
        }
        final statuses = <Object?>{};
        final doses = <Object?>{};
        for (final c in candidates) {
          final m = c.value as Map;
          statuses.add(m['status']);
          doses.add(m['dose']);
        }
        // Equal status with different doses is NOT a status transition.
        if (statuses.length == 1 && doses.length > 1) {
          return Arbitration(review, 'dose conflict held for pharmacist');
        }
        final winner = candidates.reduce((a, b) =>
            _rank(rule.statusRank, (a.value as Map)['status']) >=
                    _rank(rule.statusRank, (b.value as Map)['status'])
                ? a
                : b);
        return Arbitration(
          (winner.value as Map)['status'],
          'highest status rank wins and is flagged',
        );

      // Demographics: server receipt time, never the device clock.
      case 'field_lww_server_receipt_time_plus_mpi':
        if (context['identifier_collision'] == true) {
          return Arbitration(
            review, 'identifier collision with disagreeing values - error',
          );
        }
        final winner = candidates.reduce((a, b) =>
            (a.serverReceipt ?? a.time) >= (b.serverReceipt ?? b.time) ? a : b);
        return Arbitration(winner.value, 'server receipt time authority');

      // Vitals: two readings are two observations, not a conflict.
      case 'append_all_measurements':
        return Arbitration(
          keepAll, 'two readings are two observations, not a conflict',
        );

      // Orders: FHIR optimistic locking. A stale write is a 412 to review.
      case 'version_check_412_to_review':
        final expected = context['expectedVersion'];
        final stale = candidates.where((c) => c.version != expected).toList();
        if (stale.isNotEmpty) {
          return Arbitration(
            review, 'stale version -> 412 Precondition Failed to review',
          );
        }
        return Arbitration(candidates.first.value, 'version matched');

      // Inventory: non-negative stock is an invariant, not a mergeable counter.
      case 'server_authoritative_ledger':
        final total = candidates.fold<num>(
          0, (sum, c) => sum + (c.value is num ? c.value as num : 0),
        );
        if (total < 0) {
          return Arbitration(
            review, 'ledger would produce negative balance - invariant violation',
          );
        }
        return Arbitration(total, 'ledger appended, balance recomputed server-side');

      // Billing: replayed charges are deduped by idempotency key.
      case 'server_authoritative_idempotent':
        final keys = candidates.map((c) => c.idempotencyKey).toList();
        final unique = keys.toSet();
        if (unique.length == 1 && keys.length > 1) {
          return Arbitration(
            keys.first, 'duplicate replay deduped by idempotency key',
          );
        }
        if (unique.length > 1) {
          return Arbitration(review, 'distinct charges - no dedupe');
        }
        return Arbitration(candidates.first.value, 'single charge');

      // ADT: discharge cannot be reopened by a stale offline node.
      case 'state_machine_monotonic':
        final winner = candidates.reduce((a, b) =>
            _rank(rule.statusRank, a.value) >= _rank(rule.statusRank, b.value)
                ? a
                : b);
        return Arbitration(
          winner.value, 'monotonic state, stale status cannot reopen',
        );
    }
    return Arbitration(review, 'no matching strategy - abstain');
  }

  static int _rank(Map<String, int> ranks, Object? value) =>
      value is String ? (ranks[value] ?? 0) : 0;

  /// Deterministic encoding so map key order never changes a conflict decision.
  static String _stableJson(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((k) => k.toString()).toList()..sort();
      return '{${keys.map((k) => '${jsonEncode(k)}:${_stableJson(value[k])}').join(',')}}';
    }
    if (value is List) {
      return '[${value.map(_stableJson).join(',')}]';
    }
    return jsonEncode(value);
  }
}

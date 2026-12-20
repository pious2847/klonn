import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/conflict/conflict_arbiter.dart';
import 'package:klonn/domain/models.dart';

/// Mirrors the 15 vectors in research/spikes/conflict_spike.py so the Dart
/// port cannot silently drift from the validated reference semantics.
void main() {
  final vectors = <({
    String rule,
    List<ConflictCandidate> candidates,
    Map<String, dynamic> context,
    Object? expected,
    String fragment,
  })>[
    (
      rule: 'R-ALLERGY',
      candidates: [
        ConflictCandidate(op: 'add', value: 'penicillin', source: 'nurse', time: 1),
        ConflictCandidate(op: 'remove', value: 'penicillin', source: 'doctor', time: 2),
      ],
      context: const <String, dynamic>{},
      expected: 'ADDITION_WINS',
      fragment: 'evidence',
    ),
    (
      rule: 'R-ALLERGY',
      candidates: [
        ConflictCandidate(op: 'set', value: {'reaction': 'rash'}, source: 'a', time: 1),
        ConflictCandidate(op: 'set', value: {'reaction': 'anaphylaxis'}, source: 'b', time: 2),
      ],
      context: const <String, dynamic>{},
      expected: ConflictArbiter.review,
      fragment: 'multi-value',
    ),
    (
      rule: 'R-MEDICATION',
      candidates: [
        ConflictCandidate(value: {'status': 'active', 'dose': '10mg'}, source: 'offline', time: 1),
        ConflictCandidate(value: {'status': 'stopped', 'dose': '10mg'}, source: 'server', time: 2),
      ],
      context: const <String, dynamic>{},
      expected: 'stopped',
      fragment: 'flagged',
    ),
    (
      rule: 'R-MEDICATION',
      candidates: [
        ConflictCandidate(value: {'status': 'active', 'dose': '10mg'}, source: 'a', time: 1),
        ConflictCandidate(value: {'status': 'active', 'dose': '20mg'}, source: 'b', time: 2),
      ],
      context: const <String, dynamic>{},
      expected: ConflictArbiter.review,
      fragment: 'pharmacist',
    ),
    (
      rule: 'R-LAB_RESULT',
      candidates: [
        ConflictCandidate(value: 'final', source: 'lab', time: 1),
        ConflictCandidate(value: 'corrected', source: 'lab', time: 2),
      ],
      context: const <String, dynamic>{},
      expected: 'corrected',
      fragment: 'original_retained=True',
    ),
    (
      rule: 'R-LAB_RESULT',
      candidates: [
        ConflictCandidate(value: 'corrected', source: 'lab', time: 1),
        ConflictCandidate(value: 'preliminary', source: 'lab', time: 2),
      ],
      context: const <String, dynamic>{},
      expected: 'corrected',
      fragment: 'status_regression_flagged',
    ),
    (
      rule: 'R-DEMOGRAPHICS',
      candidates: [
        ConflictCandidate(value: 'patient-A', time: 1, serverReceipt: 100),
        ConflictCandidate(value: 'patient-B', time: 2, serverReceipt: 200),
      ],
      context: const <String, dynamic>{'identifier_collision': true},
      expected: ConflictArbiter.review,
      fragment: 'error',
    ),
    (
      rule: 'R-DEMOGRAPHICS',
      candidates: [
        ConflictCandidate(value: 'Patient [updated]', time: 100, serverReceipt: 200),
        ConflictCandidate(value: 'Patient [old]', time: 500, serverReceipt: 100),
      ],
      context: const <String, dynamic>{},
      expected: 'Patient [updated]',
      fragment: 'server receipt',
    ),
    (
      rule: 'R-VITALS',
      candidates: [
        ConflictCandidate(value: 72, source: 'monitor-1', time: 1),
        ConflictCandidate(value: 78, source: 'monitor-2', time: 2),
      ],
      context: const <String, dynamic>{},
      expected: 'KEEP_ALL',
      fragment: 'two observations',
    ),
    (
      rule: 'R-ORDER',
      candidates: [
        ConflictCandidate(value: 'give 10mg', version: 3, time: 1),
        ConflictCandidate(value: 'give 20mg', version: 4, time: 2),
      ],
      context: const <String, dynamic>{'expectedVersion': 4},
      expected: ConflictArbiter.review,
      fragment: '412',
    ),
    (
      rule: 'R-INVENTORY',
      candidates: [
        ConflictCandidate(value: -2, source: 'a', time: 1),
        ConflictCandidate(value: -3, source: 'b', time: 2),
      ],
      context: const <String, dynamic>{},
      expected: ConflictArbiter.review,
      fragment: 'negative',
    ),
    (
      rule: 'R-INVENTORY',
      candidates: [
        ConflictCandidate(value: 5, source: 'a', time: 1),
        ConflictCandidate(value: -2, source: 'b', time: 2),
      ],
      context: const <String, dynamic>{},
      expected: 3,
      fragment: 'recomputed',
    ),
    (
      rule: 'R-BILLING',
      candidates: [
        ConflictCandidate(value: 'charge', idempotencyKey: 'claim-77', time: 1),
        ConflictCandidate(value: 'charge', idempotencyKey: 'claim-77', time: 2),
      ],
      context: const <String, dynamic>{},
      expected: 'claim-77',
      fragment: 'deduped',
    ),
    (
      rule: 'R-ADT',
      candidates: [
        ConflictCandidate(value: 'admitted', source: 'offline', time: 1),
        ConflictCandidate(value: 'discharged', source: 'server', time: 2),
      ],
      context: const <String, dynamic>{},
      expected: 'discharged',
      fragment: 'monotonic',
    ),
    (
      rule: 'R-CLINICAL_NOTE',
      candidates: [
        ConflictCandidate(value: 'original note', source: 'a', time: 1),
        ConflictCandidate(value: 'edited note', source: 'b', time: 2),
      ],
      context: const <String, dynamic>{'category': 'corrected'},
      expected: 'APPEND_ONLY',
      fragment: 'original_retained',
    ),
  ];

  for (var i = 0; i < vectors.length; i++) {
    final v = vectors[i];
    test('C${(i + 1).toString().padLeft(2, '0')} ${v.rule}', () {
      final result = ConflictArbiter.arbitrate(
        v.rule, v.candidates, context: v.context,
      );
      expect(result.resolution, v.expected, reason: result.detail);
      expect(
        result.detail.toLowerCase(),
        contains(v.fragment.toLowerCase()),
      );
    });
  }

  test('unknown rules and empty candidate lists abstain', () {
    final unknown = ConflictArbiter.arbitrate('R-UNKNOWN', [
      const ConflictCandidate(value: 'x'),
    ]);
    expect(unknown.needsReview, isTrue);
    final empty = ConflictArbiter.arbitrate('R-ALLERGY', []);
    expect(empty.resolution, isNull);
  });
}

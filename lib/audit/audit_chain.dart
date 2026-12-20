import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../domain/models.dart';

/// Tamper-evident hash chain for the append-only audit log.
///
/// Each event commits to its immediate predecessor, so changing or removing
/// an earlier row breaks verification. Verification is a read-only operation;
/// it never repairs or rewrites the chain.
class AuditChain {
  const AuditChain._();

  static String compute({
    required int sequence,
    required String occurredAt,
    required String actorId,
    required String actorName,
    required String action,
    required String patientId,
    required String policyId,
    required bool allowed,
    required String reason,
    required String context,
    required String? previousHash,
  }) {
    final payload = jsonEncode([
      sequence,
      occurredAt,
      actorId,
      actorName,
      action,
      patientId,
      policyId,
      allowed ? 1 : 0,
      reason,
      context,
      previousHash,
    ]);
    return sha256.convert(utf8.encode(payload)).toString();
  }

  static String forRecord(AuditRecord r, String? previousHash) => compute(
        sequence: r.sequence,
        occurredAt: r.occurredAt,
        actorId: r.actorId,
        actorName: r.actorName,
        action: r.action,
        patientId: r.patientId,
        policyId: r.policyId,
        allowed: r.allowed,
        reason: r.reason,
        context: r.context,
        previousHash: previousHash,
      );

  /// Verifies order, linkage and every hash. Returns the first break found.
  static AuditVerification verify(List<AuditRecord> records) {
    final ordered = [...records]..sort((a, b) => a.sequence.compareTo(b.sequence));
    String? previous;
    for (var i = 0; i < ordered.length; i++) {
      final r = ordered[i];
      if (r.prevHash != previous) {
        return AuditVerification(
          false,
          brokenSequence: r.sequence,
          detail: 'Link broken at sequence ${r.sequence}: expected '
              '${previous ?? 'genesis'}, found ${r.prevHash ?? 'none'}',
        );
      }
      final expected = forRecord(r, previous);
      if (expected != r.hash) {
        return AuditVerification(
          false,
          brokenSequence: r.sequence,
          detail: 'Hash mismatch at sequence ${r.sequence}',
        );
      }
      previous = r.hash;
    }
    return AuditVerification(
      true,
      detail: '${ordered.length} event${ordered.length == 1 ? '' : 's'} verified',
    );
  }
}

class AuditVerification {
  final bool valid;
  final int? brokenSequence;
  final String detail;

  const AuditVerification(this.valid, {this.brokenSequence, required this.detail});
}

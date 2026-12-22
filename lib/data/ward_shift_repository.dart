import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'app_database.dart';
import 'app_repository.dart';
import 'organisation_repository.dart';

/// One ward shift session, from opening through handover to acknowledgement.
///
/// A hospital ward is never "unattended": a shift is opened by a named
/// in-charge, and at close a named colleague must acknowledge the handover
/// before the session reaches `closed`. Every transition is attributed and
/// written to the hash-chained audit log.
class WardShiftSession {
  final String id;
  final String unitId;
  final String shiftDate;
  final String shift;
  final String state; // open | closing | closed
  final String openedBy;
  final String openedAt;
  final int openingCensus;
  final String? closingBy;
  final String? closingAt;
  final String? handoverTo;
  final String? handoverSummary;
  final String? acknowledgedBy;
  final String? acknowledgedAt;
  final int version;

  const WardShiftSession({
    required this.id,
    required this.unitId,
    required this.shiftDate,
    required this.shift,
    required this.state,
    required this.openedBy,
    required this.openedAt,
    required this.openingCensus,
    this.closingBy,
    this.closingAt,
    this.handoverTo,
    this.handoverSummary,
    this.acknowledgedBy,
    this.acknowledgedAt,
    this.version = 1,
  });

  bool get isActive => state == 'open' || state == 'closing';
  bool get awaitsAcknowledgement => state == 'closing';

  factory WardShiftSession.fromRow(Map<String, Object?> row) => WardShiftSession(
        id: row['id']! as String,
        unitId: row['unit_id']! as String,
        shiftDate: row['shift_date'] as String? ?? '',
        shift: row['shift'] as String? ?? '',
        state: row['state'] as String? ?? 'open',
        openedBy: row['opened_by'] as String? ?? '',
        openedAt: row['opened_at'] as String? ?? '',
        openingCensus: (row['opening_census'] as num?)?.toInt() ?? 0,
        closingBy: row['closing_by'] as String?,
        closingAt: row['closing_at'] as String?,
        handoverTo: row['handover_to'] as String?,
        handoverSummary: row['handover_summary'] as String?,
        acknowledgedBy: row['acknowledged_by'] as String?,
        acknowledgedAt: row['acknowledged_at'] as String?,
        version: (row['version'] as num?)?.toInt() ?? 1,
      );
}

/// Persistence and state machine for unit-scoped ward shift sessions.
class WardShiftRepository {
  final AppDatabase _db = AppDatabase();
  final AppRepository _auditRepo;

  WardShiftRepository({AppRepository? auditRepo})
      : _auditRepo = auditRepo ?? AppRepository();

  Future<Database> get _database => _db.database;
  String _now() => DateTime.now().toIso8601String();

  Future<List<WardShiftSession>> sessionsForUnit(
    String unitId, {
    int limit = 10,
  }) async {
    final db = await _database;
    final rows = await db.query(
      'ward_shift_sessions',
      where: 'org_id = ? AND facility_id = ? AND unit_id = ?',
      whereArgs: [
        OrganisationRepository.defaultOrgId,
        OrganisationRepository.defaultFacilityId,
        unitId,
      ],
      orderBy: 'shift_date DESC, opened_at DESC',
      limit: limit,
    );
    return rows.map(WardShiftSession.fromRow).toList();
  }

  Future<WardShiftSession?> activeSession(String unitId) async {
    final all = await sessionsForUnit(unitId, limit: 20);
    for (final s in all) {
      if (s.isActive) return s;
    }
    return null;
  }

  /// Opens a new shift for a unit. There can be only one active session per
  /// unit — a second open is refused until the current handover is acknowledged.
  Future<WardShiftSession> openShift({
    required String unitId,
    required String shift,
    required String openedBy,
    int openingCensus = 0,
    String? shiftDate,
  }) async {
    final db = await _database;
    final now = _now();
    final date = shiftDate ?? now.substring(0, 10);
    if (shift.trim().isEmpty) {
      throw StateError('A named shift is required');
    }
    if (openedBy.trim().isEmpty) {
      throw StateError('The opening in-charge must be named');
    }
    final id = 'wss-${DateTime.now().microsecondsSinceEpoch}';
    await db.transaction((txn) async {
      final existing = await txn.query(
        'ward_shift_sessions',
        where: 'org_id = ? AND facility_id = ? AND unit_id = ? AND state IN (?, ?)',
        whereArgs: [
          OrganisationRepository.defaultOrgId,
          OrganisationRepository.defaultFacilityId,
          unitId,
          'open',
          'closing',
        ],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        throw StateError('This ward already has an active shift');
      }
      await txn.insert('ward_shift_sessions', {
        'id': id,
        'org_id': OrganisationRepository.defaultOrgId,
        'facility_id': OrganisationRepository.defaultFacilityId,
        'unit_id': unitId,
        'shift_date': date,
        'shift': shift.trim(),
        'state': 'open',
        'opened_by': openedBy.trim(),
        'opened_at': now,
        'opening_census': openingCensus,
        'version': 1,
        'created_at': now,
        'updated_at': now,
      });
    });
    await _audit(
      action: 'ward_shift_opened',
      actor: openedBy.trim(),
      sessionId: id,
      reason: 'Opened $shift shift with $openingCensus patients',
      context: {'unit_id': unitId, 'shift_date': date, 'shift': shift.trim()},
    );
    return (await _session(id))!;
  }

  /// Records a handover to a named colleague. The session moves to `closing`
  /// and is not complete until that colleague acknowledges it.
  Future<WardShiftSession> recordHandover({
    required String sessionId,
    required String closingBy,
    required String handoverTo,
    required String summary,
  }) async {
    final db = await _database;
    final now = _now();
    if (handoverTo.trim().isEmpty) {
      throw StateError('The receiving colleague must be named');
    }
    if (summary.trim().isEmpty) {
      throw StateError('A handover summary is required');
    }
    if (closingBy.trim() == handoverTo.trim()) {
      throw StateError('Handover must be given to a different colleague');
    }
    await db.transaction((txn) async {
      final rows = await txn.query(
        'ward_shift_sessions',
        where: 'id = ?',
        whereArgs: [sessionId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Shift session not found');
      final current = rows.first;
      if (current['state'] != 'open') {
        throw StateError('Only an open shift can be handed over');
      }
      await txn.update(
        'ward_shift_sessions',
        {
          'state': 'closing',
          'closing_by': closingBy.trim(),
          'closing_at': now,
          'handover_to': handoverTo.trim(),
          'handover_summary': summary.trim(),
          'version': ((current['version'] as num?)?.toInt() ?? 1) + 1,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [sessionId],
      );
    });
    await _audit(
      action: 'ward_shift_handover_recorded',
      actor: closingBy.trim(),
      sessionId: sessionId,
      reason: 'Handover recorded to ${handoverTo.trim()}',
      context: {'handover_to': handoverTo.trim()},
    );
    return (await _session(sessionId))!;
  }

  /// The named recipient closes the shift by acknowledging the handover.
  Future<WardShiftSession> acknowledgeHandover({
    required String sessionId,
    required String acknowledgedBy,
  }) async {
    final db = await _database;
    final now = _now();
    if (acknowledgedBy.trim().isEmpty) {
      throw StateError('The acknowledging colleague must be named');
    }
    await db.transaction((txn) async {
      final rows = await txn.query(
        'ward_shift_sessions',
        where: 'id = ?',
        whereArgs: [sessionId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Shift session not found');
      final current = rows.first;
      if (current['state'] != 'closing') {
        throw StateError('There is no handover awaiting acknowledgement');
      }
      if ((current['handover_to'] as String?)?.trim() !=
          acknowledgedBy.trim()) {
        throw StateError('Only the named receiving colleague can acknowledge');
      }
      await txn.update(
        'ward_shift_sessions',
        {
          'state': 'closed',
          'acknowledged_by': acknowledgedBy.trim(),
          'acknowledged_at': now,
          'version': ((current['version'] as num?)?.toInt() ?? 1) + 1,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [sessionId],
      );
    });
    await _audit(
      action: 'ward_shift_acknowledged',
      actor: acknowledgedBy.trim(),
      sessionId: sessionId,
      reason: 'Acknowledged ward shift handover',
      context: const {},
    );
    return (await _session(sessionId))!;
  }

  Future<WardShiftSession?> _session(String id) async {
    final db = await _database;
    final rows = await db.query(
      'ward_shift_sessions',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : WardShiftSession.fromRow(rows.first);
  }

  Future<void> _audit({
    required String action,
    required String actor,
    required String sessionId,
    required String reason,
    required Map<String, Object?> context,
  }) async {
    await _auditRepo.appendAudit(
      actorId: actor,
      actorName: actor,
      action: action,
      policyId: 'ward-shift-workflow',
      allowed: true,
      reason: reason,
      context: jsonEncode({'session_id': sessionId, ...context}),
    );
  }
}

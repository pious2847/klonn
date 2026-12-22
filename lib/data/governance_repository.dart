import 'package:sqflite/sqflite.dart';

import 'app_database.dart';
import 'organisation_repository.dart';

/// Governance and communication surface for the hospital: notifications,
/// incident reporting, quality indicators and delegated authority.
///
/// Every read and write is scoped to the local tenant and facility, matching
/// the other repositories in this project. An optional [AppDatabase] can be
/// supplied so tests can share an existing connection.
class GovernanceRepository {
  final AppDatabase _db;

  GovernanceRepository({AppDatabase? db}) : _db = db ?? AppDatabase();

  Future<Database> get _database => _db.database;
  String _now() => DateTime.now().toIso8601String();
  String get _org => OrganisationRepository.defaultOrgId;
  String get _fac => OrganisationRepository.defaultFacilityId;

  static const String statusUnread = 'unread';
  static const String statusRead = 'read';
  static const String statusAcknowledged = 'acknowledged';

  /// The only legal incident transitions. Skipped and reversed steps are
  /// rejected by [advanceIncident].
  static const Map<String, String> incidentTransitions = <String, String>{
    'open': 'investigating',
    'investigating': 'resolved',
    'resolved': 'closed',
  };

  /// Ratio of actual to target: >= 95% on track, >= 80% watch, else off track.
  static String qualityStatusFor(num target, num actual) {
    final ratio = target == 0 ? (actual == 0 ? 1.0 : 0.0) : actual / target;
    if (ratio >= 0.95) return 'on_track';
    if (ratio >= 0.8) return 'watch';
    return 'off_track';
  }

  /// A delegation whose end time has passed is expired even if the stored
  /// status is still 'active'.
  static String effectiveDelegationStatus(Map<String, Object?> row) {
    final stored = row['status'] as String? ?? 'active';
    if (stored == 'revoked') return 'revoked';
    final ends = DateTime.tryParse((row['ends_at'] as String?) ?? '');
    if (ends != null && ends.isBefore(DateTime.now())) return 'expired';
    return 'active';
  }

  Future<void> ensureSeed() async {
    await OrganisationRepository().ensureSeed();
    final db = await _database;
    final existing = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM notifications WHERE org_id = ? AND facility_id = ?',
      [_org, _fac],
    );
    if (((existing.first['n'] as int?) ?? 0) > 0) return;

    final now = DateTime.now();
    final stamp = now.toIso8601String();
    final batch = db.batch();

    for (var i = 0; i < _notifications.length; i++) {
      final n = _notifications[i];
      final status = n[8] as String;
      final created = now.subtract(Duration(minutes: i)).toIso8601String();
      batch.insert('notifications', {
        'id': n[0],
        'org_id': _org,
        'facility_id': _fac,
        'type': n[1],
        'title': n[2],
        'body': n[3],
        'recipient_id': n[4],
        'recipient_role': n[5],
        'entity': n[6],
        'entity_id': n[7],
        'status': status,
        'read_at': status == statusUnread ? null : created,
        'acknowledged_at': status == statusAcknowledged ? created : null,
        'created_at': created,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }

    for (final r in _incidents) {
      final created = now
          .subtract(Duration(minutes: r[12] as int))
          .toIso8601String();
      batch.insert('incident_reports', {
        'id': r[0],
        'org_id': _org,
        'facility_id': _fac,
        'unit_id': r[1],
        'title': r[2],
        'description': r[3],
        'category': r[4],
        'severity': r[5],
        'status': r[6],
        'reported_by': r[7],
        'assigned_to': r[8],
        'resolution': r[9],
        'resolved_at': r[10],
        'version': r[11],
        'created_at': created,
        'updated_at': created,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }

    for (final q in _indicators) {
      batch.insert('quality_indicators', {
        'id': q[0],
        'org_id': _org,
        'facility_id': _fac,
        'department_id': q[1],
        'code': q[2],
        'name': q[3],
        'target': q[4],
        'actual': q[5],
        'period': q[6],
        'status': qualityStatusFor(q[4] as num, q[5] as num),
        'measured_at': stamp,
        'created_at': stamp,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }

    for (var i = 0; i < _delegations.length; i++) {
      final d = _delegations[i];
      // One current delegation and one already-expired delegation, computed
      // relative to now so the demonstration stays correct on any date.
      final starts = i == 0
          ? now.subtract(const Duration(days: 50))
          : now.subtract(const Duration(days: 365));
      final ends = i == 0
          ? now.add(const Duration(days: 345))
          : now.subtract(const Duration(days: 174));
      batch.insert('delegated_permissions', {
        'id': d[0],
        'org_id': _org,
        'facility_id': _fac,
        'from_user_id': d[1],
        'to_user_id': d[2],
        'permission': d[3],
        'unit_id': d[4],
        'starts_at': starts.toIso8601String(),
        'ends_at': ends.toIso8601String(),
        'reason': d[5],
        'status': d[6],
        'created_at': stamp,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }

    await batch.commit(noResult: true);
  }

  // ---------------------------------------------------------------------------
  // Notifications
  // ---------------------------------------------------------------------------

  Future<List<Map<String, Object?>>> listNotifications({String? status}) async {
    final db = await _database;
    if (status == null) {
      return db.query(
        'notifications',
        where: 'org_id = ? AND facility_id = ?',
        whereArgs: [_org, _fac],
        orderBy: 'created_at DESC',
      );
    }
    return db.query(
      'notifications',
      where: 'org_id = ? AND facility_id = ? AND status = ?',
      whereArgs: [_org, _fac, status],
      orderBy: 'created_at DESC',
    );
  }

  Future<String> createNotification({
    required String type,
    required String title,
    String body = '',
    String? recipientId,
    String? recipientRole,
    String? entity,
    String? entityId,
    String status = statusUnread,
  }) async {
    final db = await _database;
    final id = 'notif-${DateTime.now().microsecondsSinceEpoch}';
    final now = _now();
    await db.insert('notifications', {
      'id': id,
      'org_id': _org,
      'facility_id': _fac,
      'type': type,
      'title': title,
      'body': body,
      'recipient_id': recipientId,
      'recipient_role': recipientRole,
      'entity': entity,
      'entity_id': entityId,
      'status': status,
      'read_at': status == statusUnread ? null : now,
      'acknowledged_at': status == statusAcknowledged ? now : null,
      'created_at': now,
    });
    return id;
  }

  /// Returns an error message, or null on success. Marking an already-read or
  /// acknowledged notification is a harmless no-op.
  Future<String?> markRead(String id) async {
    final db = await _database;
    final changed = await db.update(
      'notifications',
      {'status': statusRead, 'read_at': _now()},
      where: 'org_id = ? AND facility_id = ? AND id = ? AND status = ?',
      whereArgs: [_org, _fac, id, statusUnread],
    );
    if (changed > 0) return null;
    return (await _exists('notifications', id))
        ? null
        : 'Notification not found';
  }

  Future<String?> acknowledge(String id) async {
    final db = await _database;
    final changed = await db.update(
      'notifications',
      {
        'status': statusAcknowledged,
        'read_at': _now(),
        'acknowledged_at': _now(),
      },
      where: 'org_id = ? AND facility_id = ? AND id = ? AND status IN (?, ?)',
      whereArgs: [_org, _fac, id, statusUnread, statusRead],
    );
    if (changed > 0) return null;
    return (await _exists('notifications', id))
        ? null
        : 'Notification not found';
  }

  Future<int> unreadCount() async {
    final db = await _database;
    final rows = await db.rawQuery(
      "SELECT COUNT(*) AS n FROM notifications WHERE org_id = ? AND facility_id = ? AND status = 'unread'",
      [_org, _fac],
    );
    return (rows.first['n'] as int?) ?? 0;
  }

  // ---------------------------------------------------------------------------
  // Incidents
  // ---------------------------------------------------------------------------

  Future<List<Map<String, Object?>>> listIncidents({String? status}) async {
    final db = await _database;
    if (status == null) {
      return db.query(
        'incident_reports',
        where: 'org_id = ? AND facility_id = ?',
        whereArgs: [_org, _fac],
        orderBy: 'created_at DESC',
      );
    }
    return db.query(
      'incident_reports',
      where: 'org_id = ? AND facility_id = ? AND status = ?',
      whereArgs: [_org, _fac, status],
      orderBy: 'created_at DESC',
    );
  }

  Future<String> createIncident({
    required String title,
    String description = '',
    String? unitId,
    String category = 'safety',
    String severity = 'low',
    required String reportedBy,
    String? assignedTo,
  }) async {
    final db = await _database;
    final id = 'inc-${DateTime.now().microsecondsSinceEpoch}';
    final now = _now();
    await db.insert('incident_reports', {
      'id': id,
      'org_id': _org,
      'facility_id': _fac,
      'unit_id': unitId,
      'title': title,
      'description': description,
      'category': category,
      'severity': severity,
      'status': 'open',
      'reported_by': reportedBy,
      'assigned_to': assignedTo,
      'version': 1,
      'created_at': now,
      'updated_at': now,
    });
    return id;
  }

  Future<String?> assignIncident(String id, String assignee) async {
    final db = await _database;
    String? error;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'incident_reports',
        where: 'org_id = ? AND facility_id = ? AND id = ?',
        whereArgs: [_org, _fac, id],
        limit: 1,
      );
      if (rows.isEmpty) {
        error = 'Incident not found';
        return;
      }
      final row = rows.first;
      if (row['status'] as String == 'closed') {
        error = 'A closed incident cannot be reassigned';
        return;
      }
      await txn.update(
        'incident_reports',
        {
          'assigned_to': assignee,
          'version': (row['version'] as int) + 1,
          'updated_at': _now(),
        },
        where: 'org_id = ? AND facility_id = ? AND id = ?',
        whereArgs: [_org, _fac, id],
      );
    });
    return error;
  }

  /// Moves an incident one step through open -> investigating -> resolved ->
  /// closed. A resolution is mandatory before an incident can be resolved, and
  /// a closed incident cannot be reopened or advanced again.
  Future<String?> advanceIncident(
    String id,
    String nextStatus, {
    required String actor,
    String? resolution,
  }) async {
    final db = await _database;
    String? error;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'incident_reports',
        where: 'org_id = ? AND facility_id = ? AND id = ?',
        whereArgs: [_org, _fac, id],
        limit: 1,
      );
      if (rows.isEmpty) {
        error = 'Incident not found';
        return;
      }
      final row = rows.first;
      final current = row['status'] as String;
      final expected = incidentTransitions[current];
      if (expected == null) {
        error = 'No further step available';
        return;
      }
      if (nextStatus != expected) {
        error = 'Invalid transition: $current to $nextStatus';
        return;
      }
      if (nextStatus == 'resolved' &&
          (resolution == null || resolution.trim().isEmpty)) {
        error = 'A resolution is required before an incident can be resolved';
        return;
      }
      final now = _now();
      final values = <String, Object?>{
        'status': nextStatus,
        'version': (row['version'] as int) + 1,
        'updated_at': now,
      };
      if (nextStatus == 'resolved') {
        values['resolution'] = resolution!.trim();
        values['resolved_at'] = now;
      }
      await txn.update(
        'incident_reports',
        values,
        where: 'org_id = ? AND facility_id = ? AND id = ?',
        whereArgs: [_org, _fac, id],
      );
      // `actor` is the named authority for this transition; the incident
      // schema records the resulting status, resolution and version.
    });
    return error;
  }

  // ---------------------------------------------------------------------------
  // Quality indicators
  // ---------------------------------------------------------------------------

  Future<List<Map<String, Object?>>> listQualityIndicators() async {
    final db = await _database;
    return db.query(
      'quality_indicators',
      where: 'org_id = ? AND facility_id = ?',
      whereArgs: [_org, _fac],
      orderBy: 'code',
    );
  }

  Future<String?> recordMeasurement(
    String id,
    num actual, {
    required String period,
  }) async {
    final db = await _database;
    final rows = await db.query(
      'quality_indicators',
      where: 'org_id = ? AND facility_id = ? AND id = ?',
      whereArgs: [_org, _fac, id],
      limit: 1,
    );
    if (rows.isEmpty) return 'Indicator not found';
    final target = (rows.first['target'] as num?) ?? 0;
    await db.update(
      'quality_indicators',
      {
        'actual': actual,
        'period': period,
        'status': qualityStatusFor(target, actual),
        'measured_at': _now(),
      },
      where: 'org_id = ? AND facility_id = ? AND id = ?',
      whereArgs: [_org, _fac, id],
    );
    return null;
  }

  // ---------------------------------------------------------------------------
  // Delegated permissions
  // ---------------------------------------------------------------------------

  Future<List<Map<String, Object?>>> listDelegations() async {
    final db = await _database;
    final rows = await db.query(
      'delegated_permissions',
      where: 'org_id = ? AND facility_id = ?',
      whereArgs: [_org, _fac],
      orderBy: 'starts_at DESC',
    );
    return [
      for (final row in rows)
        <String, Object?>{
          ...row,
          'effective_status': effectiveDelegationStatus(row),
        },
    ];
  }

  /// Creates a bounded delegation. Throws [ArgumentError] when the end time is
  /// not after the start time, mirroring the fail-fast style of the supply
  /// repository for invalid governance records.
  Future<String> createDelegation({
    required String fromUserId,
    required String toUserId,
    required String permission,
    String? unitId,
    required DateTime startsAt,
    required DateTime endsAt,
    String reason = '',
  }) async {
    if (!endsAt.isAfter(startsAt)) {
      throw ArgumentError('Delegation end must be after the start time');
    }
    final db = await _database;
    final id = 'del-${DateTime.now().microsecondsSinceEpoch}';
    await db.insert('delegated_permissions', {
      'id': id,
      'org_id': _org,
      'facility_id': _fac,
      'from_user_id': fromUserId,
      'to_user_id': toUserId,
      'permission': permission,
      'unit_id': unitId,
      'starts_at': startsAt.toIso8601String(),
      'ends_at': endsAt.toIso8601String(),
      'reason': reason,
      'status': 'active',
      'created_at': _now(),
    });
    return id;
  }

  Future<String?> revokeDelegation(String id) async {
    final db = await _database;
    final changed = await db.update(
      'delegated_permissions',
      {'status': 'revoked'},
      where: 'org_id = ? AND facility_id = ? AND id = ? AND status = ?',
      whereArgs: [_org, _fac, id, 'active'],
    );
    if (changed > 0) return null;
    return (await _exists('delegated_permissions', id))
        ? 'Delegation is no longer active'
        : 'Delegation not found';
  }

  // ---------------------------------------------------------------------------
  // Summary
  // ---------------------------------------------------------------------------

  Future<Map<String, int>> governanceSummary() async {
    final db = await _database;

    Future<int> scalar(String sql, List<Object?> args) async {
      final rows = await db.rawQuery(sql, args);
      return (rows.first['n'] as int?) ?? 0;
    }

    final unread = await scalar(
      "SELECT COUNT(*) AS n FROM notifications WHERE org_id = ? AND facility_id = ? AND status = 'unread'",
      [_org, _fac],
    );
    final openIncidents = await scalar(
      "SELECT COUNT(*) AS n FROM incident_reports WHERE org_id = ? AND facility_id = ? AND status = 'open'",
      [_org, _fac],
    );
    final offTrack = await scalar(
      "SELECT COUNT(*) AS n FROM quality_indicators WHERE org_id = ? AND facility_id = ? AND status = 'off_track'",
      [_org, _fac],
    );
    final delegations = await listDelegations();
    final activeDelegations = delegations
        .where((d) => effectiveDelegationStatus(d) == 'active')
        .length;

    return <String, int>{
      'unreadNotifications': unread,
      'openIncidents': openIncidents,
      'offTrackIndicators': offTrack,
      'activeDelegations': activeDelegations,
    };
  }

  Future<bool> _exists(String table, String id) async {
    final db = await _database;
    final rows = await db.query(
      table,
      where: 'org_id = ? AND facility_id = ? AND id = ?',
      whereArgs: [_org, _fac, id],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  // ---------------------------------------------------------------------------
  // Seed data (Ghana district-hospital sample)
  // ---------------------------------------------------------------------------

  static const List<List<Object?>> _notifications = [
    [
      'notif-001',
      'stock_alert',
      'Ward stock alert - IV fluids',
      'Female Medical Ward is below the reorder level for normal saline 1L.',
      'EMP-00045',
      'ward_in_charge',
      'unit',
      'unit-fmw',
      'unread',
    ],
    [
      'notif-002',
      'incident_followup',
      'Incident follow-up required',
      'The patient fall in the Female Medical Ward is awaiting investigation notes.',
      'EMP-00045',
      'ward_in_charge',
      'incident',
      'inc-001',
      'unread',
    ],
    [
      'notif-003',
      'quality_target',
      'Quality target review',
      'Hand hygiene compliance is being reviewed against the 95 percent target.',
      null,
      'quality_committee',
      'quality',
      'qi-hand-hygiene',
      'read',
    ],
    [
      'notif-004',
      'delegation',
      'Delegation of authority',
      'Acting in-charge authority has been granted for the ward during annual leave.',
      'EMP-00088',
      null,
      'delegation',
      'del-001',
      'acknowledged',
    ],
    [
      'notif-005',
      'stock_alert',
      'Pharmacy restock notice',
      'The central medical store confirmed the IV fluids replenishment order.',
      null,
      'pharmacist',
      'supply',
      'store-main',
      'read',
    ],
  ];

  static const List<List<Object?>> _incidents = [
    [
      'inc-001',
      'unit-fmw',
      'Patient fall in Female Medical Ward',
      'Patient slipped near the bathroom after evening rounds; no fracture suspected.',
      'safety',
      'high',
      'open',
      'EMP-00131',
      null,
      null,
      null,
      1,
      0,
    ],
    [
      'inc-002',
      'unit-icu',
      'Oxygen supply interruption in ICU',
      'Central oxygen pressure dropped for eight minutes; cylinders were deployed.',
      'equipment',
      'high',
      'investigating',
      'EMP-00102',
      'EMP-00045',
      null,
      null,
      2,
      40,
    ],
    [
      'inc-003',
      'unit-pharm',
      'Medication near-miss in Pharmacy',
      'Look-alike packaging nearly caused a dispensing error; labelling corrected.',
      'medication',
      'medium',
      'resolved',
      'EMP-00190',
      'EMP-00190',
      'Labelling separated and staff briefed.',
      '2026-12-14T09:20:00.000',
      3,
      2880,
    ],
    [
      'inc-004',
      'unit-theatre',
      'Minor burn in Theatre Suite',
      'A small iodine burn was treated immediately; no escalation required.',
      'safety',
      'low',
      'closed',
      'EMP-00201',
      'EMP-00201',
      'First aid administered and the incident was reviewed.',
      '2026-12-10T14:05:00.000',
      4,
      5760,
    ],
  ];

  static const List<List<Object?>> _indicators = [
    [
      'qi-hand-hygiene',
      'dep-nursing',
      'QI-HH',
      'Hand hygiene compliance',
      95.0,
      96.0,
      '2026-12',
    ],
    [
      'qi-appointment',
      'dep-medicine',
      'QI-APPT',
      'Appointment adherence',
      90.0,
      79.0,
      '2026-12',
    ],
    [
      'qi-lab-tat',
      'dep-support',
      'QI-TAT',
      'Laboratory turnaround compliance',
      95.0,
      70.0,
      '2026-12',
    ],
    [
      'qi-immunisation',
      'dep-nursing',
      'QI-IMM',
      'Immunisation coverage',
      90.0,
      92.0,
      '2026-12',
    ],
    [
      'qi-handover',
      'dep-nursing',
      'QI-HO',
      'Handover completion rate',
      100.0,
      88.0,
      '2026-12',
    ],
  ];

  static const List<List<Object?>> _delegations = [
    [
      'del-001',
      'EMP-00210',
      'EMP-00045',
      'manageOrganisation',
      'unit-fmw',
      'Acting in-charge cover during annual leave',
      'active',
    ],
    [
      'del-002',
      'EMP-00210',
      'EMP-00088',
      'manageOrganisation',
      'unit-fmw',
      'Short-term cover for the ward in-charge',
      'active',
    ],
  ];
}

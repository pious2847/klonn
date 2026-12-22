import 'package:sqflite/sqflite.dart';

import 'app_database.dart';
import 'organisation_repository.dart';

/// Severity of an operational alert surfaced on the executive dashboard.
enum ExecutiveAlertSeverity { critical, warning, info }

extension ExecutiveAlertSeverityX on ExecutiveAlertSeverity {
  String get label => switch (this) {
    ExecutiveAlertSeverity.critical => 'Critical',
    ExecutiveAlertSeverity.warning => 'Warning',
    ExecutiveAlertSeverity.info => 'Info',
  };

  int get rank => switch (this) {
    ExecutiveAlertSeverity.critical => 0,
    ExecutiveAlertSeverity.warning => 1,
    ExecutiveAlertSeverity.info => 2,
  };
}

/// A real bed census for one ward, derived from the `beds` table.
class WardOccupancy {
  final String ward;
  final int total;
  final int occupied;
  final int available;
  final int awaitingCleaning;
  final int outOfService;

  const WardOccupancy({
    required this.ward,
    required this.total,
    required this.occupied,
    required this.available,
    required this.awaitingCleaning,
    required this.outOfService,
  });

  /// Beds that can hold a patient. Out-of-service beds are excluded so a
  /// closed ward does not artificially depress the occupancy rate.
  int get patientBeds => total - outOfService;

  double get occupancyPercent =>
      patientBeds > 0 ? occupied * 100 / patientBeds : 0;
}

/// One point in the daily encounter series. [date] is local `yyyy-MM-dd`.
class TrendPoint {
  final String date;
  final String label;
  final int count;

  const TrendPoint({
    required this.date,
    required this.label,
    required this.count,
  });
}

/// A derived, actionable item. [target] is a navigation section id from
/// `kNavItems`, so the shell can take the operator straight to the worklist.
class ExecutiveAlert {
  final String id;
  final ExecutiveAlertSeverity severity;
  final String title;
  final String detail;
  final String target;

  const ExecutiveAlert({
    required this.id,
    required this.severity,
    required this.title,
    required this.detail,
    required this.target,
  });
}

/// A point-in-time operations snapshot. Every value is computed from local
/// SQLite rows; nothing is a placeholder or a random number.
class ExecutiveSnapshot {
  final DateTime asOf;

  // Patients and encounters
  final int totalPatients;
  final int activeEncounters;
  final int admissionsToday;
  final int dischargesToday;
  final double averageLengthOfStay;

  // Beds
  final int totalBeds;
  final int occupiedBeds;
  final int availableBeds;
  final int awaitingCleaningBeds;
  final int outOfServiceBeds;
  final double occupancyPercent;
  final List<WardOccupancy> wards;

  // Patient flow
  final int appointmentsToday;
  final int checkedInToday;
  final int queueLength;
  final int longestWaitMinutes;

  // Clinical workload
  final int pendingOrders;
  final int overdueTasks;
  final int labSpecimensInFlight;
  final int imagingPending;

  // Pharmacy and supply
  final int lowStockItems;
  final int expiredBatches;
  final int openRequisitions;
  final int pendingPurchaseOrders;

  // Finance (GHS)
  final int claimsSubmitted;
  final int claimsApproved;
  final int claimsRejected;
  final double claimsSubmittedValue;
  final double claimsApprovedValue;
  final double claimsRejectedValue;
  final int stalledClaims;
  final double outstandingPatientBills;

  // Governance
  final int unreadNotifications;
  final int openIncidents;
  final int offTrackIndicators;

  const ExecutiveSnapshot({
    required this.asOf,
    required this.totalPatients,
    required this.activeEncounters,
    required this.admissionsToday,
    required this.dischargesToday,
    required this.averageLengthOfStay,
    required this.totalBeds,
    required this.occupiedBeds,
    required this.availableBeds,
    required this.awaitingCleaningBeds,
    required this.outOfServiceBeds,
    required this.occupancyPercent,
    required this.wards,
    required this.appointmentsToday,
    required this.checkedInToday,
    required this.queueLength,
    required this.longestWaitMinutes,
    required this.pendingOrders,
    required this.overdueTasks,
    required this.labSpecimensInFlight,
    required this.imagingPending,
    required this.lowStockItems,
    required this.expiredBatches,
    required this.openRequisitions,
    required this.pendingPurchaseOrders,
    required this.claimsSubmitted,
    required this.claimsApproved,
    required this.claimsRejected,
    required this.claimsSubmittedValue,
    required this.claimsApprovedValue,
    required this.claimsRejectedValue,
    required this.stalledClaims,
    required this.outstandingPatientBills,
    required this.unreadNotifications,
    required this.openIncidents,
    required this.offTrackIndicators,
  });

  /// True when the local workstation has no operational data at all.
  bool get isEmpty =>
      totalPatients == 0 &&
      activeEncounters == 0 &&
      totalBeds == 0 &&
      appointmentsToday == 0;
}

/// Read-heavy aggregation layer for the executive overview.
///
/// SQL lives only here. Every query is scoped to the local tenant, using
/// `facility_id` only on tables that actually carry it. A metric that cannot
/// be derived from the current schema is reported as zero rather than faked.
class ExecutiveRepository {
  final AppDatabase _db = AppDatabase();
  Future<Database> get _database => _db.database;

  static const String orgId = OrganisationRepository.defaultOrgId;
  static const String facilityId = OrganisationRepository.defaultFacilityId;

  /// PRAGMA results are stable for the life of a process, so cache them.
  final Map<String, Set<String>> _columnCache = {};
  final Set<String> _tableCache = {};

  static const List<String> _weekdays = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  String _dateOnly(DateTime value) => value.toIso8601String().substring(0, 10);

  Future<bool> _hasTable(Database db, String table) async {
    if (_tableCache.contains(table)) return true;
    final rows = await db.rawQuery(
      "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
      [table],
    );
    if (rows.isEmpty) return false;
    _tableCache.add(table);
    return true;
  }

  Future<Set<String>> _columns(Database db, String table) async {
    final cached = _columnCache[table];
    if (cached != null) return cached;
    final rows = await db.rawQuery('PRAGMA table_info($table)');
    final names = rows.map((r) => r['name'] as String).toSet();
    _columnCache[table] = names;
    return names;
  }

  /// Runs a scalar query, returning zero when a required table or column is
  /// absent (e.g. a partially upgraded database). Never throws on optional
  /// columns, and never divides by zero.
  Future<double> _scalar(
    Database db,
    String sql,
    List<Object?> args, {
    Map<String, Set<String>> requires = const {},
  }) async {
    for (final entry in requires.entries) {
      if (!await _hasTable(db, entry.key)) return 0;
      final columns = await _columns(db, entry.key);
      if (entry.value.any((c) => !columns.contains(c))) return 0;
    }
    final rows = await db.rawQuery(sql, args);
    if (rows.isEmpty) return 0;
    final value = rows.first.values.first;
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
  }

  Future<int> _count(
    Database db,
    String sql,
    List<Object?> args, {
    Map<String, Set<String>> requires = const {},
  }) async => (await _scalar(db, sql, args, requires: requires)).round();

  Future<List<Map<String, Object?>>> _rows(
    Database db,
    String sql,
    List<Object?> args, {
    required Map<String, Set<String>> requires,
  }) async {
    for (final entry in requires.entries) {
      if (!await _hasTable(db, entry.key)) {
        return const <Map<String, Object?>>[];
      }
      final columns = await _columns(db, entry.key);
      if (entry.value.any((c) => !columns.contains(c))) {
        return const <Map<String, Object?>>[];
      }
    }
    return db.rawQuery(sql, args);
  }

  /// Builds the full dashboard snapshot in one pass over the local database.
  Future<ExecutiveSnapshot> loadSnapshot() async {
    final db = await _database;
    final now = DateTime.now();
    final today = _dateOnly(now);
    final sevenDaysAgo = _dateOnly(now.subtract(const Duration(days: 7)));

    final totalPatients = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM patients
      WHERE org_id = ? AND merged_into IS NULL
    ''',
      [orgId],
    );
    final activeEncounters = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM encounters
      WHERE org_id = ? AND facility_id = ? AND status = 'active'
    ''',
      [orgId, facilityId],
    );
    final admissionsToday = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM encounters
      WHERE org_id = ? AND facility_id = ?
        AND admitted_at IS NOT NULL AND substr(admitted_at, 1, 10) = ?
    ''',
      [orgId, facilityId, today],
    );
    final dischargesToday = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM encounters
      WHERE org_id = ? AND facility_id = ?
        AND discharged_at IS NOT NULL AND substr(discharged_at, 1, 10) = ?
    ''',
      [orgId, facilityId, today],
      requires: {
        'encounters': {'discharged_at'},
      },
    );
    final rawLos = await _scalar(
      db,
      '''
      SELECT COALESCE(AVG(julianday(discharged_at) - julianday(admitted_at)), 0) AS v
      FROM encounters
      WHERE org_id = ? AND facility_id = ?
        AND admitted_at IS NOT NULL AND discharged_at IS NOT NULL
        AND julianday(discharged_at) >= julianday(admitted_at)
    ''',
      [orgId, facilityId],
      requires: {
        'encounters': {'discharged_at', 'admitted_at'},
      },
    );
    final averageLengthOfStay = (rawLos * 10).round() / 10;

    final wards = await wardOccupancy();
    final totalBeds = wards.fold<int>(0, (sum, w) => sum + w.total);
    final occupiedBeds = wards.fold<int>(0, (sum, w) => sum + w.occupied);
    final availableBeds = wards.fold<int>(0, (sum, w) => sum + w.available);
    final awaitingCleaningBeds = wards.fold<int>(
      0,
      (sum, w) => sum + w.awaitingCleaning,
    );
    final outOfServiceBeds = wards.fold<int>(
      0,
      (sum, w) => sum + w.outOfService,
    );
    final patientBeds = totalBeds - outOfServiceBeds;
    final occupancyPercent = patientBeds > 0
        ? occupiedBeds * 100 / patientBeds
        : 0.0;

    final appointmentsToday = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM appointments
      WHERE org_id = ? AND substr(scheduled_at, 1, 10) = ?
    ''',
      [orgId, today],
    );
    final checkedInToday = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM appointments
      WHERE org_id = ? AND checked_in_at IS NOT NULL
        AND substr(checked_in_at, 1, 10) = ?
    ''',
      [orgId, today],
    );
    final queueLength = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM queue_entries
      WHERE org_id = ? AND status = 'waiting'
    ''',
      [orgId],
    );
    final rawWait = await _scalar(
      db,
      '''
      SELECT COALESCE(MAX((julianday('now') - julianday(checked_in_at)) * 1440), 0) AS v
      FROM queue_entries
      WHERE org_id = ? AND status = 'waiting' AND checked_in_at IS NOT NULL
    ''',
      [orgId],
    );
    final longestWaitMinutes = rawWait < 0 ? 0 : rawWait.round();

    final pendingOrders = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM orders
      WHERE org_id = ? AND status = 'pending'
    ''',
      [orgId],
    );
    final overdueTasks = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM care_plan_interventions
      WHERE org_id = ? AND due_date IS NOT NULL
        AND substr(due_date, 1, 10) < ?
        AND status IN ('planned', 'in_progress')
    ''',
      [orgId, today],
      requires: {
        'care_plan_interventions': {'due_date', 'status'},
      },
    );
    final labSpecimensInFlight = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM lab_specimens
      WHERE org_id = ? AND status IN ('collected', 'accessioned', 'in_lab')
    ''',
      [orgId],
      requires: {
        'lab_specimens': {'status'},
      },
    );
    final imagingPending = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM orders
      WHERE org_id = ? AND order_type = 'imaging'
        AND status IN ('pending', 'in_progress')
    ''',
      [orgId],
    );

    // "Low stock" matches the pharmacy surface: an active formulary item with
    // no available, unexpired batch carrying quantity on hand.
    final lowStockItems = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM formulary_items f
      WHERE f.org_id = ? AND f.status = 'active'
        AND NOT EXISTS (
          SELECT 1 FROM stock_batches b
          WHERE b.org_id = f.org_id AND b.formulary_id = f.id
            AND b.status = 'available' AND b.quantity_on_hand > 0
            AND substr(b.expiry_date, 1, 10) >= ?
        )
    ''',
      [orgId, today],
      requires: {
        'formulary_items': {'status', 'id'},
        'stock_batches': {
          'formulary_id',
          'status',
          'quantity_on_hand',
          'expiry_date',
        },
      },
    );
    final expiredBatches = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM stock_batches
      WHERE org_id = ? AND status = 'available' AND quantity_on_hand > 0
        AND substr(expiry_date, 1, 10) < ?
    ''',
      [orgId, today],
      requires: {
        'stock_batches': {'status', 'quantity_on_hand', 'expiry_date'},
      },
    );
    final openRequisitions = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM purchase_requisitions
      WHERE org_id = ? AND facility_id = ?
        AND status IN ('draft', 'submitted', 'approved')
    ''',
      [orgId, facilityId],
    );
    final pendingPurchaseOrders = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM purchase_orders
      WHERE org_id = ? AND facility_id = ?
        AND status IN ('draft', 'issued')
    ''',
      [orgId, facilityId],
    );

    final claimsSubmitted = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM claims
      WHERE org_id = ? AND facility_id = ? AND status = 'submitted'
    ''',
      [orgId, facilityId],
    );
    final claimsSubmittedValue = await _scalar(
      db,
      '''
      SELECT COALESCE(SUM(amount), 0) AS v FROM claims
      WHERE org_id = ? AND facility_id = ? AND status = 'submitted'
    ''',
      [orgId, facilityId],
    );
    final claimsApproved = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM claims
      WHERE org_id = ? AND facility_id = ? AND status = 'approved'
    ''',
      [orgId, facilityId],
    );
    final claimsApprovedValue = await _scalar(
      db,
      '''
      SELECT COALESCE(SUM(COALESCE(approved_amount, amount)), 0) AS v FROM claims
      WHERE org_id = ? AND facility_id = ? AND status = 'approved'
    ''',
      [orgId, facilityId],
      requires: {
        'claims': {'approved_amount'},
      },
    );
    final claimsRejected = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM claims
      WHERE org_id = ? AND facility_id = ? AND status = 'rejected'
    ''',
      [orgId, facilityId],
    );
    final claimsRejectedValue = await _scalar(
      db,
      '''
      SELECT COALESCE(SUM(amount), 0) AS v FROM claims
      WHERE org_id = ? AND facility_id = ? AND status = 'rejected'
    ''',
      [orgId, facilityId],
    );
    final stalledClaims = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM claims
      WHERE org_id = ? AND facility_id = ?
        AND status IN ('submitted', 'pending')
        AND submitted_at IS NOT NULL AND substr(submitted_at, 1, 10) < ?
    ''',
      [orgId, facilityId, sevenDaysAgo],
    );
    final outstandingPatientBills = await _scalar(
      db,
      '''
      SELECT COALESCE(SUM(amount), 0) AS v FROM claims
      WHERE org_id = ? AND facility_id = ?
        AND status IN ('submitted', 'pending', 'approved')
        AND bill_type IN ('cash', 'private')
    ''',
      [orgId, facilityId],
      requires: {
        'claims': {'bill_type'},
      },
    );

    final unreadNotifications = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM notifications
      WHERE org_id = ? AND facility_id = ? AND status = 'unread'
    ''',
      [orgId, facilityId],
      requires: {
        'notifications': {'status'},
      },
    );
    final openIncidents = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM incident_reports
      WHERE org_id = ? AND facility_id = ? AND status = 'open'
    ''',
      [orgId, facilityId],
      requires: {
        'incident_reports': {'status'},
      },
    );
    final offTrackIndicators = await _count(
      db,
      '''
      SELECT COUNT(*) AS n FROM quality_indicators
      WHERE org_id = ? AND facility_id = ? AND status = 'off_track'
    ''',
      [orgId, facilityId],
      requires: {
        'quality_indicators': {'status'},
      },
    );

    return ExecutiveSnapshot(
      asOf: now,
      totalPatients: totalPatients,
      activeEncounters: activeEncounters,
      admissionsToday: admissionsToday,
      dischargesToday: dischargesToday,
      averageLengthOfStay: averageLengthOfStay,
      totalBeds: totalBeds,
      occupiedBeds: occupiedBeds,
      availableBeds: availableBeds,
      awaitingCleaningBeds: awaitingCleaningBeds,
      outOfServiceBeds: outOfServiceBeds,
      occupancyPercent: occupancyPercent,
      wards: wards,
      appointmentsToday: appointmentsToday,
      checkedInToday: checkedInToday,
      queueLength: queueLength,
      longestWaitMinutes: longestWaitMinutes,
      pendingOrders: pendingOrders,
      overdueTasks: overdueTasks,
      labSpecimensInFlight: labSpecimensInFlight,
      imagingPending: imagingPending,
      lowStockItems: lowStockItems,
      expiredBatches: expiredBatches,
      openRequisitions: openRequisitions,
      pendingPurchaseOrders: pendingPurchaseOrders,
      claimsSubmitted: claimsSubmitted,
      claimsApproved: claimsApproved,
      claimsRejected: claimsRejected,
      claimsSubmittedValue: claimsSubmittedValue,
      claimsApprovedValue: claimsApprovedValue,
      claimsRejectedValue: claimsRejectedValue,
      stalledClaims: stalledClaims,
      outstandingPatientBills: outstandingPatientBills,
      unreadNotifications: unreadNotifications,
      openIncidents: openIncidents,
      offTrackIndicators: offTrackIndicators,
    );
  }

  /// Bed census grouped by ward. Turnaround covers awaiting-cleaning,
  /// in-progress cleaning and inspected beds: none is available for admission.
  Future<List<WardOccupancy>> wardOccupancy() async {
    final db = await _database;
    final rows = await _rows(
      db,
      '''
      SELECT ward,
        COUNT(*) AS total,
        COALESCE(SUM(CASE WHEN status = 'occupied' THEN 1 ELSE 0 END), 0) AS occupied,
        COALESCE(SUM(CASE WHEN status = 'free' THEN 1 ELSE 0 END), 0) AS available,
        COALESCE(SUM(CASE WHEN status IN ('awaiting_cleaning', 'cleaning', 'inspected')
          THEN 1 ELSE 0 END), 0) AS turnaround,
        COALESCE(SUM(CASE WHEN status = 'out_of_service' THEN 1 ELSE 0 END), 0) AS out_of_service
      FROM beds
      WHERE org_id = ? AND facility_id = ?
      GROUP BY ward
      ORDER BY ward ASC
    ''',
      [orgId, facilityId],
      requires: {
        'beds': {'ward', 'status'},
      },
    );
    return rows
        .map(
          (row) => WardOccupancy(
            ward: (row['ward'] as String?) ?? 'Unassigned',
            total: (row['total'] as int?) ?? 0,
            occupied: (row['occupied'] as int?) ?? 0,
            available: (row['available'] as int?) ?? 0,
            awaitingCleaning: (row['turnaround'] as int?) ?? 0,
            outOfService: (row['out_of_service'] as int?) ?? 0,
          ),
        )
        .toList();
  }

  /// Encounter counts for the last [days] local calendar days, including days
  /// with no encounters so the trend chart has a stable x-axis.
  Future<List<TrendPoint>> dailyEncounterTrend({int days = 7}) async {
    final db = await _database;
    final length = days.clamp(1, 366).toInt();
    final today = DateTime.now();
    final dates = List<String>.generate(
      length,
      (i) => _dateOnly(today.subtract(Duration(days: length - 1 - i))),
    );
    final rows = await _rows(
      db,
      '''
      SELECT substr(admitted_at, 1, 10) AS day, COUNT(*) AS n
      FROM encounters
      WHERE org_id = ? AND facility_id = ? AND admitted_at IS NOT NULL
        AND substr(admitted_at, 1, 10) >= ? AND substr(admitted_at, 1, 10) <= ?
      GROUP BY day
    ''',
      [orgId, facilityId, dates.first, dates.last],
      requires: {
        'encounters': {'admitted_at'},
      },
    );
    final counts = <String, int>{
      for (final row in rows)
        (row['day'] as String?) ?? '': (row['n'] as int?) ?? 0,
    };
    return dates.map((date) {
      final parsed = DateTime.tryParse(date);
      final label = parsed == null
          ? date.substring(5)
          : '${_weekdays[parsed.weekday - 1]} ${parsed.day}';
      return TrendPoint(date: date, label: label, count: counts[date] ?? 0);
    }).toList();
  }

  /// Derived, actionable alerts. Ids are stable so a client can de-duplicate
  /// or remember which ones an operator has already acknowledged.
  Future<List<ExecutiveAlert>> alerts() async {
    final snap = await loadSnapshot();
    final result = <ExecutiveAlert>[];

    for (final ward in snap.wards) {
      if (ward.occupancyPercent <= 90) continue;
      final slug = ward.ward.trim().isEmpty
          ? 'unassigned'
          : ward.ward.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '-');
      result.add(
        ExecutiveAlert(
          id: 'ward-occupancy-$slug',
          severity: ward.occupancyPercent >= 95
              ? ExecutiveAlertSeverity.critical
              : ExecutiveAlertSeverity.warning,
          title: 'High occupancy in ${ward.ward}',
          detail:
              '${ward.occupied} of ${ward.patientBeds} patient beds occupied '
              '(${ward.occupancyPercent.toStringAsFixed(0)}%).',
          target: 'adt',
        ),
      );
    }
    if (snap.awaitingCleaningBeds >= 3) {
      result.add(
        const ExecutiveAlert(
          id: 'beds-turnaround',
          severity: ExecutiveAlertSeverity.warning,
          title: 'Bed turnaround backlog',
          detail:
              '3 or more beds are awaiting cleaning, cleaning or inspection.',
          target: 'facilities',
        ),
      );
    }
    if (snap.lowStockItems > 0) {
      result.add(
        ExecutiveAlert(
          id: 'low-stock',
          severity: ExecutiveAlertSeverity.warning,
          title: 'Formulary items out of usable stock',
          detail:
              '${snap.lowStockItems} active item(s) have no available, '
              'unexpired batch.',
          target: 'pharmacy',
        ),
      );
    }
    if (snap.expiredBatches > 0) {
      result.add(
        ExecutiveAlert(
          id: 'expired-batches',
          severity: ExecutiveAlertSeverity.critical,
          title: 'Expired stock still on hand',
          detail:
              '${snap.expiredBatches} batch(es) have passed expiry with '
              'quantity on hand.',
          target: 'pharmacy',
        ),
      );
    }
    if (snap.stalledClaims > 0) {
      result.add(
        ExecutiveAlert(
          id: 'stalled-claims',
          severity: ExecutiveAlertSeverity.warning,
          title: 'Claims awaiting payer decision',
          detail:
              '${snap.stalledClaims} submitted or pending claim(s) are over '
              '7 days old.',
          target: 'billing',
        ),
      );
    }
    if (snap.pendingPurchaseOrders > 0) {
      result.add(
        ExecutiveAlert(
          id: 'pending-purchase-orders',
          severity: ExecutiveAlertSeverity.info,
          title: 'Purchase orders not yet received',
          detail: '${snap.pendingPurchaseOrders} order(s) are draft or issued.',
          target: 'procurement',
        ),
      );
    }
    if (snap.openIncidents > 0) {
      result.add(
        ExecutiveAlert(
          id: 'open-incidents',
          severity: ExecutiveAlertSeverity.warning,
          title: 'Open safety incidents',
          detail: '${snap.openIncidents} incident report(s) are still open.',
          target: 'audit',
        ),
      );
    }
    if (snap.offTrackIndicators > 0) {
      result.add(
        ExecutiveAlert(
          id: 'off-track-quality',
          severity: ExecutiveAlertSeverity.warning,
          title: 'Quality indicators off track',
          detail: '${snap.offTrackIndicators} indicator(s) are below target.',
          target: 'audit',
        ),
      );
    }
    if (snap.longestWaitMinutes > 60) {
      result.add(
        ExecutiveAlert(
          id: 'long-queue-wait',
          severity: ExecutiveAlertSeverity.warning,
          title: 'Longest waiting patient over 60 minutes',
          detail:
              '${snap.longestWaitMinutes} minutes since the earliest waiting '
              'patient checked in.',
          target: 'triage',
        ),
      );
    }

    result.sort((a, b) {
      final bySeverity = a.severity.rank.compareTo(b.severity.rank);
      return bySeverity != 0 ? bySeverity : a.id.compareTo(b.id);
    });
    return result;
  }
}

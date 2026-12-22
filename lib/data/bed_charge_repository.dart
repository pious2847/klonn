import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'app_database.dart';
import 'app_repository.dart';
import 'organisation_repository.dart';
import 'supply_repository.dart';

/// Snapshot of one unit's automatic bed-day billing state for a service day.
class BedDayCaptureSummary {
  final String unitId;
  final String unitName;
  final String costCentreId;
  final String costCentreCode;
  final String costCentreName;
  final String serviceDate;
  final double rate;
  final int occupiedBeds;
  final int captured;
  final int pending;

  const BedDayCaptureSummary({
    required this.unitId,
    required this.unitName,
    required this.costCentreId,
    required this.costCentreCode,
    required this.costCentreName,
    required this.serviceDate,
    required this.rate,
    required this.occupiedBeds,
    required this.captured,
    required this.pending,
  });

  double get pendingAmount => pending * rate;
  bool get isComplete => pending == 0 && occupiedBeds > 0;
}

/// Result of one capture run.
class BedDayCaptureResult {
  final int captured;
  final int skipped;
  final double amount;
  final String costCentreCode;
  final String serviceDate;

  const BedDayCaptureResult({
    required this.captured,
    required this.skipped,
    required this.amount,
    required this.costCentreCode,
    required this.serviceDate,
  });
}

/// Automatic bed-day charge capture for the ward → finance vertical slice.
///
/// In a standard hospital, an occupied bed generates one bed-day charge per
/// patient per calendar day, attributed to the unit's cost centre. This
/// repository reads the occupied beds of a configured unit, captures one
/// `bed` charge per encounter for a service date, and writes a durable
/// `bed_day_captures` marker so a rerun is a strict no-op. It never mutates
/// existing charges or claims, and every run is recorded in the audit chain.
class BedChargeRepository {
  final AppDatabase _db = AppDatabase();
  final AppRepository _auditRepo;

  BedChargeRepository({AppRepository? auditRepo})
      : _auditRepo = auditRepo ?? AppRepository();

  Future<Database> get _database => _db.database;

  /// Default tariff by unit type, in GHS. A facility tariff table can replace
  /// this later; keeping it keyed by unit type avoids hardcoding ward names.
  static const Map<String, double> defaultDailyRates = {
    'ward': 120.0,
    'icu': 350.0,
    'maternity': 180.0,
    'theatre': 250.0,
    'emergency': 150.0,
  };
  static const double defaultRate = 120.0;

  static String today() => DateTime.now().toIso8601String().substring(0, 10);

  Future<BedDayCaptureSummary> summary(
    String unitId, {
    String? serviceDate,
  }) async {
    final db = await _database;
    final date = serviceDate ?? today();
    final unitRows = await db.query(
      'units',
      where: 'org_id = ? AND facility_id = ? AND id = ?',
      whereArgs: [
        OrganisationRepository.defaultOrgId,
        OrganisationRepository.defaultFacilityId,
        unitId,
      ],
      limit: 1,
    );
    if (unitRows.isEmpty) {
      throw StateError('Ward is not configured');
    }
    final unit = unitRows.first;
    final departmentId = unit['department_id'] as String? ?? '';
    Map<String, Object?>? cc;
    final ccRows = await db.query(
      'cost_centres',
      where: 'org_id = ? AND facility_id = ? AND department_id = ? AND status = ?',
      whereArgs: [
        OrganisationRepository.defaultOrgId,
        OrganisationRepository.defaultFacilityId,
        departmentId,
        'active',
      ],
      limit: 1,
    );
    if (ccRows.isNotEmpty) {
      cc = ccRows.first;
    } else {
      // Cost centres are owned by the supply/finance track; seed them once if
      // this workstation has not yet opened that module.
      await SupplyRepository().ensureSeed();
      final retry = await db.query(
        'cost_centres',
        where: 'org_id = ? AND facility_id = ? AND department_id = ? AND status = ?',
        whereArgs: [
          OrganisationRepository.defaultOrgId,
          OrganisationRepository.defaultFacilityId,
          departmentId,
          'active',
        ],
        limit: 1,
      );
      if (retry.isEmpty) {
        throw StateError('No active cost centre for this ward\'s department');
      }
      cc = retry.first;
    }
    final occupied = await db.rawQuery(
      '''
      SELECT b.id, b.patient_id, b.encounter_id
      FROM beds b
      INNER JOIN encounters e ON e.id = b.encounter_id
      WHERE b.unit_id = ? AND b.status = 'occupied'
        AND b.patient_id IS NOT NULL AND b.encounter_id IS NOT NULL
        AND e.discharged_at IS NULL
      ORDER BY b.label ASC
      ''',
      [unitId],
    );
    final markers = await db.query(
      'bed_day_captures',
      where: 'unit_id = ? AND service_date = ?',
      whereArgs: [unitId, date],
    );
    final capturedEncounters = markers
        .map((m) => m['encounter_id'] as String)
        .toSet();
    var pending = 0;
    for (final bed in occupied) {
      if (!capturedEncounters.contains(bed['encounter_id'])) pending++;
    }
    final rate = defaultDailyRates[unit['unit_type'] as String?] ?? defaultRate;
    return BedDayCaptureSummary(
      unitId: unitId,
      unitName: unit['name'] as String? ?? unitId,
      costCentreId: cc['id'] as String,
      costCentreCode: cc['code'] as String? ?? '',
      costCentreName: cc['name'] as String? ?? '',
      serviceDate: date,
      rate: rate,
      occupiedBeds: occupied.length,
      captured: capturedEncounters.length,
      pending: pending,
    );
  }

  /// Captures one bed-day charge for every occupied encounter of the unit not
  /// already captured for the service date. Idempotent and audited.
  Future<BedDayCaptureResult> captureBedDays({
    required String unitId,
    required String actor,
    String? serviceDate,
    double? rateOverride,
  }) async {
    final info = await summary(unitId, serviceDate: serviceDate);
    final date = info.serviceDate;
    final rate = rateOverride ?? info.rate;
    if (rate <= 0) throw StateError('Bed-day rate must be positive');
    if (actor.trim().isEmpty) {
      throw StateError('The capturing actor must be named');
    }
    final db = await _database;
    final now = DateTime.now().toIso8601String();
    final occupied = await db.rawQuery(
      '''
      SELECT b.id AS bed_id, b.label AS bed_label, b.patient_id,
             b.encounter_id, e.admitted_at
      FROM beds b
      INNER JOIN encounters e ON e.id = b.encounter_id
      WHERE b.unit_id = ? AND b.status = 'occupied'
        AND b.patient_id IS NOT NULL AND b.encounter_id IS NOT NULL
        AND e.discharged_at IS NULL
      ORDER BY b.label ASC
      ''',
      [unitId],
    );
    var captured = 0;
    var skipped = 0;
    final amount = (rate * 100).roundToDouble() / 100;

    await db.transaction((txn) async {
      for (final bed in occupied) {
        final encounterId = bed['encounter_id']! as String;
        final patientId = bed['patient_id']! as String;
        final existing = await txn.query(
          'bed_day_captures',
          where: 'encounter_id = ? AND service_date = ?',
          whereArgs: [encounterId, date],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          skipped++;
          continue;
        }
        final chargeId = 'bd-$encounterId-$date';
        await txn.insert('charges', {
          'id': chargeId,
          'org_id': OrganisationRepository.defaultOrgId,
          'patient_id': patientId,
          'encounter_id': encounterId,
          'service_code': 'BED-DAY',
          'service_name': 'Bed day · ${info.unitName} · ${bed['bed_label']}',
          'category': 'bed',
          'quantity': 1.0,
          'unit_price': amount,
          'amount': amount,
          'status': 'captured',
          'captured_by': actor.trim(),
          'unit_id': unitId,
          'cost_centre_id': info.costCentreId,
          'service_date': date,
          'version': 1,
          'created_at': now,
          'updated_at': now,
          'origin_node': 'WS-04',
        });
        await txn.insert('bed_day_captures', {
          'encounter_id': encounterId,
          'service_date': date,
          'charge_id': chargeId,
          'unit_id': unitId,
          'cost_centre_id': info.costCentreId,
          'amount': amount,
          'captured_by': actor.trim(),
          'captured_at': now,
        });
        captured++;
      }
    });

    if (captured > 0) {
      await _auditRepo.appendAudit(
        actorId: actor.trim(),
        actorName: actor.trim(),
        action: 'bed_day_charges_captured',
        policyId: 'ward-finance-slice',
        allowed: true,
        reason: '$captured bed-day charge(s) captured for ${info.unitName}',
        context: jsonEncode({
          'unit_id': unitId,
          'cost_centre_id': info.costCentreId,
          'cost_centre_code': info.costCentreCode,
          'service_date': date,
          'count': captured,
          'amount': captured * amount,
        }),
      );
    }
    return BedDayCaptureResult(
      captured: captured,
      skipped: skipped,
      amount: captured * amount,
      costCentreCode: info.costCentreCode,
      serviceDate: date,
    );
  }
}

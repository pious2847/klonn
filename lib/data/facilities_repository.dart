import 'package:sqflite/sqflite.dart';

import '../domain/facilities.dart';
import 'app_database.dart';
import 'organisation_repository.dart';

/// Repository for the physical hospital. Every write is scoped to the local
/// tenant and recorded in the cleaning or maintenance ledger where relevant.
class FacilitiesRepository {
  final AppDatabase _db = AppDatabase();
  Future<Database> get _database => _db.database;
  String _now() => DateTime.now().toIso8601String();

  Future<void> ensureSeed() async {
    await OrganisationRepository().ensureSeed();
    final db = await _database;
    final now = _now();

    final existing = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM buildings WHERE org_id = ?',
      [OrganisationRepository.defaultOrgId],
    );
    if (((existing.first['n'] as int?) ?? 0) == 0) {
      final batch = db.batch();
      for (final b in _buildings) {
        batch.insert('buildings', {
          'id': b[0], 'org_id': OrganisationRepository.defaultOrgId,
          'facility_id': OrganisationRepository.defaultFacilityId,
          'code': b[1], 'name': b[2], 'address': b[3],
          'created_at': now, 'updated_at': now,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      for (final f in _floors) {
        batch.insert('floors', {
          'id': f[0], 'org_id': OrganisationRepository.defaultOrgId,
          'facility_id': OrganisationRepository.defaultFacilityId,
          'building_id': f[1], 'code': f[2], 'name': f[3], 'level': f[4],
          'created_at': now, 'updated_at': now,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      for (final r in _rooms) {
        batch.insert('rooms', {
          'id': r[0], 'org_id': OrganisationRepository.defaultOrgId,
          'facility_id': OrganisationRepository.defaultFacilityId,
          'floor_id': r[1], 'unit_id': r[2], 'code': r[3], 'name': r[4],
          'room_type': r[5], 'created_at': now, 'updated_at': now,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      for (final e in _equipment) {
        batch.insert('medical_equipment', {
          'id': e[0], 'org_id': OrganisationRepository.defaultOrgId,
          'facility_id': OrganisationRepository.defaultFacilityId,
          'room_id': e[1], 'unit_id': e[2], 'asset_id': e[3], 'name': e[4],
          'category': e[5], 'status': e[6], 'manufacturer': e[7],
          'next_maintenance': e[8],
          'created_at': now, 'updated_at': now,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      for (final m in _maintenance) {
        batch.insert('maintenance_requests', {
          'id': m[0], 'org_id': OrganisationRepository.defaultOrgId,
          'facility_id': OrganisationRepository.defaultFacilityId,
          'equipment_id': m[1], 'room_id': m[2], 'title': m[3],
          'priority': m[4], 'status': m[5], 'requested_by': m[6],
          'created_at': now, 'updated_at': now,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await batch.commit(noResult: true);
    }

    // Link legacy beds to a room. Only fills empty room_id values.
    await db.execute('''
      UPDATE beds SET room_id = 'room-fmw-1'
      WHERE org_id = ? AND facility_id = ? AND ward = 'Medical' AND room_id IS NULL
    ''', [OrganisationRepository.defaultOrgId, OrganisationRepository.defaultFacilityId]);
    await db.execute('''
      UPDATE beds SET room_id = 'room-surg-1'
      WHERE org_id = ? AND facility_id = ? AND ward = 'Surgical' AND room_id IS NULL
    ''', [OrganisationRepository.defaultOrgId, OrganisationRepository.defaultFacilityId]);
  }

  Future<List<Building>> buildings() async {
    final db = await _database;
    final rows = await db.query('buildings',
        where: 'org_id = ? AND facility_id = ? AND status = ?',
        whereArgs: [OrganisationRepository.defaultOrgId,
            OrganisationRepository.defaultFacilityId, 'active'],
        orderBy: 'name');
    return rows.map(Building.fromRow).toList();
  }

  Future<List<Floor>> floors(String buildingId) async {
    final db = await _database;
    final rows = await db.query('floors',
        where: 'org_id = ? AND building_id = ?',
        whereArgs: [OrganisationRepository.defaultOrgId, buildingId],
        orderBy: 'level');
    return rows.map(Floor.fromRow).toList();
  }

  Future<List<Room>> rooms({String? unitId}) async {
    final db = await _database;
    final rows = unitId == null
        ? await db.query('rooms',
            where: 'org_id = ? AND facility_id = ?',
            whereArgs: [OrganisationRepository.defaultOrgId,
                OrganisationRepository.defaultFacilityId],
            orderBy: 'code')
        : await db.query('rooms',
            where: 'org_id = ? AND facility_id = ? AND unit_id = ?',
            whereArgs: [OrganisationRepository.defaultOrgId,
                OrganisationRepository.defaultFacilityId, unitId],
            orderBy: 'code');
    return rows.map(Room.fromRow).toList();
  }

  Future<List<MedicalEquipment>> equipment({String? unitId}) async {
    final db = await _database;
    final where = unitId == null
        ? 'org_id = ? AND facility_id = ?'
        : 'org_id = ? AND facility_id = ? AND unit_id = ?';
    final args = unitId == null
        ? [OrganisationRepository.defaultOrgId, OrganisationRepository.defaultFacilityId]
        : [OrganisationRepository.defaultOrgId,
            OrganisationRepository.defaultFacilityId, unitId];
    final rows = await db.query('medical_equipment',
        where: where, whereArgs: args, orderBy: 'asset_id');
    return rows.map(MedicalEquipment.fromRow).toList();
  }

  Future<List<MaintenanceRequest>> maintenance() async {
    final db = await _database;
    final rows = await db.query('maintenance_requests',
        where: 'org_id = ? AND facility_id = ?',
        whereArgs: [OrganisationRepository.defaultOrgId,
            OrganisationRepository.defaultFacilityId],
        orderBy: 'created_at DESC');
    return rows.map(MaintenanceRequest.fromRow).toList();
  }

  Future<List<Map<String, Object?>>> bedsForRoom(String roomId) async {
    final db = await _database;
    return db.query('beds',
        where: 'org_id = ? AND facility_id = ? AND room_id = ?',
        whereArgs: [OrganisationRepository.defaultOrgId,
            OrganisationRepository.defaultFacilityId, roomId],
        orderBy: 'label');
  }

  /// Advances a bed one step through cleaning and records it. Refuses to skip
  /// a step and refuses to release an occupied bed without a discharge.
  Future<String?> advanceBed(String bedId, String actor) async {
    final db = await _database;
    final rows = await db.query('beds',
        where: 'org_id = ? AND facility_id = ? AND id = ?',
        whereArgs: [OrganisationRepository.defaultOrgId,
            OrganisationRepository.defaultFacilityId, bedId],
        limit: 1);
    if (rows.isEmpty) return 'Bed not found';
    final bed = rows.first;
    final status = bed['status'] as String;
    if (status == BedReadiness.occupied) {
      return 'Bed is occupied — discharge the patient first';
    }
    if (status == BedReadiness.outOfService) {
      return 'Bed is out of service';
    }
    if (!BedReadiness.canAdvance(status)) return 'No further step available';

    final next = BedReadiness.next(status);
    final now = _now();
    await db.transaction((txn) async {
      await txn.update('beds', {'status': next, 'updated_at': now},
          where: 'id = ?', whereArgs: [bedId]);
      await txn.insert('cleaning_logs', {
        'id': 'cl-${DateTime.now().microsecondsSinceEpoch}',
        'org_id': OrganisationRepository.defaultOrgId,
        'facility_id': OrganisationRepository.defaultFacilityId,
        'room_id': bed['room_id'],
        'bed_id': bedId,
        'unit_id': bed['unit_id'],
        'cleaned_by': actor,
        'cleaned_at': now,
        'status': next,
        'created_at': now,
      });
    });
    return null;
  }

  Future<void> reportMaintenance({
    required String title,
    String? equipmentId,
    String? roomId,
    String priority = 'routine',
    required String requestedBy,
  }) async {
    final db = await _database;
    final now = _now();
    await db.insert('maintenance_requests', {
      'id': 'mr-${DateTime.now().microsecondsSinceEpoch}',
      'org_id': OrganisationRepository.defaultOrgId,
      'facility_id': OrganisationRepository.defaultFacilityId,
      'equipment_id': equipmentId,
      'room_id': roomId,
      'title': title,
      'priority': priority,
      'status': 'open',
      'requested_by': requestedBy,
      'created_at': now,
      'updated_at': now,
    });
  }

  static const _buildings = [
    ['bld-main', 'MAIN', 'Main Block', 'Main campus · central wing'],
    ['bld-emergency', 'EMER', 'Emergency Block', 'Emergency entrance'],
    ['bld-admin', 'ADMIN', 'Administration Block', 'Offices and accounts'],
    ['bld-maternity', 'MAT', 'Maternity Block', 'Maternity and postnatal'],
  ];

  static const _floors = [
    ['flr-main-g', 'bld-main', 'G', 'Ground Floor', 0],
    ['flr-main-1', 'bld-main', 'F1', 'First Floor', 1],
    ['flr-main-2', 'bld-main', 'F2', 'Second Floor', 2],
    ['flr-emer-g', 'bld-emergency', 'G', 'Ground Floor', 0],
    ['flr-admin-g', 'bld-admin', 'G', 'Ground Floor', 0],
    ['flr-mat-1', 'bld-maternity', 'F1', 'First Floor', 1],
  ];

  static const _rooms = [
    ['room-fmw-1', 'flr-main-1', 'unit-fmw', 'FMW-01', 'Female Medical Ward · Room 1', 'ward'],
    ['room-fmw-2', 'flr-main-1', 'unit-fmw', 'FMW-02', 'Female Medical Ward · Room 2', 'ward'],
    ['room-surg-1', 'flr-main-1', 'unit-surg', 'SUR-01', 'Surgical Ward · Room 1', 'ward'],
    ['room-icu-1', 'flr-main-2', 'unit-icu', 'ICU-01', 'ICU · Room 1', 'icu'],
    ['room-theatre-1', 'flr-main-2', 'unit-theatre', 'THR-01', 'Theatre 1', 'theatre'],
    ['room-opd-1', 'flr-main-g', 'unit-opd', 'OPD-01', 'Consultation Room 1', 'clinic'],
    ['room-opd-2', 'flr-main-g', 'unit-opd', 'OPD-02', 'Consultation Room 2', 'clinic'],
    ['room-lab-1', 'flr-main-g', 'unit-lab', 'LAB-01', 'Laboratory Main', 'laboratory'],
    ['room-er-1', 'flr-emer-g', 'unit-emergency', 'ER-01', 'Resuscitation Bay', 'emergency'],
    ['room-accounts-1', 'flr-admin-g', 'unit-accounts', 'ACC-01', 'Cashier Hall', 'office'],
  ];

  static const _equipment = [
    ['eq-001', 'room-icu-1', 'unit-icu', 'BIO-0001', 'Patient Monitor', 'medical', 'operational', 'Philips', '2027-03-15'],
    ['eq-002', 'room-icu-1', 'unit-icu', 'BIO-0002', 'Ventilator', 'medical', 'operational', 'Dräger', '2027-01-20'],
    ['eq-003', 'room-theatre-1', 'unit-theatre', 'BIO-0003', 'Anaesthesia Machine', 'medical', 'maintenance', 'Dräger', '2026-12-28'],
    ['eq-004', 'room-lab-1', 'unit-lab', 'BIO-0004', 'Hematology Analyser', 'laboratory', 'operational', 'Sysmex', '2027-05-10'],
    ['eq-005', 'room-er-1', 'unit-emergency', 'BIO-0005', 'Defibrillator', 'medical', 'operational', 'ZOLL', '2027-02-02'],
  ];

  static const _maintenance = [
    ['mr-001', 'eq-003', 'room-theatre-1', 'Anaesthesia machine leak check', 'urgent', 'open', 'EMP-00185'],
    ['mr-002', 'eq-001', 'room-icu-1', 'Annual calibration due', 'routine', 'scheduled', 'EMP-00190'],
  ];
}

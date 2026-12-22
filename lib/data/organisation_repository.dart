import 'package:sqflite/sqflite.dart';

import '../authz/authz_models.dart';
import '../domain/organisation.dart';
import 'app_database.dart';

/// Repository for the organisation spine.
///
/// Screens never touch SQL directly. Every read is scoped by org and facility,
/// so tenant separation is enforced here rather than by hiding UI controls.
class OrganisationRepository {
  final AppDatabase _db = AppDatabase();

  static const String defaultOrgId = 'org-1';
  static const String defaultFacilityId = 'fac-a';

  Future<Database> get _database => _db.database;
  String _now() => DateTime.now().toIso8601String();

  /// Idempotent. Seeds a realistic district-hospital structure once so the
  /// hierarchy can be demonstrated with real rows, not placeholder cards.
  Future<void> ensureSeed() async {
    final db = await _database;
    final now = _now();

    // Units are ensured on every start so a newly added legacy mapping never
    // depends on a full reseed. Inserts are ignore-based, so deliberate edits
    // and deletions by staff are preserved.
    final unitBatch = db.batch();
    for (final u in _units) {
      unitBatch.insert('units', {
        'id': u[0], 'org_id': defaultOrgId, 'facility_id': defaultFacilityId,
        'department_id': u[1], 'code': u[2], 'name': u[3],
        'unit_type': u[4], 'location': u[5],
        'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await unitBatch.commit(noResult: true);

    final existing = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM departments WHERE org_id = ?',
      [defaultOrgId],
    );
    if (((existing.first['n'] as int?) ?? 0) > 0) return;

    final batch = db.batch();

    batch.insert('organizations', {
      'id': defaultOrgId,
      'name': "St. Aidan's District Hospital",
      'code': 'SADH',
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    batch.insert('facilities', {
      'id': defaultFacilityId,
      'org_id': defaultOrgId,
      'name': 'Main Campus',
      'code': 'MAIN',
      'facility_type': 'hospital',
      'address': 'Kumasi, Ashanti Region',
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    }, conflictAlgorithm: ConflictAlgorithm.ignore);

    for (final d in _departments) {
      batch.insert('departments', {
        'id': d[0], 'org_id': defaultOrgId, 'facility_id': defaultFacilityId,
        'code': d[1], 'name': d[2], 'division': d[3],
        'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    for (final p in _positions) {
      batch.insert('positions', {
        'id': p[0], 'org_id': defaultOrgId, 'facility_id': defaultFacilityId,
        'department_id': p[1], 'unit_id': p[2], 'code': p[3], 'title': p[4],
        'reports_to_position_id': p[5], 'is_clinical': p[6],
        'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    for (final e in _employees) {
      batch.insert('employees', {
        'id': e[0], 'org_id': defaultOrgId, 'facility_id': defaultFacilityId,
        'employee_no': e[1], 'first_name': e[2], 'last_name': e[3],
        'job_title': e[4], 'email': e[5], 'phone': e[6],
        'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    for (final a in _assignments) {
      batch.insert('employee_assignments', {
        'id': a[0], 'org_id': defaultOrgId, 'facility_id': defaultFacilityId,
        'employee_id': a[1], 'department_id': a[2], 'unit_id': a[3],
        'position_id': a[4], 'supervisor_employee_id': a[5],
        'starts_on': a[6], 'delegated': a[7],
        'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    for (final s in _shiftTemplates) {
      batch.insert('shift_templates', {
        'id': s[0], 'org_id': defaultOrgId, 'facility_id': defaultFacilityId,
        'code': s[1], 'name': s[2], 'start_minute': s[3], 'end_minute': s[4],
        'created_at': now, 'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    batch.insert('shift_rosters', {
      'id': 'roster-fmw-w51', 'org_id': defaultOrgId,
      'facility_id': defaultFacilityId, 'unit_id': 'unit-fmw',
      'period_start': '2026-12-21', 'period_end': '2026-12-27',
      'status': 'published', 'published_at': now,
      'created_by': 'EMP-00045', 'approved_by': 'EMP-00201',
      'created_at': now, 'updated_at': now,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    for (final s in _shiftAssignments) {
      batch.insert('shift_assignments', {
        'id': s[0], 'org_id': defaultOrgId, 'facility_id': defaultFacilityId,
        'roster_id': 'roster-fmw-w51', 'employee_id': s[1],
        'shift_template_id': s[2], 'assignment_date': s[3],
        'created_at': now, 'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }

    await batch.commit(noResult: true);
  }

  Future<List<Department>> departments() async {
    final db = await _database;
    final rows = await db.query(
      'departments',
      where: 'org_id = ? AND facility_id = ? AND status = ?',
      whereArgs: [defaultOrgId, defaultFacilityId, 'active'],
      orderBy: 'division, name',
    );
    return rows.map(Department.fromRow).toList();
  }

  Future<String> createDepartment({
    required String code,
    required String name,
    required String division,
  }) async {
    final db = await _database;
    final id = 'dep-${DateTime.now().microsecondsSinceEpoch}';
    final now = _now();
    await db.insert('departments', {
      'id': id,
      'org_id': defaultOrgId,
      'facility_id': defaultFacilityId,
      'code': code.toUpperCase(),
      'name': name,
      'division': division,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    return id;
  }

  Future<String?> updateDepartment(String id, {String? name, String? division}) async {
    final db = await _database;
    final values = <String, Object?>{'updated_at': _now()};
    if (name != null && name.trim().isNotEmpty) values['name'] = name.trim();
    if (division != null && division.trim().isNotEmpty) {
      values['division'] = division.trim();
    }
    if (values.length == 1) return 'Nothing to update';
    final changed = await db.update('departments', values,
        where: 'org_id = ? AND facility_id = ? AND id = ?',
        whereArgs: [defaultOrgId, defaultFacilityId, id]);
    return changed == 0 ? 'Department not found' : null;
  }

  Future<String?> setDepartmentStatus(String id, String status) async {
    final db = await _database;
    final changed = await db.update('departments',
        {'status': status, 'updated_at': _now()},
        where: 'org_id = ? AND facility_id = ? AND id = ?',
        whereArgs: [defaultOrgId, defaultFacilityId, id]);
    return changed == 0 ? 'Department not found' : null;
  }

  Future<String?> createUnit({
    required String departmentId,
    required String code,
    required String name,
    required String unitType,
    String? location,
  }) async {
    final db = await _database;
    final departments = await db.query('departments',
        where: 'org_id = ? AND facility_id = ? AND id = ? AND status = ?',
        whereArgs: [defaultOrgId, defaultFacilityId, departmentId, 'active'],
        limit: 1);
    if (departments.isEmpty) return 'Department not found or inactive';
    final id = 'unit-${DateTime.now().microsecondsSinceEpoch}';
    final now = _now();
    await db.insert('units', {
      'id': id,
      'org_id': defaultOrgId,
      'facility_id': defaultFacilityId,
      'department_id': departmentId,
      'code': code.toUpperCase(),
      'name': name,
      'unit_type': unitType,
      'location': location,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    return null;
  }

  Future<String?> updateUnit(String id, {String? name, String? location}) async {
    final db = await _database;
    final values = <String, Object?>{'updated_at': _now()};
    if (name != null && name.trim().isNotEmpty) values['name'] = name.trim();
    if (location != null && location.trim().isNotEmpty) {
      values['location'] = location.trim();
    }
    if (values.length == 1) return 'Nothing to update';
    final changed = await db.update('units', values,
        where: 'org_id = ? AND facility_id = ? AND id = ?',
        whereArgs: [defaultOrgId, defaultFacilityId, id]);
    return changed == 0 ? 'Unit not found' : null;
  }

  Future<String?> setUnitStatus(String id, String status) async {
    final db = await _database;
    final changed = await db.update('units',
        {'status': status, 'updated_at': _now()},
        where: 'org_id = ? AND facility_id = ? AND id = ?',
        whereArgs: [defaultOrgId, defaultFacilityId, id]);
    return changed == 0 ? 'Unit not found' : null;
  }

  Future<List<Unit>> units({String? departmentId}) async {
    final db = await _database;
    final where = departmentId == null
        ? 'org_id = ? AND facility_id = ? AND status = ?'
        : 'org_id = ? AND facility_id = ? AND department_id = ? AND status = ?';
    final args = departmentId == null
        ? [defaultOrgId, defaultFacilityId, 'active']
        : [defaultOrgId, defaultFacilityId, departmentId, 'active'];
    final rows = await db.query('units',
        where: where, whereArgs: args, orderBy: 'name');
    return rows.map(Unit.fromRow).toList();
  }

  Future<List<Position>> positions({String? unitId}) async {
    final db = await _database;
    final where = unitId == null
        ? 'org_id = ? AND facility_id = ? AND status = ?'
        : 'org_id = ? AND facility_id = ? AND unit_id = ? AND status = ?';
    final args = unitId == null
        ? [defaultOrgId, defaultFacilityId, 'active']
        : [defaultOrgId, defaultFacilityId, unitId, 'active'];
    final rows = await db.query('positions',
        where: where, whereArgs: args, orderBy: 'code');
    return rows.map(Position.fromRow).toList();
  }

  Future<List<StaffingEntry>> staffingForUnit(String unitId) async {
    final db = await _database;
    final assignmentRows = await db.query(
      'employee_assignments',
      where: 'org_id = ? AND facility_id = ? AND unit_id = ? AND status = ?',
      whereArgs: [defaultOrgId, defaultFacilityId, unitId, 'active'],
      orderBy: 'starts_on DESC',
    );
    final employeeRows = await db.query('employees',
        where: 'org_id = ? AND facility_id = ?',
        whereArgs: [defaultOrgId, defaultFacilityId]);
    final positionRows = await db.query('positions',
        where: 'org_id = ? AND facility_id = ?',
        whereArgs: [defaultOrgId, defaultFacilityId]);

    final employees = <String, Employee>{
      for (final row in employeeRows) row['id'] as String: Employee.fromRow(row),
    };
    final positions = <String, Position>{
      for (final row in positionRows) row['id'] as String: Position.fromRow(row),
    };

    final entries = <StaffingEntry>[];
    for (final row in assignmentRows) {
      final employee = employees[row['employee_id'] as String];
      final position = positions[row['position_id'] as String];
      if (employee == null || position == null) continue;
      final supervisorId = row['supervisor_employee_id'] as String?;
      entries.add(StaffingEntry(
        assignment: Assignment.fromRow(row),
        employee: employee,
        position: position,
        supervisorName: supervisorId == null
            ? null
            : employees[supervisorId]?.fullName,
      ));
    }
    entries.sort((a, b) => a.position.code.compareTo(b.position.code));
    return entries;
  }

  Future<List<StaffingEntry>> staffingForDepartment(String departmentId) async {
    final db = await _database;
    final rows = await db.query(
      'employee_assignments',
      where: 'org_id = ? AND facility_id = ? AND department_id = ? AND status = ?',
      whereArgs: [defaultOrgId, defaultFacilityId, departmentId, 'active'],
    );
    final result = <StaffingEntry>[];
    for (final row in rows) {
      final unitId = row['unit_id'] as String?;
      if (unitId != null) result.addAll(await staffingForUnit(unitId));
    }
    return result;
  }

  /// Maps legacy free-text ward/department values onto real unit IDs.
  /// Only fills empty columns; a correction made by staff is never overwritten.
  static const Map<String, List<String>> _legacyScopeByLabel = {
    'Medical': ['unit-fmw', 'dep-nursing'],
    'Surgical': ['unit-surg', 'dep-nursing'],
    'Clinic': ['unit-opd', 'dep-medicine'],
    'Emergency': ['unit-emergency', 'dep-medicine'],
  };

  Future<int> backfillUnitScopes() async {
    await ensureSeed();
    final db = await _database;
    var changed = 0;
    await db.transaction((txn) async {
      for (final entry in _legacyScopeByLabel.entries) {
        final unitId = entry.value[0];
        final departmentId = entry.value[1];
        final label = entry.key;

        changed += await txn.update(
          'beds',
          {'unit_id': unitId},
          where: 'org_id = ? AND facility_id = ? AND ward = ? AND unit_id IS NULL',
          whereArgs: [defaultOrgId, defaultFacilityId, label],
        );
        changed += await txn.update(
          'encounters',
          {'unit_id': unitId, 'department_id': departmentId},
          where: 'org_id = ? AND facility_id = ? AND ward = ? AND unit_id IS NULL',
          whereArgs: [defaultOrgId, defaultFacilityId, label],
        );
        for (final table in ['appointments', 'queue_entries']) {
          changed += await txn.update(
            table,
            {'unit_id': unitId, 'department_id': departmentId},
            where: 'org_id = ? AND department = ? AND unit_id IS NULL',
            whereArgs: [defaultOrgId, label],
          );
        }
      }
    });
    return changed;
  }

  Future<List<Map<String, Object?>>> shiftTemplates() async {
    final db = await _database;
    return db.query(
      'shift_templates',
      where: 'org_id = ? AND facility_id = ? AND status = ?',
      whereArgs: [defaultOrgId, defaultFacilityId, 'active'],
      orderBy: 'start_minute',
    );
  }

  Future<Map<String, Object?>?> rosterForUnit(String unitId) async {
    final db = await _database;
    final rows = await db.query(
      'shift_rosters',
      where: 'org_id = ? AND facility_id = ? AND unit_id = ?',
      whereArgs: [defaultOrgId, defaultFacilityId, unitId],
      orderBy: 'period_start DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Map<String, Object?>>> shiftAssignments(String rosterId) async {
    final db = await _database;
    return db.query(
      'shift_assignments',
      where: 'org_id = ? AND facility_id = ? AND roster_id = ?',
      whereArgs: [defaultOrgId, defaultFacilityId, rosterId],
      orderBy: 'assignment_date, shift_template_id',
    );
  }

  /// Assigns one employee to one shift on one day. A duplicate is ignored, so
  /// the same person cannot be booked twice into the same slot.
  Future<String> assignShift({
    required String rosterId,
    required String employeeId,
    required String shiftTemplateId,
    required String date,
  }) async {
    final db = await _database;
    final id = 'sa-${DateTime.now().microsecondsSinceEpoch}';
    await db.insert('shift_assignments', {
      'id': id,
      'org_id': defaultOrgId,
      'facility_id': defaultFacilityId,
      'roster_id': rosterId,
      'employee_id': employeeId,
      'shift_template_id': shiftTemplateId,
      'assignment_date': date,
      'status': 'planned',
      'created_at': _now(),
      'updated_at': _now(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    return id;
  }

  Future<void> unassignShift(String id) async {
    final db = await _database;
    await db.delete('shift_assignments',
        where: 'org_id = ? AND facility_id = ? AND id = ?',
        whereArgs: [defaultOrgId, defaultFacilityId, id]);
  }

  /// Builds the authorization graph from real employment records. Unit scope,
  /// held positions and delegated authority come from active assignments —
  /// never from a hardcoded role name.
  Future<Map<String, AuthzUser>> authzUsers() async {
    final db = await _database;
    final employeeRows = await db.query('employees',
        where: 'org_id = ? AND facility_id = ? AND status = ?',
        whereArgs: [defaultOrgId, defaultFacilityId, 'active']);
    final assignmentRows = await db.query('employee_assignments',
        where: 'org_id = ? AND facility_id = ? AND status = ?',
        whereArgs: [defaultOrgId, defaultFacilityId, 'active']);

    final result = <String, AuthzUser>{};
    for (final row in employeeRows) {
      final employee = Employee.fromRow(row);
      final mine = assignmentRows
          .where((a) => a['employee_id'] == employee.id)
          .toList();
      final units = mine
          .map((a) => a['unit_id'] as String?)
          .whereType<String>()
          .toList();
      final positions = mine
          .map((a) => a['position_id'] as String)
          .toList();
      final delegated = mine
          .where((a) => (a['delegated'] as int?) == 1)
          .map((a) => a['unit_id'] as String?)
          .whereType<String>()
          .toList();
      final department = mine.isEmpty
          ? null
          : mine.first['department_id'] as String?;
      result[employee.id] = AuthzUser(
        id: employee.id,
        roleTemplate: _roleForTitle(employee.jobTitle),
        facility: employee.facilityId,
        org: employee.orgId,
        employeeId: employee.id,
        department: department,
        units: units,
        positions: positions,
        delegatedUnits: delegated,
      );
    }
    return result;
  }

  static String _roleForTitle(String title) {
    final t = title.toLowerCase();
    if (t.contains('consultant') || t.contains('physician') || t.contains('doctor')) {
      return 'physician';
    }
    if (t.contains('director')) return 'facility_director';
    if (t.contains('pharmacist')) return 'pharmacist';
    if (t.contains('scientist') || t.contains('laboratory')) return 'lab_scientist';
    if (t.contains('biller') ||
        t.contains('accountant') ||
        t.contains('cashier')) {
      return 'biller';
    }
    return 'nurse';
  }

  Future<int> countActiveAssignments() async {
    final db = await _database;
    final rows = await db.rawQuery(
      "SELECT COUNT(*) AS n FROM employee_assignments WHERE org_id = ? AND facility_id = ? AND status = 'active'",
      [defaultOrgId, defaultFacilityId],
    );
    return (rows.first['n'] as int?) ?? 0;
  }

  static const List<List<Object?>> _departments = [
    ['dep-nursing', 'NUR', 'Nursing Services', 'clinical'],
    ['dep-medicine', 'MED', 'Medicine & Clinical Services', 'clinical'],
    ['dep-support', 'SPT', 'Diagnostic & Support Services', 'clinical'],
    ['dep-finance', 'FIN', 'Finance & Accounts', 'administration'],
    ['dep-estates', 'EST', 'Estates & Operations', 'operations'],
  ];

  static const List<List<Object?>> _units = [
    ['unit-fmw', 'dep-nursing', 'FM-WARD', 'Female Medical Ward', 'ward', 'Main Block · Floor 1'],
    ['unit-mmw', 'dep-nursing', 'MM-WARD', 'Male Medical Ward', 'ward', 'Main Block · Floor 1'],
    ['unit-icu', 'dep-nursing', 'ICU', 'Intensive Care Unit', 'icu', 'Main Block · Floor 2'],
    ['unit-mat', 'dep-nursing', 'MAT', 'Maternity Ward', 'ward', 'Maternity Block'],
    ['unit-theatre', 'dep-medicine', 'THEATRE', 'Theatre Suite', 'theatre', 'Main Block · Floor 2'],
    ['unit-opd', 'dep-medicine', 'OPD', 'Outpatients Department', 'clinic', 'Outpatient Block'],
    ['unit-lab', 'dep-support', 'LAB', 'Laboratory', 'laboratory', 'Main Block · Ground'],
    ['unit-pharm', 'dep-support', 'PHARM', 'Pharmacy', 'pharmacy', 'Main Block · Ground'],
    ['unit-accounts', 'dep-finance', 'ACCT', 'Accounts & Cashier', 'office', 'Administration Block'],
    ['unit-estates', 'dep-estates', 'EST', 'Estates & Maintenance', 'office', 'Administration Block'],
    ['unit-med', 'dep-nursing', 'MED-WARD', 'General Medical Ward', 'ward', 'Main Block · Floor 1'],
    ['unit-surg', 'dep-nursing', 'SUR-WARD', 'General Surgical Ward', 'ward', 'Main Block · Floor 1'],
    ['unit-emergency', 'dep-medicine', 'EMERGENCY', 'Emergency Department', 'emergency', 'Emergency Block · Ground'],
  ];

  static const List<List<Object?>> _positions = [
    ['pos-dir-nursing', 'dep-nursing', null, 'DIR-NURSE', 'Director of Nursing Services', null, 0],
    ['pos-nsg-mgr', 'dep-nursing', null, 'NSG-MGR', 'Nursing Manager', 'pos-dir-nursing', 0],
    ['pos-fmw-ic', 'dep-nursing', 'unit-fmw', 'FM-IC', 'Ward In-Charge', 'pos-nsg-mgr', 0],
    ['pos-fmw-aic', 'dep-nursing', 'unit-fmw', 'FM-AIC', 'Assistant In-Charge', 'pos-fmw-ic', 0],
    ['pos-fmw-sn', 'dep-nursing', 'unit-fmw', 'FM-SN', 'Senior Staff Nurse', 'pos-fmw-ic', 0],
    ['pos-fmw-rn', 'dep-nursing', 'unit-fmw', 'FM-RN', 'Staff Nurse', 'pos-fmw-sn', 0],
    ['pos-fmw-na', 'dep-nursing', 'unit-fmw', 'FM-NA', 'Nursing Assistant', 'pos-fmw-sn', 0],
    ['pos-fmw-att', 'dep-nursing', 'unit-fmw', 'FM-ATT', 'Ward Attendant', 'pos-fmw-ic', 0],
    ['pos-fmw-clerk', 'dep-nursing', 'unit-fmw', 'FM-CLERK', 'Ward Clerk', 'pos-fmw-ic', 0],
    ['pos-consultant', 'dep-medicine', 'unit-fmw', 'MED-CONS', 'Medical Consultant', null, 1],
  ];

  static const List<List<Object?>> _employees = [
    ['EMP-00045', 'EMP-00045', 'Ama', 'Mensah', 'Ward In-Charge', 'ama.mensah@sadh.gov.gh', '024 412 8801'],
    ['EMP-00088', 'EMP-00088', 'Kwame', 'Boateng', 'Assistant In-Charge', 'kwame.boateng@sadh.gov.gh', '024 412 8802'],
    ['EMP-00102', 'EMP-00102', 'Efua', 'Danso', 'Senior Staff Nurse', 'efua.danso@sadh.gov.gh', '024 412 8803'],
    ['EMP-00131', 'EMP-00131', 'Akosua', 'Owusu', 'Staff Nurse', 'akosua.owusu@sadh.gov.gh', '024 412 8804'],
    ['EMP-00144', 'EMP-00144', 'Yaa', 'Prempeh', 'Staff Nurse', 'yaa.prempeh@sadh.gov.gh', '024 412 8805'],
    ['EMP-00172', 'EMP-00172', 'Kofi', 'Adjei', 'Nursing Assistant', 'kofi.adjei@sadh.gov.gh', '024 412 8806'],
    ['EMP-00185', 'EMP-00185', 'Grace', 'Anane', 'Ward Attendant', 'grace.anane@sadh.gov.gh', '024 412 8807'],
    ['EMP-00190', 'EMP-00190', 'Thomas', 'Nyarko', 'Ward Clerk', 'thomas.nyarko@sadh.gov.gh', '024 412 8808'],
    ['EMP-00201', 'EMP-00201', 'Kofi', 'Osei', 'Medical Consultant', 'kofi.osei@sadh.gov.gh', '024 412 8809'],
    ['EMP-00210', 'EMP-00210', 'Efua', 'Danso', 'Director of Nursing Services', 'efua.danso.dir@sadh.gov.gh', '024 412 8810'],
  ];

  static const List<List<Object?>> _assignments = [
    ['asg-001', 'EMP-00045', 'dep-nursing', 'unit-fmw', 'pos-fmw-ic', null, '2024-01-15', 0],
    ['asg-002', 'EMP-00088', 'dep-nursing', 'unit-fmw', 'pos-fmw-aic', 'EMP-00045', '2024-03-02', 0],
    ['asg-003', 'EMP-00102', 'dep-nursing', 'unit-fmw', 'pos-fmw-sn', 'EMP-00045', '2024-02-10', 0],
    ['asg-004', 'EMP-00131', 'dep-nursing', 'unit-fmw', 'pos-fmw-rn', 'EMP-00102', '2025-01-06', 0],
    ['asg-005', 'EMP-00144', 'dep-nursing', 'unit-fmw', 'pos-fmw-rn', 'EMP-00102', '2025-04-18', 0],
    ['asg-006', 'EMP-00172', 'dep-nursing', 'unit-fmw', 'pos-fmw-na', 'EMP-00102', '2025-06-01', 0],
    ['asg-007', 'EMP-00185', 'dep-nursing', 'unit-fmw', 'pos-fmw-att', 'EMP-00045', '2025-08-12', 0],
    ['asg-008', 'EMP-00190', 'dep-nursing', 'unit-fmw', 'pos-fmw-clerk', 'EMP-00045', '2025-09-20', 0],
    ['asg-009', 'EMP-00201', 'dep-medicine', 'unit-fmw', 'pos-consultant', null, '2023-11-01', 0],
    ['asg-010', 'EMP-00210', 'dep-nursing', null, 'pos-dir-nursing', null, '2022-07-01', 0],
  ];

  static const List<List<Object?>> _shiftTemplates = [
    ['shift-morning', 'MORNING', 'Morning', 360, 840],
    ['shift-evening', 'AFTERNOON', 'Afternoon', 840, 1320],
    ['shift-night', 'NIGHT', 'Night', 1320, 360],
  ];

  static const List<List<Object?>> _shiftAssignments = [
    ['sa-001', 'EMP-00045', 'shift-morning', '2026-12-21'],
    ['sa-002', 'EMP-00088', 'shift-evening', '2026-12-21'],
    ['sa-003', 'EMP-00131', 'shift-night', '2026-12-21'],
    ['sa-004', 'EMP-00102', 'shift-morning', '2026-12-22'],
    ['sa-005', 'EMP-00144', 'shift-evening', '2026-12-22'],
  ];
}

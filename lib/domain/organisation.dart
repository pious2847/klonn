/// Domain models for the hospital organisation spine.
///
/// These are deliberately separate from the login/role models. An employee is
/// a person, a position is a post, and an assignment is the time-bounded link
/// between them. Conflating the three is what makes transfers and rotations
/// impossible to represent honestly.
library;

class Department {
  final String id;
  final String orgId;
  final String facilityId;
  final String code;
  final String name;
  final String division;
  final String? headPositionId;
  final String status;

  const Department({
    required this.id,
    required this.orgId,
    required this.facilityId,
    required this.code,
    required this.name,
    required this.division,
    this.headPositionId,
    this.status = 'active',
  });

  factory Department.fromRow(Map<String, Object?> row) => Department(
        id: row['id']! as String,
        orgId: row['org_id']! as String,
        facilityId: row['facility_id']! as String,
        code: row['code']! as String,
        name: row['name']! as String,
        division: row['division'] as String? ?? 'clinical',
        headPositionId: row['head_position_id'] as String?,
        status: row['status'] as String? ?? 'active',
      );
}

class Unit {
  final String id;
  final String orgId;
  final String facilityId;
  final String departmentId;
  final String code;
  final String name;
  final String unitType;
  final String? location;
  final String status;

  const Unit({
    required this.id,
    required this.orgId,
    required this.facilityId,
    required this.departmentId,
    required this.code,
    required this.name,
    required this.unitType,
    this.location,
    this.status = 'active',
  });

  factory Unit.fromRow(Map<String, Object?> row) => Unit(
        id: row['id']! as String,
        orgId: row['org_id']! as String,
        facilityId: row['facility_id']! as String,
        departmentId: row['department_id']! as String,
        code: row['code']! as String,
        name: row['name']! as String,
        unitType: row['unit_type'] as String? ?? 'ward',
        location: row['location'] as String?,
        status: row['status'] as String? ?? 'active',
      );
}

class Position {
  final String id;
  final String orgId;
  final String facilityId;
  final String? departmentId;
  final String? unitId;
  final String code;
  final String title;
  final String? reportsToPositionId;
  final bool isClinical;
  final String status;

  const Position({
    required this.id,
    required this.orgId,
    required this.facilityId,
    this.departmentId,
    this.unitId,
    required this.code,
    required this.title,
    this.reportsToPositionId,
    this.isClinical = false,
    this.status = 'active',
  });

  factory Position.fromRow(Map<String, Object?> row) => Position(
        id: row['id']! as String,
        orgId: row['org_id']! as String,
        facilityId: row['facility_id']! as String,
        departmentId: row['department_id'] as String?,
        unitId: row['unit_id'] as String?,
        code: row['code']! as String,
        title: row['title']! as String,
        reportsToPositionId: row['reports_to_position_id'] as String?,
        isClinical: (row['is_clinical'] as int?) == 1,
        status: row['status'] as String? ?? 'active',
      );
}

class Employee {
  final String id;
  final String orgId;
  final String facilityId;
  final String employeeNo;
  final String firstName;
  final String lastName;
  final String jobTitle;
  final String? email;
  final String? phone;
  final String status;

  const Employee({
    required this.id,
    required this.orgId,
    required this.facilityId,
    required this.employeeNo,
    required this.firstName,
    required this.lastName,
    required this.jobTitle,
    this.email,
    this.phone,
    this.status = 'active',
  });

  String get fullName => '$firstName $lastName';
  String get initials =>
      '${firstName.isEmpty ? '' : firstName[0]}${lastName.isEmpty ? '' : lastName[0]}';

  factory Employee.fromRow(Map<String, Object?> row) => Employee(
        id: row['id']! as String,
        orgId: row['org_id']! as String,
        facilityId: row['facility_id']! as String,
        employeeNo: row['employee_no']! as String,
        firstName: row['first_name']! as String,
        lastName: row['last_name']! as String,
        jobTitle: row['job_title']! as String,
        email: row['email'] as String?,
        phone: row['phone'] as String?,
        status: row['status'] as String? ?? 'active',
      );
}

class Assignment {
  final String id;
  final String orgId;
  final String facilityId;
  final String employeeId;
  final String? departmentId;
  final String? unitId;
  final String positionId;
  final String? supervisorEmployeeId;
  final String startsOn;
  final String? endsOn;
  final bool delegated;
  final String status;

  const Assignment({
    required this.id,
    required this.orgId,
    required this.facilityId,
    required this.employeeId,
    this.departmentId,
    this.unitId,
    required this.positionId,
    this.supervisorEmployeeId,
    required this.startsOn,
    this.endsOn,
    this.delegated = false,
    this.status = 'active',
  });

  factory Assignment.fromRow(Map<String, Object?> row) => Assignment(
        id: row['id']! as String,
        orgId: row['org_id']! as String,
        facilityId: row['facility_id']! as String,
        employeeId: row['employee_id']! as String,
        departmentId: row['department_id'] as String?,
        unitId: row['unit_id'] as String?,
        positionId: row['position_id']! as String,
        supervisorEmployeeId: row['supervisor_employee_id'] as String?,
        startsOn: row['starts_on']! as String,
        endsOn: row['ends_on'] as String?,
        delegated: (row['delegated'] as int?) == 1,
        status: row['status'] as String? ?? 'active',
      );
}

/// A joined view used by the Organisation screen. It is not a table.
class StaffingEntry {
  final Assignment assignment;
  final Employee employee;
  final Position position;
  final String? supervisorName;

  const StaffingEntry({
    required this.assignment,
    required this.employee,
    required this.position,
    this.supervisorName,
  });

  String get title => position.title;

  bool get isInCharge {
    if (isAssistant) return false;
    final t = position.title.toLowerCase();
    return t.contains('in-charge') || position.code.toUpperCase().endsWith('-IC');
  }

  bool get isAssistant {
    final t = position.title.toLowerCase();
    return t.contains('assistant') || position.code.toUpperCase().endsWith('-AIC');
  }
}

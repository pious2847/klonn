import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/app_database.dart';
import 'package:klonn/data/organisation_repository.dart';

import 'test_db_helper.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('seeds a configurable hospital structure with real relationships', () async {
    await resetAndSeed();
    final repo = OrganisationRepository();
    await repo.ensureSeed();

    final departments = await repo.departments();
    final units = await repo.units();
    final positions = await repo.positions();
    final shifts = await repo.shiftTemplates();

    expect(departments.length, 5);
    expect(units.length, 13);
    expect(positions.length, 10);
    expect(shifts.length, 3);
    expect(await repo.countActiveAssignments(), 10);

    final ward = units.firstWhere((u) => u.id == 'unit-fmw');
    expect(ward.departmentId, 'dep-nursing');
    expect(ward.name, 'Female Medical Ward');
  });

  test('ward team distinguishes in-charge, assistant and clinical line', () async {
    await resetAndSeed();
    final repo = OrganisationRepository();
    await repo.ensureSeed();

    final team = await repo.staffingForUnit('unit-fmw');
    expect(team.length, 9);

    final inCharge = team.firstWhere((e) => e.isInCharge);
    expect(inCharge.employee.fullName, 'Ama Mensah');
    expect(inCharge.position.title, 'Ward In-Charge');

    final assistant = team.firstWhere((e) => e.isAssistant);
    expect(assistant.supervisorName, 'Ama Mensah');

    final consultant = team.firstWhere((e) => e.position.isClinical);
    expect(consultant.position.title, 'Medical Consultant');
    expect(consultant.isInCharge, isFalse);
  });

  test('departments and units can be configured and deactivated', () async {
    await resetAndSeed();
    final repo = OrganisationRepository();
    await repo.ensureSeed();

    final depId = await repo.createDepartment(
      code: 'test', name: 'Test Department', division: 'clinical');
    expect((await repo.departments()).any((d) => d.id == depId), isTrue);

    expect(await repo.updateDepartment(depId, name: 'Renamed Department'), isNull);
    final updated = (await repo.departments()).firstWhere((d) => d.id == depId);
    expect(updated.name, 'Renamed Department');

    final unitError = await repo.createUnit(
      departmentId: depId, code: 'test-unit', name: 'Test Ward',
      unitType: 'ward', location: 'Test Block');
    expect(unitError, isNull);
    final unit = (await repo.units()).firstWhere((u) => u.code == 'TEST-UNIT');
    expect(unit.departmentId, depId);

    expect(await repo.updateUnit(unit.id, location: 'New Block'), isNull);
    expect(await repo.setUnitStatus(unit.id, 'inactive'), isNull);
    expect((await repo.units()).any((u) => u.id == unit.id), isFalse);

    expect(await repo.setDepartmentStatus(depId, 'inactive'), isNull);
    expect((await repo.departments()).any((d) => d.id == depId), isFalse);
  });

  test('legacy text labels backfill to real unit IDs without overwriting corrections', () async {
    final appRepo = await resetAndSeed();
    final repo = OrganisationRepository();
    await repo.ensureSeed();

    final changed = await repo.backfillUnitScopes();
    expect(changed, greaterThan(0));

    final db = await AppDatabase().database;
    final beds = await db.query('beds', where: 'label = ?', whereArgs: ['M-04']);
    expect(beds.first['unit_id'], 'unit-fmw');

    final encounters = await db.query('encounters', where: 'id = ?', whereArgs: ['e-1']);
    expect(encounters.first['unit_id'], 'unit-fmw');
    expect(encounters.first['ward'], 'Medical');

    // A staff correction is retained on a second run.
    await db.update('beds', {'unit_id': 'unit-mmw'}, where: 'id = ?', whereArgs: ['bed-M-04']);
    await repo.backfillUnitScopes();
    final corrected = await db.query('beds', where: 'id = ?', whereArgs: ['bed-M-04']);
    expect(corrected.first['unit_id'], 'unit-mmw');
    expect(appRepo, isNotNull);
  });

  test('seeding is idempotent and scope is enforced', () async {
    await resetAndSeed();
    final repo = OrganisationRepository();
    await repo.ensureSeed();
    await repo.ensureSeed();

    expect(await repo.countActiveAssignments(), 10);

    final other = await repo.staffingForUnit('unit-does-not-exist');
    expect(other, isEmpty);
  });
}

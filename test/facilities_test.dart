import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/app_database.dart';
import 'package:klonn/data/facilities_repository.dart';

import 'test_db_helper.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('seeds a physical hierarchy linked to organisational units', () async {
    await resetAndSeed();
    final repo = FacilitiesRepository();
    await repo.ensureSeed();

    final buildings = await repo.buildings();
    final rooms = await repo.rooms();
    final equipment = await repo.equipment();
    final maintenance = await repo.maintenance();

    expect(buildings.length, 4);
    expect(rooms.length, 10);
    expect(equipment.length, 5);
    expect(maintenance.length, 2);
    expect((await repo.floors('bld-main')).length, 3);

    final wardRoom = rooms.firstWhere((r) => r.id == 'room-fmw-1');
    expect(wardRoom.unitId, 'unit-fmw');
  });

  test('legacy beds are linked to rooms and advance through readiness', () async {
    await resetAndSeed();
    final repo = FacilitiesRepository();
    await repo.ensureSeed();

    final db = await AppDatabase().database;
    final beds = await repo.bedsForRoom('room-fmw-1');
    expect(beds.length, 12);
    expect((await db.query('beds', where: 'id = ?', whereArgs: ['bed-M-04']))
        .first['room_id'], 'room-fmw-1');

    // Simulate the discharge hand-off that starts the cleaning lifecycle.
    final target = beds.firstWhere((b) => b['status'] == 'free');
    final id = target['id'] as String;
    await db.update('beds', {'status': 'awaiting_cleaning'},
        where: 'id = ?', whereArgs: [id]);
    expect(await repo.advanceBed(id, 'EMP-00185'), isNull);
    var after = (await db.query('beds', where: 'id = ?', whereArgs: [id])).first;
    expect(after['status'], 'cleaning');

    await repo.advanceBed(id, 'EMP-00185');
    after = (await db.query('beds', where: 'id = ?', whereArgs: [id])).first;
    expect(after['status'], 'inspected');

    await repo.advanceBed(id, 'EMP-00185');
    after = (await db.query('beds', where: 'id = ?', whereArgs: [id])).first;
    expect(after['status'], 'free');

    final logs = await db.query('cleaning_logs', where: 'bed_id = ?', whereArgs: [id]);
    expect(logs.length, 3);
  });

  test('an occupied bed cannot be advanced', () async {
    await resetAndSeed();
    final repo = FacilitiesRepository();
    await repo.ensureSeed();

    final error = await repo.advanceBed('bed-M-04', 'EMP-00185');
    expect(error, contains('discharge'));
  });

  test('maintenance requests are recorded from the facility', () async {
    await resetAndSeed();
    final repo = FacilitiesRepository();
    await repo.ensureSeed();

    await repo.reportMaintenance(
      title: 'Leaking tap',
      roomId: 'room-fmw-1',
      requestedBy: 'EMP-00185',
    );
    final open = (await repo.maintenance()).where((m) => m.status == 'open').toList();
    expect(open.any((m) => m.title == 'Leaking tap'), isTrue);
  });
}

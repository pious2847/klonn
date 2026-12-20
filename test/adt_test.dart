import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/app_database.dart';
import 'test_db_helper.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('ADT bed board: seed, admit, transfer, discharge', () async {
    final repo = await resetAndSeed();

    var beds = await repo.bedViews();
    expect(beds.length, 24);
    expect(beds.where((b) => b.status == 'occupied').length, 6);
    expect(beds.firstWhere((b) => b.label == 'M-04').patientName, 'Kwame Mensah');

    // Admit a patient to a free bed.
    await repo.admit(patientId: 'p-231', ward: 'Medical', bedLabel: 'M-01');
    beds = await repo.bedViews();
    final admitted = beds.firstWhere((b) => b.label == 'M-01');
    expect(admitted.status, 'occupied');
    expect(admitted.patientId, 'p-231');
    expect(admitted.encounterId, isNotNull);

    // Transfer that encounter to another free bed.
    await repo.transfer(admitted.encounterId!, 'M-02');
    beds = await repo.bedViews();
    expect(beds.firstWhere((b) => b.label == 'M-01').status, 'cleaning');
    expect(beds.firstWhere((b) => b.label == 'M-02').patientId, 'p-231');

    // Discharge frees the bed for cleaning.
    await repo.discharge(admitted.encounterId!);
    beds = await repo.bedViews();
    expect(beds.firstWhere((b) => b.label == 'M-02').status, 'cleaning');
    final enc = (await repo.allEncounters()).firstWhere((e) => e.id == admitted.encounterId);
    expect(enc.status, 'discharged');

    await AppDatabase().close();
  });
}

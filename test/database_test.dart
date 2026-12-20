import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/app_database.dart';
import 'test_db_helper.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('database seeds with clinical data and queries work', () async {
    final repo = await resetAndSeed();

    expect(await repo.isSeeded(), isTrue);

    final patients = await repo.patients();
    expect(patients.length, 12);
    expect(patients.first.fullName, isNotEmpty);
    expect(patients.first.age, greaterThan(0));

    expect(await repo.count('encounters'), 8);
    expect(await repo.count('lab_results'), 8);
    expect((await repo.criticalResults()).length, 1);
    expect(await repo.count('orders'), 7);
    expect(await repo.count('claims'), 5);

    final totals = await repo.claimsByStatus();
    expect(totals.isNotEmpty, isTrue);

    final allergies = await repo.allergiesFor('p-102');
    expect(allergies.length, 2);
    expect(allergies.any((a) => a.substance == 'Penicillin'), isTrue);

    await AppDatabase().close();
  });
}

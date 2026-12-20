import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/data/app_database.dart';
import 'test_db_helper.dart';

void main() {
  test('MAR: seed, five-rights gate, and administration recording', () async {
    final repo = await resetAndSeed();

    var meds = await repo.medViews();
    expect(meds.length, 10);
    expect(meds.firstWhere((m) => m.id == 'm-1').patientName, 'Kwame Mensah');
    expect(meds.where((m) => m.status == 'given').length, 4);

    // Five rights: incomplete verification must be rejected.
    final partial = {
      'Right patient': true,
      'Right medication': true,
      'Right dose': false,
      'Right route': true,
      'Right time': true,
    };
    expect(
      () async => await repo.recordAdministration('m-1', partial),
      throwsA(isA<Exception>()),
    );

    // The record must not have changed on the failed attempt.
    var m1 = meds.firstWhere((m) => m.id == 'm-1');
    expect(m1.status, 'due');

    // Full verification succeeds.
    final all = {
      'Right patient': true,
      'Right medication': true,
      'Right dose': true,
      'Right route': true,
      'Right time': true,
    };
    await repo.recordAdministration('m-1', all);
    meds = await repo.medViews();
    m1 = meds.firstWhere((m) => m.id == 'm-1');
    expect(m1.status, 'given');
    expect(m1.givenBy, 'u-nurse-a');
    expect(m1.givenAt, isNotNull);

    await AppDatabase().close();
  });
}

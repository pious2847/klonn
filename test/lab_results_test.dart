import 'package:flutter_test/flutter_test.dart';

import 'package:klonn/data/app_database.dart';
import 'test_db_helper.dart';

void main() {
  test('lab: enter result, amendment retains original, critical acknowledge', () async {
    final repo = await resetAndSeed();

    var rows = await repo.labResultViews();
    expect(rows.length, 8);
    expect(rows.firstWhere((r) => r.id == 'r-1').patientName, 'Ama Serwaa');
    expect(rows.where((r) => r.flag == 'critical').length, 1);

    // Enter a new result.
    await repo.createResult(
      patientId: 'p-102',
      testCode: 'NA',
      testName: 'Sodium',
      value: '138',
      unit: 'mmol/L',
      flag: 'normal',
    );
    rows = await repo.labResultViews();
    expect(rows.length, 9);
    final created = rows.firstWhere((r) => r.testName == 'Sodium');
    expect(created.status, 'final');
    expect(created.value, '138');

    // Amend r-2 (HbA1c 7.8). A correction row is created and the original retained.
    final originalBefore = rows.firstWhere((r) => r.id == 'r-2');
    expect(originalBefore.value, '7.8');
    await repo.amendResult(originalId: 'r-2', newValue: '7.1', reason: 'Lab recalibration');

    rows = await repo.labResultViews();
    expect(rows.length, 10); // original + correction
    final originalAfter = rows.firstWhere((r) => r.id == 'r-2');
    expect(originalAfter.value, '7.8'); // value NOT overwritten
    expect(originalAfter.status, 'amended');

    final correction = rows.firstWhere((r) => r.amendedFrom == 'r-2');
    expect(correction.value, '7.1');
    expect(correction.status, 'corrected');
    expect(correction.amendmentReason, 'Lab recalibration');

    // Acknowledge a critical result without changing its value.
    await repo.acknowledgeResult('r-1');
    rows = await repo.labResultViews();
    final crit = rows.firstWhere((r) => r.id == 'r-1');
    expect(crit.value, '6.4');
    expect(crit.status, 'acknowledged');

    await AppDatabase().close();
  });
}

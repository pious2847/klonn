import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:klonn/data/app_repository.dart';
import 'package:klonn/features/patients/patient_screen.dart';
import 'package:klonn/state/app_state.dart';
import 'package:klonn/theme/klonn_theme.dart';

import 'test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppRepository repo;

  setUp(() async {
    repo = await resetAndSeed();
  });

  test('MRN generator follows the durable register', () async {
    final first = await repo.nextMrn();
    expect(first, 'MRN-000389');

    final patient = (await repo.patient('p-102'))!;
    await repo.insertPatient(patient.copyWith(
      id: 'p-new',
      mrn: first,
      firstName: 'New',
      lastName: 'Record',
    ));
    expect(await repo.nextMrn(), 'MRN-000390');
  });

  test('directory rows carry identity and chart indicators', () async {
    final rows = await repo.patientRows();
    final kwame = rows.firstWhere((r) => r.patient.id == 'p-102');
    expect(kwame.identifierCount, 2);
    expect(kwame.noteCount, 3);
    expect(kwame.documentCount, 2);
    expect(kwame.hasDuplicateRisk, isFalse);

    final duplicate = (await repo.patient('p-102'))!.copyWith(
      id: 'p-dup-directory',
      mrn: 'MRN-009999',
    );
    await repo.insertPatient(duplicate);
    final after = await repo.patientRows();
    expect(after.firstWhere((r) => r.patient.id == 'p-dup-directory').hasDuplicateRisk, isTrue);
    expect(after.firstWhere((r) => r.patient.id == 'p-102').hasDuplicateRisk, isTrue);
  });

  test('selecting a patient retargets the chart without hard-coded ids', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.load();

    expect(state.selectedPatientId, 'p-102');
    expect(state.selectPatient('p-118'), isTrue);
    expect(state.selectedPatientId, 'p-118');
    expect(state.page, 'chart');
  });

  testWidgets('emergency button registers an unidentified patient from the directory',
      (WidgetTester tester) async {
    final liveRepo = (await tester.runAsync(resetAndSeed))!;
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    final toasts = <String>[];
    await tester.pumpWidget(MaterialApp(
      theme: KlonnTheme.light,
      home: Scaffold(
        body: SingleChildScrollView(
          child: PatientScreen(
            repo: liveRepo,
            onToast: toasts.add,
            onOpenChart: (_) {},
          ),
        ),
      ),
    ));
    await tester.pump();
    // FFI requests complete on a helper isolate, so drive the pump on the live
    // zone and give the FutureBuilder a few settled frames.
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      await tester.pump();
    }
    expect(find.text('Emergency'), findsOneWidget);
    await tester.tap(find.text('Emergency'));
    await tester.pumpAndSettle();
    expect(find.text('Register emergency patient'), findsOneWidget);

    await tester.tap(find.text('Register emergency'));
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      await tester.pump();
    }

    expect(toasts.any((m) => m.contains('EM-')), isTrue);
    final emergency = (await tester.runAsync(() async =>
      (await liveRepo.patients()).where((p) => p.isEmergency).toList()))!;
    expect(emergency.length, 1);
    expect(emergency.single.mrn, startsWith('EM-'));
  });
}

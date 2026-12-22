import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/organisation_repository.dart';
import 'package:klonn/features/ward/ward_board_screen.dart';
import 'package:klonn/models/nav_catalog.dart';
import 'package:klonn/screens/klonn_shell.dart';
import 'package:klonn/state/app_state.dart';

import 'test_db_helper.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () async => await Future<void>.delayed(const Duration(milliseconds: 80)),
    );
    await tester.pump();
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('role previews follow hospital service lines', () {
    final physician = kRoles['physician']!;
    final wardInCharge = kRoles['ward-in-charge']!;
    final biller = kRoles['biller']!;
    final director = kRoles['director']!;

    expect(physician.nav, contains('ward'));
    expect(physician.nav, contains('orders'));
    expect(physician.nav, isNot(contains('org-setup')));
    expect(physician.nav, isNot(contains('finance-ledger')));

    expect(wardInCharge.nav, contains('ward'));
    expect(wardInCharge.nav, contains('roster'));
    expect(wardInCharge.nav, contains('facilities'));
    expect(wardInCharge.nav, isNot(contains('finance-ledger')));

    expect(biller.nav, contains('billing'));
    expect(biller.nav, contains('finance-ledger'));
    expect(biller.nav, isNot(contains('orders')));
    expect(biller.nav, isNot(contains('chart')));

    expect(director.nav, contains('executive'));
    expect(director.nav, contains('users'));
    expect(director.nav, isNot(contains('chart')));

    // Navigation groups are the hospital's service lines, not package folders.
    final groups = kNavItems.map((i) => i.group).toSet();
    expect(groups, containsAll(NavGroups.order));
    expect(kNavItems.where((i) => i.id == 'ward').single.group,
        NavGroups.care);
    expect(kNavItems.where((i) => i.id == 'finance-ledger').single.group,
        NavGroups.finance);
  });

  test('practice unit flows into the authorization scope', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.load();

    expect(state.scope.orgId, OrganisationRepository.defaultOrgId);
    expect(state.scope.facilityId, OrganisationRepository.defaultFacilityId);
    expect(state.scope.unitId, 'unit-fmw');
    expect(state.context.scope?.unitId, 'unit-fmw');

    expect(state.setPracticeUnit('unit-icu', 'dep-nursing'), isTrue);
    expect(state.scope.unitId, 'unit-icu');
    expect(state.context.scope?.departmentId, 'dep-nursing');
    expect(state.setPracticeUnit('', 'dep-nursing'), isFalse);
  });

  testWidgets('ward board shows the configured unit and switches scope', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() async {
      await resetAndSeed();
      await OrganisationRepository().ensureSeed();
      final units = await OrganisationRepository().units();
      expect(units.map((u) => u.name), contains('Female Medical Ward'));
    });

    final state = AppState();
    await state.load();
    final toasts = <String>[];

    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: WardBoardScreen(
                app: state,
                repo: state.repo,
                onToast: toasts.add,
                onOpenChart: (_) {},
                onOpenAdt: () {},
                onOpenRoster: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await _settle(tester);

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Female Medical Ward'), findsWidgets);
    expect(find.text('Bed state'), findsOneWidget);
    expect(find.text('On-duty team'), findsOneWidget);
    expect(find.text('Shift operations'), findsOneWidget);

    final dropdown = find.byType(DropdownButton<String>).first;
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Male Medical Ward').last);
    await tester.pumpAndSettle();
    await _settle(tester);

    expect(state.activeUnitId, 'unit-mmw');
    expect(state.scope.unitId, 'unit-mmw');
  });

  testWidgets('shell shows the facility to ward context strip', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() async {
      await resetAndSeed();
      await OrganisationRepository().ensureSeed();
    });

    final state = AppState();
    await state.load();
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: state,
        child: MaterialApp(home: const KlonnShell()),
      ),
    );
    await _settle(tester);

    expect(find.text("St. Aidan's District Hospital"), findsWidgets);
    expect(find.text('Nursing Services'), findsWidgets);
    expect(find.text('Acting as'), findsOneWidget);
    expect(find.text('Local-first · workstation ready'), findsOneWidget);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/authz/authz_models.dart';
import 'package:klonn/data/app_database.dart';
import 'package:klonn/data/organisation_repository.dart';
import 'package:klonn/models/nav_catalog.dart';
import 'package:klonn/models/nav_entitlement.dart';
import 'package:klonn/screens/klonn_shell.dart';
import 'package:klonn/state/app_state.dart';
import 'package:klonn/theme/klonn_theme.dart';

import 'test_db_helper.dart';

AuthzUser _user({
  required String id,
  required String roleTemplate,
  List<String> units = const [],
  List<String> positions = const [],
  List<String> delegatedUnits = const [],
  String? directorOf,
}) =>
    AuthzUser(
      id: id,
      roleTemplate: roleTemplate,
      facility: 'fac-a',
      org: 'org-a',
      units: units,
      positions: positions,
      delegatedUnits: delegatedUnits,
      directorOf: directorOf,
    );

const _types = <String, String>{
  'unit-fmw': 'ward',
  'unit-icu': 'icu',
  'unit-theatre': 'theatre',
  'unit-lab': 'laboratory',
  'unit-pharm': 'pharmacy',
  'unit-accounts': 'office',
  'unit-new-ward': 'ward',
};

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () async => await Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump();
  }
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('navForAssignment — live assignment derives the menu', () {
    test('ward in-charge gets unit leadership but not finance or CPOE', () {
      final nav = navForAssignment(
        _user(
          id: 'EMP-00045',
          roleTemplate: 'nurse',
          units: const ['unit-fmw'],
          positions: const ['pos-fmw-ic'],
        ),
        unitTypes: _types,
      );
      expect(nav, containsAll([
        'dashboard', 'patients', 'ward', 'adt', 'nursing', 'meds',
        'lims', 'results', 'roster', 'organisation', 'facilities',
        'procurement', 'governance', 'conflicts', 'audit', 'settings',
      ]));
      expect(nav, isNot(contains('finance-ledger')));
      expect(nav, isNot(contains('billing')));
      expect(nav, isNot(contains('orders')));
      expect(nav, isNot(contains('executive')));
    });

    test('staff nurse sees the ward worklist but not unit leadership', () {
      final nav = navForAssignment(
        _user(
          id: 'EMP-00131',
          roleTemplate: 'nurse',
          units: const ['unit-fmw'],
          positions: const ['pos-fmw-rn'],
        ),
        unitTypes: _types,
      );
      expect(nav, containsAll(['ward', 'nursing', 'meds', 'roster', 'results']));
      expect(nav, isNot(contains('organisation')));
      expect(nav, isNot(contains('procurement')));
      expect(nav, isNot(contains('governance')));
      expect(nav, isNot(contains('audit')));
    });

    test('consultant has clinical ordering without administrative authority',
        () {
      final nav = navForAssignment(
        _user(
          id: 'EMP-00201',
          roleTemplate: 'physician',
          units: const ['unit-fmw'],
          positions: const ['pos-consultant'],
        ),
        unitTypes: _types,
      );
      expect(nav, containsAll(['orders', 'chart', 'ward', 'careplans', 'results']));
      expect(nav, isNot(contains('organisation')));
      expect(nav, isNot(contains('finance-ledger')));
    });

    test('transfer to the laboratory removes the ward worklist', () {
      final staff = _user(
        id: 'EMP-00131',
        roleTemplate: 'nurse',
        units: const ['unit-fmw'],
        positions: const ['pos-fmw-rn'],
      );
      final rotated = AuthzUser(
        id: staff.id,
        roleTemplate: staff.roleTemplate,
        facility: staff.facility,
        org: staff.org,
        units: const ['unit-lab'],
        positions: const ['pos-fmw-rn'],
      );
      final before = navForAssignment(staff, unitTypes: _types);
      final after = navForAssignment(rotated, unitTypes: _types);
      expect(before, containsAll(['ward', 'nursing', 'adt']));
      expect(after, isNot(contains('ward')));
      expect(after, isNot(contains('nursing')));
      expect(after, containsAll(['lims', 'results']));
    });

    test('delegation grants the unit-leadership menu to a staff nurse', () {
      final staff = _user(
        id: 'EMP-00131',
        roleTemplate: 'nurse',
        units: const ['unit-fmw'],
        positions: const ['pos-fmw-rn'],
      );
      final acting = AuthzUser(
        id: staff.id,
        roleTemplate: staff.roleTemplate,
        facility: staff.facility,
        org: staff.org,
        units: staff.units,
        positions: staff.positions,
        delegatedUnits: const ['unit-fmw'],
      );
      expect(navForAssignment(staff, unitTypes: _types),
          isNot(contains('organisation')));
      final nav = navForAssignment(acting, unitTypes: _types);
      expect(nav, containsAll([
        'organisation', 'facilities', 'procurement', 'governance', 'audit',
      ]));
      expect(managesUnit(acting, 'unit-fmw', 'fac-a'), isTrue);
      expect(managesUnit(staff, 'unit-fmw', 'fac-a'), isFalse);
    });

    test('biller and lab scientist see only their service lines', () {
      final biller = navForAssignment(
        _user(
          id: 'cashier-1',
          roleTemplate: 'biller',
          units: const ['unit-accounts'],
          positions: const ['pos-cashier'],
        ),
        unitTypes: _types,
      );
      expect(biller, containsAll(['billing', 'finance-ledger', 'patients']));
      expect(biller, isNot(contains('orders')));
      expect(biller, isNot(contains('nursing')));

      final lab = navForAssignment(
        _user(
          id: 'lab-1',
          roleTemplate: 'lab_scientist',
          units: const ['unit-lab'],
        ),
        unitTypes: _types,
      );
      expect(lab, containsAll(['lims', 'results', 'vault']));
      expect(lab, isNot(contains('ward')));
      expect(lab, isNot(contains('finance-ledger')));
    });

    test('facility director sees the full governance and finance worklist', () {
      final nav = navForAssignment(
        _user(
          id: 'dir-1',
          roleTemplate: 'facility_director',
          directorOf: 'fac-a',
        ),
        unitTypes: _types,
      );
      expect(nav, containsAll([
        'executive', 'authz', 'users', 'billing', 'finance-ledger',
        'sync', 'sync-transport', 'organisation',
      ]));
    });

    test('a newly configured unit of an existing type needs no code change', () {
      final nav = navForAssignment(
        _user(
          id: 'nurse-new',
          roleTemplate: 'nurse',
          units: const ['unit-new-ward'],
          positions: const ['pos-new-ic'],
        ),
        unitTypes: _types,
      );
      expect(nav, containsAll(['ward', 'nursing', 'organisation', 'roster']));
    });

    test('result follows the catalogue order and has no duplicates', () {
      final nav = navForAssignment(
        _user(id: 'x', roleTemplate: 'facility_director', directorOf: 'fac-a'),
        unitTypes: _types,
      );
      final order = kNavItems.map((i) => i.id).toList();
      final positions = nav.map(order.indexOf).toList();
      expect(positions, isNotEmpty);
      expect(nav.toSet().length, nav.length);
      for (var i = 1; i < positions.length; i++) {
        expect(positions[i], greaterThan(positions[i - 1]));
      }
    });
  });

  group('AppState and rail follow live assignments', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await resetAndSeed();
      await OrganisationRepository().ensureSeed();
    });

    tearDown(() async {
      await AppDatabase().close();
    });

    testWidgets('ward in-charge preview derives its menu from EMP-00045',
        (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = AppState();
      await state.load();
      state.setRole('ward-in-charge');
      await tester.runAsync(state.syncLiveAssignments);

      expect(state.liveNavActive, isTrue);
      expect(state.visibleNav, containsAll([
        'ward', 'roster', 'organisation', 'facilities', 'procurement',
      ]));
      expect(state.visibleNav, isNot(contains('finance-ledger')));
      expect(state.canSee('organisation'), isTrue);
      expect(state.canSee('finance-ledger'), isFalse);
      expect(state.go('finance-ledger'), isFalse);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>.value(
          value: state,
          child: MaterialApp(theme: KlonnTheme.light, home: const KlonnShell()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await _settle(tester);
      expect(tester.takeException(), isNull);

      expect(find.text('Live assignment'), findsOneWidget);
      expect(find.text('Organisation'), findsWidgets);
      expect(find.text('Finance Ledger'), findsNothing);
    });

    testWidgets('a delegation immediately changes the visible menu',
        (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final state = AppState();
      await state.load();
      state.setRole('nurse');
      await tester.runAsync(state.syncLiveAssignments);

      // The staff-nurse preview falls back to the static profile (no live
      // employee bound) until a real employee is hydrated for it.
      expect(state.liveNavActive, isFalse);
      state.authz.hydrateUsers({
        'u-nurse-a': _user(
          id: 'u-nurse-a',
          roleTemplate: 'nurse',
          units: const ['unit-fmw'],
          positions: const ['pos-fmw-rn'],
        ),
      });
      expect(state.visibleNav, isNot(contains('procurement')));

      // Grant an acting in-charge delegation in the organisation spine and
      // resync: the menu must gain the unit-leadership items without a role
      // profile edit.
      await tester.runAsync(() async {
        final db = await AppDatabase().database;
        await db.update(
          'employee_assignments',
          {'delegated': 1},
          where: 'employee_id = ?',
          whereArgs: ['EMP-00131'],
        );
        await state.syncLiveAssignments();
      });

      final live = state.authz.users['EMP-00131'];
      expect(live, isNotNull);
      expect(live!.delegatedUnits, contains('unit-fmw'));
      expect(state.authz
          .evaluate(
            userId: 'EMP-00131',
            action: 'writeShiftRoster',
            ctx: AuthzContext(
              scope: ScopeContext(
                orgId: OrganisationRepository.defaultOrgId,
                facilityId: OrganisationRepository.defaultFacilityId,
                unitId: 'unit-fmw',
              ),
            ),
          )
          .allowed, isTrue);
      expect(navForAssignment(live, unitTypes: state.unitTypes),
          containsAll(['organisation', 'procurement', 'governance']));
    });
  });
}

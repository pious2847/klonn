import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/executive_repository.dart';
import 'package:klonn/design/components.dart';
import 'package:klonn/features/executive/executive_screen.dart';

import 'test_db_helper.dart';

Future<void> _settle(WidgetTester tester) async {
  // The snapshot issues many small SQLite queries, so allow enough real time
  // for the first load to complete before asserting on rendered content.
  for (var i = 0; i < 30; i++) {
    await tester.runAsync(
      () async => await Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }
}

ExecutiveSnapshot _emptySnapshot() => ExecutiveSnapshot(
  asOf: DateTime.now(),
  totalPatients: 0,
  activeEncounters: 0,
  admissionsToday: 0,
  dischargesToday: 0,
  averageLengthOfStay: 0,
  totalBeds: 0,
  occupiedBeds: 0,
  availableBeds: 0,
  awaitingCleaningBeds: 0,
  outOfServiceBeds: 0,
  occupancyPercent: 0,
  wards: const [],
  appointmentsToday: 0,
  checkedInToday: 0,
  queueLength: 0,
  longestWaitMinutes: 0,
  pendingOrders: 0,
  overdueTasks: 0,
  labSpecimensInFlight: 0,
  imagingPending: 0,
  lowStockItems: 0,
  expiredBatches: 0,
  openRequisitions: 0,
  pendingPurchaseOrders: 0,
  claimsSubmitted: 0,
  claimsApproved: 0,
  claimsRejected: 0,
  claimsSubmittedValue: 0,
  claimsApprovedValue: 0,
  claimsRejectedValue: 0,
  stalledClaims: 0,
  outstandingPatientBills: 0,
  unreadNotifications: 0,
  openIncidents: 0,
  offTrackIndicators: 0,
);

class _CountingRepo extends ExecutiveRepository {
  int loads = 0;

  @override
  Future<ExecutiveSnapshot> loadSnapshot() async {
    loads++;
    return super.loadSnapshot();
  }
}

class _EmptyRepo extends ExecutiveRepository {
  @override
  Future<ExecutiveSnapshot> loadSnapshot() async => _emptySnapshot();

  @override
  Future<List<ExecutiveAlert>> alerts() async => const [];

  @override
  Future<List<TrendPoint>> dailyEncounterTrend({int days = 7}) async =>
      const [];
}

class _ThrowingRepo extends ExecutiveRepository {
  @override
  Future<ExecutiveSnapshot> loadSnapshot() async {
    throw StateError('database unavailable');
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets('renders the real operations snapshot', (tester) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.runAsync(resetAndSeed);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ExecutiveScreen(repo: ExecutiveRepository()),
          ),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('EXECUTIVE OVERVIEW'), findsOneWidget);
    expect(find.text('Operations at a glance'), findsOneWidget);
    expect(find.text('Live · local'), findsOneWidget);
    expect(find.text('Ward occupancy'), findsOneWidget);
    expect(find.text('Actionable alerts'), findsOneWidget);
    expect(find.text('Encounter trend'), findsOneWidget);
    expect(find.text('Service load'), findsOneWidget);
    expect(find.text('Medical'), findsAtLeastNWidgets(1));
    expect(find.text('Surgical'), findsAtLeastNWidgets(1));
    expect(find.widgetWithText(KButton, 'Refresh'), findsOneWidget);
  });

  testWidgets('refresh reloads the snapshot', (tester) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.runAsync(resetAndSeed);
    final repo = _CountingRepo();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: ExecutiveScreen(repo: repo)),
        ),
      ),
    );
    await _settle(tester);
    final before = repo.loads;
    expect(before, greaterThan(0));

    await tester.tap(find.widgetWithText(KButton, 'Refresh'));
    await _settle(tester);
    expect(repo.loads, greaterThan(before));
    expect(find.text('Operations at a glance'), findsOneWidget);
  });

  testWidgets('shows sensible empty states when no data exists', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ExecutiveScreen(repo: _EmptyRepo()),
          ),
        ),
      ),
    );
    await _settle(tester);

    expect(find.text('No beds registered'), findsOneWidget);
    expect(find.text('No active alerts'), findsOneWidget);
    expect(find.text('No encounters in this period'), findsOneWidget);
    expect(find.text('0'), findsWidgets);
  });

  testWidgets('shows a visible error state with retry', (tester) async {
    tester.view.physicalSize = const Size(1700, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ExecutiveScreen(repo: _ThrowingRepo()),
          ),
        ),
      ),
    );
    await _settle(tester);

    expect(find.textContaining('Overview unavailable'), findsOneWidget);
    expect(find.widgetWithText(KButton, 'Retry'), findsOneWidget);
  });
}

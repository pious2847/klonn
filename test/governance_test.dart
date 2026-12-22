import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/app_database.dart';
import 'package:klonn/data/governance_repository.dart';

import 'test_db_helper.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('seeds realistic governance data and is idempotent', () async {
    await resetAndSeed();
    final repo = GovernanceRepository();
    await repo.ensureSeed();

    final notifications = await repo.listNotifications();
    final incidents = await repo.listIncidents();
    final indicators = await repo.listQualityIndicators();
    final delegations = await repo.listDelegations();
    final summary = await repo.governanceSummary();

    expect(notifications.length, 5);
    expect(incidents.length, 4);
    expect(indicators.length, 5);
    expect(delegations.length, 2);
    expect(summary['unreadNotifications'], 2);
    expect(summary['openIncidents'], 1);
    expect(summary['offTrackIndicators'], 1);
    expect(summary['activeDelegations'], 1);
    expect((await repo.unreadCount()), 2);

    // A second seed must not duplicate rows or overwrite edits.
    await repo.ensureSeed();
    expect((await repo.listNotifications()).length, 5);
    expect((await repo.listIncidents()).length, 4);
    expect((await repo.listQualityIndicators()).length, 5);
    expect((await repo.listDelegations()).length, 2);
  });

  test('notification workflow marks read and acknowledges', () async {
    await resetAndSeed();
    final repo = GovernanceRepository();
    await repo.ensureSeed();

    final id = await repo.createNotification(
      type: 'stock_alert',
      title: 'Ward stock alert - gloves',
      body: 'Surgical ward is low on examination gloves.',
      recipientRole: 'ward_in_charge',
    );
    expect((await repo.unreadCount()), 3);

    expect(await repo.markRead(id), isNull);
    var row = (await repo.listNotifications())
        .firstWhere((n) => n['id'] == id);
    expect(row['status'], 'read');
    expect(row['read_at'], isNotNull);

    expect(await repo.acknowledge(id), isNull);
    row = (await repo.listNotifications()).firstWhere((n) => n['id'] == id);
    expect(row['status'], 'acknowledged');
    expect(row['acknowledged_at'], isNotNull);

    expect((await repo.listNotifications(status: 'unread')).length, 2);
    expect((await repo.unreadCount()), 2);
  });

  test('incidents advance only through legal transitions', () async {
    await resetAndSeed();
    final repo = GovernanceRepository();
    await repo.ensureSeed();

    final id = await repo.createIncident(
      title: 'Spill in Outpatients Department',
      description: 'Water spill near the registration desk.',
      unitId: 'unit-opd',
      reportedBy: 'EMP-00185',
    );

    // Reads the freshly created incident from the repository.
    Future<Map<String, Object?>> incident() async =>
        (await repo.listIncidents()).firstWhere((r) => r['id'] == id);

    var row = await incident();
    expect(row['status'], 'open');
    expect(row['version'], 1);

    // A skipped step is rejected.
    expect(
      (await repo.advanceIncident(id, 'resolved', actor: 'EMP-00045')),
      contains('Invalid transition'),
    );
    expect((await incident())['status'], 'open');

    // One legal step at a time, incrementing the version each time.
    expect(await repo.advanceIncident(id, 'investigating', actor: 'EMP-00045'), isNull);
    row = await incident();
    expect(row['status'], 'investigating');
    expect(row['version'], 2);

    // Reversing is rejected.
    expect(
      (await repo.advanceIncident(id, 'open', actor: 'EMP-00045')),
      contains('Invalid transition'),
    );

    // Resolving requires a resolution.
    expect(
      (await repo.advanceIncident(id, 'resolved', actor: 'EMP-00045')),
      contains('resolution is required'),
    );
    expect(await repo.advanceIncident(
      id,
      'resolved',
      actor: 'EMP-00045',
      resolution: 'Area cordoned off and cleaned.',
    ), isNull);
    row = await incident();
    expect(row['status'], 'resolved');
    expect(row['resolved_at'], isNotNull);
    expect(row['resolution'], 'Area cordoned off and cleaned.');
    expect(row['version'], 3);

    expect(await repo.advanceIncident(id, 'closed', actor: 'EMP-00045'), isNull);
    row = await incident();
    expect(row['status'], 'closed');
    expect(row['version'], 4);

    // A closed incident cannot advance or be reassigned.
    expect(
      (await repo.advanceIncident(id, 'investigating', actor: 'EMP-00045')),
      contains('No further step'),
    );
    expect(
      (await repo.assignIncident(id, 'EMP-00045')),
      contains('closed'),
    );
  });

  test('assignment records the assignee and increments version', () async {
    await resetAndSeed();
    final repo = GovernanceRepository();
    await repo.ensureSeed();

    final open = (await repo.listIncidents(status: 'open')).first;
    final id = open['id'] as String;
    expect(open['assigned_to'], isNull);

    expect(await repo.assignIncident(id, 'EMP-00045'), isNull);
    final after = (await repo.listIncidents(status: 'open'))
        .firstWhere((r) => r['id'] == id);
    expect(after['assigned_to'], 'EMP-00045');
    expect(after['version'], (open['version'] as int) + 1);
  });

  test('quality status is derived from target vs actual', () async {
    expect(GovernanceRepository.qualityStatusFor(100, 96), 'on_track');
    expect(GovernanceRepository.qualityStatusFor(100, 95), 'on_track');
    expect(GovernanceRepository.qualityStatusFor(100, 80), 'watch');
    expect(GovernanceRepository.qualityStatusFor(100, 79), 'off_track');
    expect(GovernanceRepository.qualityStatusFor(0, 0), 'on_track');
    expect(GovernanceRepository.qualityStatusFor(0, 1), 'off_track');

    await resetAndSeed();
    final repo = GovernanceRepository();
    await repo.ensureSeed();

    final id = 'qi-lab-tat';
    var row = (await repo.listQualityIndicators()).firstWhere((q) => q['id'] == id);
    expect(row['status'], 'off_track');

    expect(await repo.recordMeasurement(id, 95, period: '2027-01'), isNull);
    row = (await repo.listQualityIndicators()).firstWhere((q) => q['id'] == id);
    expect(row['status'], 'on_track');
    expect(row['actual'], 95);
    expect(row['period'], '2027-01');
    expect(row['measured_at'], isNotNull);

    expect(
      (await repo.recordMeasurement('missing', 50, period: '2027-01')),
      'Indicator not found',
    );
  });

  test('delegations compute expiry and validate their time bounds', () async {
    await resetAndSeed();
    final repo = GovernanceRepository();
    await repo.ensureSeed();

    final rows = await repo.listDelegations();
    final active = rows.firstWhere((d) => d['id'] == 'del-001');
    final expired = rows.firstWhere((d) => d['id'] == 'del-002');
    expect(active['status'], 'active');
    expect(active['effective_status'], 'active');
    // The stored status is active but the end time is in the past.
    expect(expired['status'], 'active');
    expect(expired['effective_status'], 'expired');

    var threw = false;
    try {
      await repo.createDelegation(
        fromUserId: 'EMP-00210',
        toUserId: 'EMP-00045',
        permission: 'manageOrganisation',
        startsAt: DateTime(2027, 1, 2),
        endsAt: DateTime(2027, 1, 1),
      );
    } on ArgumentError {
      threw = true;
    }
    expect(threw, isTrue);

    final id = await repo.createDelegation(
      fromUserId: 'EMP-00210',
      toUserId: 'EMP-00088',
      permission: 'approveRequisition',
      startsAt: DateTime(2026, 12, 1),
      endsAt: DateTime(2027, 12, 1),
      reason: 'Cover during study leave',
    );
    expect((await repo.listDelegations()).any((d) => d['id'] == id), isTrue);

    expect(await repo.revokeDelegation(id), isNull);
    final revoked = (await repo.listDelegations()).firstWhere((d) => d['id'] == id);
    expect(revoked['status'], 'revoked');
    expect(revoked['effective_status'], 'revoked');
    expect((await repo.revokeDelegation(id)), contains('no longer active'));
  });

  test('reads and writes are isolated to the local org and facility', () async {
    await resetAndSeed();
    final repo = GovernanceRepository();
    await repo.ensureSeed();
    final db = await AppDatabase().database;
    final now = DateTime.now().toIso8601String();

    await db.insert('notifications', {
      'id': 'notif-foreign', 'org_id': 'org-2', 'facility_id': 'fac-b',
      'type': 'stock_alert', 'title': 'Foreign alert', 'body': '',
      'status': 'unread', 'created_at': now,
    });
    await db.insert('incident_reports', {
      'id': 'inc-foreign', 'org_id': 'org-2', 'facility_id': 'fac-b',
      'title': 'Foreign incident', 'reported_by': 'EMP-00045',
      'status': 'open', 'version': 1, 'created_at': now, 'updated_at': now,
    });
    await db.insert('quality_indicators', {
      'id': 'qi-foreign', 'org_id': 'org-2', 'facility_id': 'fac-b',
      'code': 'QI-F', 'name': 'Foreign indicator', 'target': 100.0,
      'actual': 50.0, 'period': '2026-12', 'status': 'off_track',
      'measured_at': now, 'created_at': now,
    });
    await db.insert('delegated_permissions', {
      'id': 'del-foreign', 'org_id': 'org-2', 'facility_id': 'fac-b',
      'from_user_id': 'EMP-00210', 'to_user_id': 'EMP-00045',
      'permission': 'manageOrganisation', 'starts_at': now, 'ends_at': now,
      'status': 'active', 'created_at': now,
    });

    expect((await repo.listNotifications()).any((r) => r['id'] == 'notif-foreign'), isFalse);
    expect((await repo.listIncidents()).any((r) => r['id'] == 'inc-foreign'), isFalse);
    expect((await repo.listQualityIndicators()).any((r) => r['id'] == 'qi-foreign'), isFalse);
    expect((await repo.listDelegations()).any((r) => r['id'] == 'del-foreign'), isFalse);

    expect((await repo.markRead('notif-foreign')), 'Notification not found');
    expect((await repo.acknowledge('notif-foreign')), 'Notification not found');
    expect((await repo.assignIncident('inc-foreign', 'EMP-00045')), 'Incident not found');
    expect(
      (await repo.advanceIncident('inc-foreign', 'investigating', actor: 'EMP-00045')),
      'Incident not found',
    );
    expect(
      (await repo.recordMeasurement('qi-foreign', 99, period: '2027-01')),
      'Indicator not found',
    );
    expect((await repo.revokeDelegation('del-foreign')), 'Delegation not found');
    expect((await repo.unreadCount()), 2);
  });
}

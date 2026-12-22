import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:klonn/data/app_database.dart';
import 'package:klonn/data/executive_repository.dart';

import 'test_db_helper.dart';

const List<String> _tables = [
  'patients',
  'encounters',
  'beds',
  'appointments',
  'queue_entries',
  'orders',
  'care_plan_interventions',
  'lab_specimens',
  'formulary_items',
  'stock_batches',
  'purchase_requisitions',
  'purchase_orders',
  'claims',
  'notifications',
  'incident_reports',
  'quality_indicators',
];

/// A fresh schema at v23 with every operational table emptied.
Future<Database> freshDb() async {
  await resetAndSeed();
  final db = await AppDatabase().database;
  for (final table in _tables) {
    await db.delete(table);
  }
  return db;
}

String _iso(DateTime value) => value.toIso8601String();

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<void> put(Database db, String table, Map<String, Object?> row) async {
    await db.insert(table, row);
  }

  Map<String, Object?> patient(String id) => {
    'id': id,
    'org_id': ExecutiveRepository.orgId,
    'mrn': 'MRN-$id',
    'first_name': 'Test',
    'last_name': id,
    'date_of_birth': '1980-01-01',
    'sex': 'M',
    'status': 'active',
    'created_at': _iso(DateTime.now()),
    'updated_at': _iso(DateTime.now()),
  };

  test(
    'empty database returns zeros, no alerts and a full trend axis',
    () async {
      await freshDb();
      final repo = ExecutiveRepository();

      final snap = await repo.loadSnapshot();
      expect(snap.totalPatients, 0);
      expect(snap.activeEncounters, 0);
      expect(snap.admissionsToday, 0);
      expect(snap.dischargesToday, 0);
      expect(snap.averageLengthOfStay, 0);
      expect(snap.totalBeds, 0);
      expect(snap.occupiedBeds, 0);
      expect(snap.availableBeds, 0);
      expect(snap.awaitingCleaningBeds, 0);
      expect(snap.occupancyPercent, 0);
      expect(snap.wards, isEmpty);
      expect(snap.appointmentsToday, 0);
      expect(snap.queueLength, 0);
      expect(snap.longestWaitMinutes, 0);
      expect(snap.pendingOrders, 0);
      expect(snap.overdueTasks, 0);
      expect(snap.lowStockItems, 0);
      expect(snap.expiredBatches, 0);
      expect(snap.claimsSubmittedValue, 0);
      expect(snap.outstandingPatientBills, 0);
      expect(snap.unreadNotifications, 0);
      expect(snap.openIncidents, 0);
      expect(snap.offTrackIndicators, 0);
      expect(snap.isEmpty, isTrue);

      expect(await repo.alerts(), isEmpty);
      expect(await repo.wardOccupancy(), isEmpty);
      final trend = await repo.dailyEncounterTrend(days: 7);
      expect(trend.length, 7);
      expect(trend.every((p) => p.count == 0), isTrue);
    },
  );

  test(
    'aggregates real rows across patients, beds, flow and workload',
    () async {
      final db = await freshDb();
      final org = ExecutiveRepository.orgId;
      final fac = ExecutiveRepository.facilityId;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final stamp = _iso(now);
      String at(int hour, [int minute = 0]) =>
          _iso(today.add(Duration(hours: hour, minutes: minute)));
      DateTime daysAgo(int n) => now.subtract(Duration(days: n));

      for (final id in ['p1', 'p2', 'p3']) {
        await put(db, 'patients', patient(id));
      }

      await put(db, 'encounters', {
        'id': 'e1',
        'org_id': org,
        'facility_id': fac,
        'patient_id': 'p1',
        'encounter_type': 'inpatient',
        'status': 'active',
        'admitted_at': at(8),
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'encounters', {
        'id': 'e2',
        'org_id': org,
        'facility_id': fac,
        'patient_id': 'p2',
        'encounter_type': 'inpatient',
        'status': 'discharged',
        'admitted_at': at(9),
        'discharged_at': at(17),
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'encounters', {
        'id': 'e3',
        'org_id': org,
        'facility_id': fac,
        'patient_id': 'p3',
        'encounter_type': 'inpatient',
        'status': 'discharged',
        'admitted_at': _iso(daysAgo(2)),
        'discharged_at': _iso(daysAgo(1)),
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'encounters', {
        'id': 'e4',
        'org_id': org,
        'facility_id': fac,
        'patient_id': 'p1',
        'encounter_type': 'observation',
        'status': 'active',
        'admitted_at': _iso(daysAgo(3)),
        'created_at': stamp,
        'updated_at': stamp,
      });

      final beds = <(String, String, String)>[
        ('b1', 'Ward A', 'occupied'),
        ('b2', 'Ward A', 'occupied'),
        ('b3', 'Ward A', 'free'),
        ('b4', 'Ward A', 'awaiting_cleaning'),
        ('b5', 'Ward B', 'free'),
        ('b6', 'Ward B', 'out_of_service'),
      ];
      for (final bed in beds) {
        await put(db, 'beds', {
          'id': bed.$1,
          'org_id': org,
          'facility_id': fac,
          'ward': bed.$2,
          'label': bed.$1,
          'status': bed.$3,
          'created_at': stamp,
          'updated_at': stamp,
        });
      }

      await put(db, 'appointments', {
        'id': 'ap1',
        'org_id': org,
        'patient_id': 'p1',
        'appointment_type': 'follow_up',
        'department': 'Clinic',
        'scheduled_at': at(9),
        'status': 'completed',
        'checked_in_at': at(8, 52),
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'appointments', {
        'id': 'ap2',
        'org_id': org,
        'patient_id': 'p2',
        'appointment_type': 'consultation',
        'department': 'Clinic',
        'scheduled_at': at(10),
        'status': 'checked_in',
        'checked_in_at': at(9, 52),
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'appointments', {
        'id': 'ap3',
        'org_id': org,
        'patient_id': 'p3',
        'appointment_type': 'follow_up',
        'department': 'Clinic',
        'scheduled_at': at(14),
        'status': 'booked',
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'appointments', {
        'id': 'ap4',
        'org_id': org,
        'patient_id': 'p1',
        'appointment_type': 'follow_up',
        'department': 'Clinic',
        'scheduled_at': _iso(today.add(const Duration(days: 1))),
        'status': 'booked',
        'created_at': stamp,
        'updated_at': stamp,
      });

      await put(db, 'queue_entries', {
        'id': 'q1',
        'org_id': org,
        'patient_id': 'p2',
        'queue_type': 'outpatient',
        'department': 'Clinic',
        'status': 'waiting',
        'position': 1,
        'checked_in_at': _iso(now.subtract(const Duration(minutes: 30))),
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'queue_entries', {
        'id': 'q2',
        'org_id': org,
        'patient_id': 'p3',
        'queue_type': 'outpatient',
        'department': 'Clinic',
        'status': 'waiting',
        'position': 2,
        'checked_in_at': _iso(now.subtract(const Duration(minutes: 10))),
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'queue_entries', {
        'id': 'q3',
        'org_id': org,
        'patient_id': 'p1',
        'queue_type': 'outpatient',
        'department': 'Clinic',
        'status': 'completed',
        'position': 3,
        'checked_in_at': _iso(now.subtract(const Duration(minutes: 60))),
        'created_at': stamp,
        'updated_at': stamp,
      });

      for (final order in [
        ('o1', 'lab', 'pending'),
        ('o2', 'imaging', 'pending'),
        ('o3', 'imaging', 'completed'),
      ]) {
        await put(db, 'orders', {
          'id': order.$1,
          'org_id': org,
          'patient_id': 'p1',
          'order_type': order.$2,
          'name': 'Test order',
          'status': order.$3,
          'ordered_by': 'u-doc-a',
          'ordered_at': stamp,
          'created_at': stamp,
          'updated_at': stamp,
        });
      }

      await put(db, 'care_plan_interventions', {
        'id': 'ci1',
        'org_id': org,
        'care_plan_id': 'cp1',
        'patient_id': 'p1',
        'description': 'Overdue review',
        'due_date': _iso(daysAgo(1)),
        'status': 'planned',
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'care_plan_interventions', {
        'id': 'ci2',
        'org_id': org,
        'care_plan_id': 'cp1',
        'patient_id': 'p1',
        'description': 'Future review',
        'due_date': _iso(today.add(const Duration(days: 1))),
        'status': 'planned',
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'care_plan_interventions', {
        'id': 'ci3',
        'org_id': org,
        'care_plan_id': 'cp1',
        'patient_id': 'p1',
        'description': 'Done review',
        'due_date': _iso(daysAgo(1)),
        'status': 'done',
        'created_at': stamp,
        'updated_at': stamp,
      });

      for (final specimen in [
        ('ls1', 'collected'),
        ('ls2', 'accessioned'),
        ('ls3', 'resulted'),
        ('ls4', 'requested'),
      ]) {
        await put(db, 'lab_specimens', {
          'id': specimen.$1,
          'org_id': org,
          'patient_id': 'p1',
          'test_code': 'TEST',
          'test_name': 'Test panel',
          'specimen_type': 'blood',
          'status': specimen.$2,
          'created_at': stamp,
          'updated_at': stamp,
        });
      }

      for (final item in ['f1', 'f2', 'f3']) {
        await put(db, 'formulary_items', {
          'id': item,
          'org_id': org,
          'code': item,
          'name': 'Item $item',
          'status': 'active',
          'created_by': 'u-doc-a',
          'created_at': stamp,
          'updated_at': stamp,
        });
      }
      await put(db, 'stock_batches', {
        'id': 'sb1',
        'org_id': org,
        'formulary_id': 'f1',
        'batch_number': 'B1',
        'expiry_date': _iso(today.add(const Duration(days: 90))),
        'quantity_on_hand': 5,
        'quantity_received': 5,
        'status': 'available',
        'received_at': stamp,
        'received_by': 'u-doc-a',
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'stock_batches', {
        'id': 'sb2',
        'org_id': org,
        'formulary_id': 'f2',
        'batch_number': 'B2',
        'expiry_date': _iso(daysAgo(2)),
        'quantity_on_hand': 3,
        'quantity_received': 3,
        'status': 'available',
        'received_at': stamp,
        'received_by': 'u-doc-a',
        'created_at': stamp,
        'updated_at': stamp,
      });

      for (final req in [
        ('req1', 'submitted'),
        ('req2', 'approved'),
        ('req3', 'rejected'),
        ('req4', 'ordered'),
      ]) {
        await put(db, 'purchase_requisitions', {
          'id': req.$1,
          'org_id': org,
          'facility_id': fac,
          'title': 'Requisition',
          'status': req.$2,
          'requested_by': 'EMP-00190',
          'created_at': stamp,
          'updated_at': stamp,
        });
      }
      await put(db, 'purchase_orders', {
        'id': 'po1',
        'org_id': org,
        'facility_id': fac,
        'requisition_id': 'req2',
        'supplier_id': 'sup-001',
        'po_number': 'PO-T1',
        'status': 'issued',
        'total_amount': 100,
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'purchase_orders', {
        'id': 'po2',
        'org_id': org,
        'facility_id': fac,
        'requisition_id': 'req4',
        'supplier_id': 'sup-001',
        'po_number': 'PO-T2',
        'status': 'received',
        'total_amount': 100,
        'created_at': stamp,
        'updated_at': stamp,
      });

      final claims = <Map<String, Object?>>[
        {
          'id': 'c1',
          'org_id': org,
          'facility_id': fac,
          'patient_id': 'p1',
          'claim_number': 'CLM-T1',
          'scheme': 'NHIA',
          'amount': 500.0,
          'currency': 'GHS',
          'status': 'submitted',
          'bill_type': 'insurance',
          'submitted_at': _iso(daysAgo(10)),
          'created_at': stamp,
          'updated_at': stamp,
        },
        {
          'id': 'c2',
          'org_id': org,
          'facility_id': fac,
          'patient_id': 'p2',
          'claim_number': 'CLM-T2',
          'scheme': 'NHIA',
          'amount': 300.0,
          'currency': 'GHS',
          'status': 'approved',
          'bill_type': 'insurance',
          'approved_amount': 280.0,
          'submitted_at': stamp,
          'created_at': stamp,
          'updated_at': stamp,
        },
        {
          'id': 'c3',
          'org_id': org,
          'facility_id': fac,
          'patient_id': 'p3',
          'claim_number': 'CLM-T3',
          'scheme': 'NHIA',
          'amount': 200.0,
          'currency': 'GHS',
          'status': 'rejected',
          'bill_type': 'insurance',
          'created_at': stamp,
          'updated_at': stamp,
        },
        {
          'id': 'c4',
          'org_id': org,
          'facility_id': fac,
          'patient_id': 'p1',
          'claim_number': 'CLM-T4',
          'scheme': 'Cash',
          'amount': 150.0,
          'currency': 'GHS',
          'status': 'submitted',
          'bill_type': 'cash',
          'submitted_at': stamp,
          'created_at': stamp,
          'updated_at': stamp,
        },
        {
          'id': 'c5',
          'org_id': org,
          'facility_id': fac,
          'patient_id': 'p1',
          'claim_number': 'CLM-T5',
          'scheme': 'Cash',
          'amount': 100.0,
          'currency': 'GHS',
          'status': 'draft',
          'bill_type': 'cash',
          'created_at': stamp,
          'updated_at': stamp,
        },
      ];
      for (final claim in claims) {
        await put(db, 'claims', claim);
      }

      for (final notice in [
        ('n1', 'unread'),
        ('n2', 'unread'),
        ('n3', 'read'),
      ]) {
        await put(db, 'notifications', {
          'id': notice.$1,
          'org_id': org,
          'facility_id': fac,
          'type': 'alert',
          'title': 'Notice',
          'status': notice.$2,
          'created_at': stamp,
        });
      }
      await put(db, 'incident_reports', {
        'id': 'inc1',
        'org_id': org,
        'facility_id': fac,
        'title': 'Fall',
        'status': 'open',
        'reported_by': 'EMP-00045',
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'incident_reports', {
        'id': 'inc2',
        'org_id': org,
        'facility_id': fac,
        'title': 'Spill',
        'status': 'resolved',
        'reported_by': 'EMP-00045',
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'quality_indicators', {
        'id': 'qi1',
        'org_id': org,
        'facility_id': fac,
        'code': 'QI-1',
        'name': 'Handover compliance',
        'target': 90,
        'actual': 70,
        'period': 'Q4',
        'status': 'off_track',
        'measured_at': stamp,
        'created_at': stamp,
      });
      await put(db, 'quality_indicators', {
        'id': 'qi2',
        'org_id': org,
        'facility_id': fac,
        'code': 'QI-2',
        'name': 'Hand hygiene',
        'target': 90,
        'actual': 95,
        'period': 'Q4',
        'status': 'on_track',
        'measured_at': stamp,
        'created_at': stamp,
      });

      final snap = await ExecutiveRepository().loadSnapshot();

      expect(snap.totalPatients, 3);
      expect(snap.activeEncounters, 2);
      expect(snap.admissionsToday, 2);
      expect(snap.dischargesToday, 1);
      expect(snap.averageLengthOfStay, closeTo(0.7, 0.05));

      expect(snap.totalBeds, 6);
      expect(snap.occupiedBeds, 2);
      expect(snap.availableBeds, 2);
      expect(snap.awaitingCleaningBeds, 1);
      expect(snap.outOfServiceBeds, 1);
      expect(snap.occupancyPercent, closeTo(40, 0.01));
      expect(snap.wards.length, 2);
      final wardA = snap.wards.firstWhere((w) => w.ward == 'Ward A');
      expect(wardA.total, 4);
      expect(wardA.occupancyPercent, closeTo(50, 0.01));

      expect(snap.appointmentsToday, 3);
      expect(snap.checkedInToday, 2);
      expect(snap.queueLength, 2);
      expect(snap.longestWaitMinutes, inInclusiveRange(29, 31));

      expect(snap.pendingOrders, 2);
      expect(snap.overdueTasks, 1);
      expect(snap.labSpecimensInFlight, 2);
      expect(snap.imagingPending, 1);

      expect(snap.lowStockItems, 2);
      expect(snap.expiredBatches, 1);
      expect(snap.openRequisitions, 2);
      expect(snap.pendingPurchaseOrders, 1);

      expect(snap.claimsSubmitted, 2);
      expect(snap.claimsApproved, 1);
      expect(snap.claimsRejected, 1);
      expect(snap.claimsSubmittedValue, 650);
      expect(snap.claimsApprovedValue, 280);
      expect(snap.claimsRejectedValue, 200);
      expect(snap.stalledClaims, 1);
      expect(snap.outstandingPatientBills, 150);

      expect(snap.unreadNotifications, 2);
      expect(snap.openIncidents, 1);
      expect(snap.offTrackIndicators, 1);

      final trend = await ExecutiveRepository().dailyEncounterTrend(days: 7);
      expect(trend.length, 7);
      expect(trend.last.count, 2);
      expect(trend[trend.length - 3].count, 1);
      expect(trend[trend.length - 4].count, 1);
    },
  );

  test(
    'derives actionable alerts with stable ids and severity order',
    () async {
      final db = await freshDb();
      final org = ExecutiveRepository.orgId;
      final fac = ExecutiveRepository.facilityId;
      final now = DateTime.now();
      final stamp = _iso(now);

      for (var i = 1; i <= 20; i++) {
        await put(db, 'beds', {
          'id': 'wb-$i',
          'org_id': org,
          'facility_id': fac,
          'ward': 'Ward A',
          'label': 'A-$i',
          'status': i <= 19 ? 'occupied' : 'free',
          'created_at': stamp,
          'updated_at': stamp,
        });
      }
      for (var i = 1; i <= 3; i++) {
        await put(db, 'beds', {
          'id': 'cb-$i',
          'org_id': org,
          'facility_id': fac,
          'ward': 'Ward B',
          'label': 'B-$i',
          'status': 'awaiting_cleaning',
          'created_at': stamp,
          'updated_at': stamp,
        });
      }

      await put(db, 'formulary_items', {
        'id': 'low-f',
        'org_id': org,
        'code': 'LOW',
        'name': 'Low stock item',
        'status': 'active',
        'created_by': 'u-doc-a',
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'formulary_items', {
        'id': 'exp-f',
        'org_id': org,
        'code': 'EXP',
        'name': 'Expired item',
        'status': 'active',
        'created_by': 'u-doc-a',
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'stock_batches', {
        'id': 'exp-b',
        'org_id': org,
        'formulary_id': 'exp-f',
        'batch_number': 'OLD',
        'expiry_date': _iso(now.subtract(const Duration(days: 3))),
        'quantity_on_hand': 2,
        'quantity_received': 2,
        'status': 'available',
        'received_at': stamp,
        'received_by': 'u-doc-a',
        'created_at': stamp,
        'updated_at': stamp,
      });

      await put(db, 'claims', {
        'id': 'old-claim',
        'org_id': org,
        'facility_id': fac,
        'patient_id': 'none',
        'claim_number': 'CLM-OLD',
        'scheme': 'NHIA',
        'amount': 250,
        'currency': 'GHS',
        'status': 'submitted',
        'bill_type': 'insurance',
        'submitted_at': _iso(now.subtract(const Duration(days: 9))),
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'purchase_orders', {
        'id': 'open-po',
        'org_id': org,
        'facility_id': fac,
        'requisition_id': 'r',
        'supplier_id': 's',
        'po_number': 'PO-OPEN',
        'status': 'issued',
        'total_amount': 50,
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'incident_reports', {
        'id': 'open-inc',
        'org_id': org,
        'facility_id': fac,
        'title': 'Open incident',
        'status': 'open',
        'reported_by': 'EMP-00045',
        'created_at': stamp,
        'updated_at': stamp,
      });
      await put(db, 'quality_indicators', {
        'id': 'bad-qi',
        'org_id': org,
        'facility_id': fac,
        'code': 'QI-BAD',
        'name': 'Failing indicator',
        'target': 90,
        'actual': 40,
        'period': 'Q4',
        'status': 'off_track',
        'measured_at': stamp,
        'created_at': stamp,
      });
      await put(db, 'queue_entries', {
        'id': 'long-q',
        'org_id': org,
        'patient_id': 'none',
        'queue_type': 'outpatient',
        'department': 'Clinic',
        'status': 'waiting',
        'position': 1,
        'checked_in_at': _iso(now.subtract(const Duration(minutes: 75))),
        'created_at': stamp,
        'updated_at': stamp,
      });

      final alerts = await ExecutiveRepository().alerts();
      final ids = alerts.map((a) => a.id).toSet();
      expect(ids, contains('ward-occupancy-ward-a'));
      expect(ids, contains('beds-turnaround'));
      expect(ids, contains('low-stock'));
      expect(ids, contains('expired-batches'));
      expect(ids, contains('stalled-claims'));
      expect(ids, contains('pending-purchase-orders'));
      expect(ids, contains('open-incidents'));
      expect(ids, contains('off-track-quality'));
      expect(ids, contains('long-queue-wait'));

      final occupancy = alerts.firstWhere(
        (a) => a.id == 'ward-occupancy-ward-a',
      );
      expect(occupancy.severity, ExecutiveAlertSeverity.critical);
      expect(occupancy.target, 'adt');

      final ranks = alerts.map((a) => a.severity.rank).toList();
      final sorted = List<int>.from(ranks)..sort();
      expect(ranks, sorted);
    },
  );
}

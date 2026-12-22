import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../audit/audit_chain.dart';
import '../conflict/conflict_arbiter.dart';
import '../data/app_database.dart';
import '../domain/disease_programmes.dart';
import '../domain/icd10_catalog.dart';
import '../domain/models.dart';
import '../security/vault_crypto.dart';
import '../entitlement/entitlement.dart';
import '../features/triage/triage_data.dart';

/// Repository layer — screens never touch SQL directly. When the online SQL
/// target is added, only this layer changes.
class AppRepository {
  final AppDatabase _db = AppDatabase();

  Future<Database> get _database => _db.database;

  String _now() => DateTime.now().toIso8601String();

  String _doseFor(String medication) {
    // Extract the leading dose token from names like "Ceftriaxone 1g".
    final parts = medication.split(' ');
    if (parts.length > 1) return parts.sublist(1).join(' ');
    return 'as ordered';
  }

  // ---------------------------------------------------------------- seeding
  Future<bool> isSeeded() async {
    final db = await _database;
    final r = await db.query('patients', limit: 1);
    return r.isNotEmpty;
  }

  Future<void> seed() async {
    final db = await _database;
    final now = _now();
    final batch = db.batch();

    batch.insert('organizations', {
      'id': 'org-1', 'name': "St. Aidan's District Hospital", 'code': 'SADH',
      'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
    }, conflictAlgorithm: ConflictAlgorithm.replace);
    batch.insert('facilities', {
      'id': 'fac-a', 'org_id': 'org-1', 'name': 'Medical Ward', 'code': 'MED',
      'facility_type': 'ward', 'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    final patients = [
      ['p-102', 'MRN-000102', 'Kwame', 'Mensah', '1972-03-14', 'M', '024 412 8890', '12 Adjoa St, Kumasi', 'normal'],
      ['p-118', 'MRN-000118', 'Ama', 'Serwaa', '1995-07-22', 'F', '020 774 1203', '8 Yaa Asantewaa Rd, Kumasi', 'behavioral_health'],
      ['p-204', 'MRN-000204', 'Yaw', 'Boateng', '1959-11-05', 'M', '027 908 4412', '41 Prempeh Ave, Kumasi', 'normal'],
      ['p-231', 'MRN-000231', 'Akosua', 'Darko', '1988-01-30', 'F', '055 210 6784', '3 Queen St, Kumasi', 'normal'],
      ['p-256', 'MRN-000256', 'Kofi', 'Owusu', '2001-09-17', 'M', '024 555 0192', '17 Liberty House, Kumasi', 'normal'],
      ['p-278', 'MRN-000278', 'Efua', 'Mensah', '1967-05-08', 'F', '020 331 7745', '22 Park St, Kumasi', 'normal'],
      ['p-301', 'MRN-000301', 'Nana', 'Acheampong', '1980-12-25', 'M', '026 118 9900', '5 Stadium Rd, Kumasi', 'normal'],
      ['p-322', 'MRN-000322', 'Adjoa', 'Boafo', '1992-04-11', 'F', '059 442 1187', '9 Lake Rd, Kumasi', 'normal'],
      ['p-340', 'MRN-000340', 'Sekou', 'Diallo', '1975-08-19', 'M', '024 700 3321', '31 Market St, Kumasi', 'normal'],
      ['p-355', 'MRN-000355', 'Grace', 'Amponsah', '1986-02-03', 'F', '027 665 0043', '14 Church Rd, Kumasi', 'normal'],
      ['p-372', 'MRN-000372', 'Ibrahim', 'Alhassan', '1963-06-29', 'M', '020 812 4456', '6 Zongo St, Kumasi', 'normal'],
      ['p-388', 'MRN-000388', 'Maame', 'Esi', '1999-10-14', 'F', '055 909 2210', '28 University Ave, Kumasi', 'normal'],
    ];
    for (final p in patients) {
      batch.insert('patients', {
        'id': p[0], 'org_id': 'org-1', 'mrn': p[1], 'first_name': p[2],
        'last_name': p[3], 'date_of_birth': p[4], 'sex': p[5], 'phone': p[6],
        'address': p[7], 'sensitivity': p[8], 'status': 'active',
        'primary_provider_id': 'u-doc-a', 'version': 1,
        'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    final allergies = [
      ['a-1', 'p-102', 'Penicillin', 'Anaphylaxis', 'severe'],
      ['a-2', 'p-102', 'Peanuts', 'Urticaria', 'moderate'],
      ['a-3', 'p-204', 'Aspirin', 'Gastric bleeding', 'severe'],
      ['a-4', 'p-278', 'Latex', 'Contact dermatitis', 'mild'],
      ['a-5', 'p-340', 'Sulfa drugs', 'Rash', 'moderate'],
    ];
    for (final a in allergies) {
      batch.insert('allergies', {
        'id': a[0], 'patient_id': a[1], 'substance': a[2], 'reaction': a[3],
        'severity': a[4], 'status': 'active', 'verified_by': 'u-nurse-a',
        'verified_at': now, 'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    final encounters = [
      ['e-1', 'p-102', 'inpatient', 'active', 'Medical', '04'],
      ['e-2', 'p-118', 'inpatient', 'active', 'Medical', '11'],
      ['e-3', 'p-204', 'inpatient', 'active', 'Medical', '09'],
      ['e-4', 'p-231', 'outpatient', 'active', 'Clinic', null],
      ['e-5', 'p-256', 'inpatient', 'active', 'Medical', '07'],
      ['e-6', 'p-278', 'inpatient', 'active', 'Surgical', '02'],
      ['e-7', 'p-301', 'observation', 'active', 'Emergency', 'OBS-1'],
      ['e-8', 'p-322', 'inpatient', 'active', 'Medical', '12'],
    ];
    for (final e in encounters) {
      batch.insert('encounters', {
        'id': e[0], 'org_id': 'org-1', 'facility_id': 'fac-a', 'patient_id': e[1],
        'encounter_type': e[2], 'status': e[3], 'ward': e[4], 'bed': e[5],
        'admitted_at': now, 'attending_id': 'u-doc-a',
        'version': 1, 'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    final results = [
      ['r-1', 'p-118', 'K', 'Potassium', '6.4', 'mmol/L', 'critical'],
      ['r-2', 'p-102', 'HBA1C', 'HbA1c', '7.8', '%', 'high'],
      ['r-3', 'p-204', 'CREAT', 'Creatinine', '96', 'µmol/L', 'normal'],
      ['r-4', 'p-118', 'WBC', 'White cell count', '12.1', '×10⁹/L', 'high'],
      ['r-5', 'p-256', 'GLUC', 'Glucose', '5.2', 'mmol/L', 'normal'],
      ['r-6', 'p-278', 'HGB', 'Haemoglobin', '10.2', 'g/dL', 'low'],
      ['r-7', 'p-340', 'ALT', 'Alanine aminotransferase', '48', 'U/L', 'high'],
      ['r-8', 'p-322', 'PLT', 'Platelets', '244', '×10⁹/L', 'normal'],
    ];
    for (final r in results) {
      batch.insert('lab_results', {
        'id': r[0], 'org_id': 'org-1', 'patient_id': r[1], 'test_code': r[2],
        'test_name': r[3], 'value': r[4], 'unit': r[5], 'flag': r[6],
        'status': 'final', 'resulted_by': 'u-lab-a', 'resulted_at': now,
        'version': 1, 'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    final orders = [
      ['o-1', 'p-102', 'Ceftriaxone 1g IV', 'medication', 'urgent', 'pending'],
      ['o-2', 'p-204', 'Paracetamol 1g PO', 'medication', 'routine', 'pending'],
      ['o-3', 'p-118', 'CBC repeat', 'lab', 'routine', 'completed'],
      ['o-4', 'p-256', 'Chest X-ray', 'imaging', 'routine', 'pending'],
      ['o-5', 'p-278', 'IV fluids 1L', 'medication', 'urgent', 'in_progress'],
      ['o-6', 'p-322', 'Renal panel', 'lab', 'routine', 'pending'],
      ['o-7', 'p-340', 'ECG', 'imaging', 'routine', 'completed'],
    ];
    for (final o in orders) {
      batch.insert('orders', {
        'id': o[0], 'org_id': 'org-1', 'patient_id': o[1], 'name': o[2],
        'order_type': o[3], 'priority': o[4], 'status': o[5],
        'ordered_by': 'u-doc-a', 'ordered_at': now,
        'version': 1, 'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    // (id, patient, number, scheme, amount, status, NHIS member, diagnosis, services)
    final claims = [
      ('c-1', 'p-102', 'CLM-2026-0412', 'NHIA', 480.50, 'submitted', 'NHIS-0088-4412', 'E11.9', 'A01;A03'),
      ('c-2', 'p-118', 'CLM-2026-0413', 'NHIA', 320.00, 'pending', 'NHIS-0091-2280', 'F41.1', 'B02;C01'),
      ('c-3', 'p-204', 'CLM-2026-0414', 'Cash', 155.75, 'draft', '', 'I10', 'A01'),
      ('c-4', 'p-256', 'CLM-2026-0415', 'NHIA', 210.00, 'submitted', 'NHIS-0112-7731', 'J18.9', 'A01;D04'),
      ('c-5', 'p-278', 'CLM-2026-0416', 'Private', 690.00, 'pending', '', 'K80.2', 'S05'),
    ];
    for (final c in claims) {
      batch.insert('claims', {
        'id': c.$1, 'org_id': 'org-1', 'facility_id': 'fac-a', 'patient_id': c.$2,
        'claim_number': c.$3, 'scheme': c.$4, 'amount': c.$5, 'status': c.$6,
        'bill_type': c.$4 == 'NHIA' ? 'insurance' : (c.$4 == 'Cash' ? 'cash' : 'private'),
        'payer_member_id': c.$7.isEmpty ? null : c.$7,
        'provider_code': 'GHS-NHIA-0421',
        'diagnosis_codes': c.$8, 'service_codes': c.$9,
        'currency': 'GHS',
        'submitted_at': c.$6 == 'draft' ? null : now,
        'version': 1, 'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    // Charge capture lines — two billed to c-1, three still uncaptured.
    // (id, patient, claim, code, name, category, quantity, unit price, status)
    final charges = [
      ('ch-1', 'p-102', 'c-1', 'A01', 'Consultation', 'consultation', 1.0, 80.0, 'billed'),
      ('ch-2', 'p-102', 'c-1', 'A03', 'Full blood count', 'lab', 1.0, 45.0, 'billed'),
      ('ch-3', 'p-118', null, 'B02', 'Ward admission', 'bed', 2.0, 60.0, 'captured'),
      ('ch-4', 'p-204', null, 'A01', 'Consultation', 'consultation', 1.0, 80.0, 'captured'),
      ('ch-5', 'p-256', null, 'D04', 'Chest X-ray', 'imaging', 1.0, 120.0, 'captured'),
    ];
    for (final ch in charges) {
      batch.insert('charges', {
        'id': ch.$1, 'org_id': 'org-1', 'patient_id': ch.$2,
        'encounter_id': null, 'claim_id': ch.$3,
        'service_code': ch.$4, 'service_name': ch.$5, 'category': ch.$6,
        'quantity': ch.$7, 'unit_price': ch.$8, 'amount': ch.$7 * ch.$8,
        'status': ch.$9, 'captured_by': 'u-billing',
        'version': 1, 'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    // Medication administration record — times relative to today.
    DateTime at(int hour, int minute) {
      final n = DateTime.now();
      return DateTime(n.year, n.month, n.day, hour, minute);
    }
    final meds = [
      ['m-1', 'p-102', 'Ceftriaxone 1g', 'IV', '14:00', 'due'],
      ['m-2', 'p-204', 'Paracetamol 1g', 'PO', '14:30', 'due'],
      ['m-3', 'p-118', 'Metformin 500mg', 'PO', '08:00', 'given'],
      ['m-4', 'p-256', 'IV Fluids 1L', 'IV', '13:00', 'in_progress'],
      ['m-5', 'p-278', 'Ibuprofen 400mg', 'PO', '09:00', 'given'],
      ['m-6', 'p-322', 'Amlodipine 5mg', 'PO', '16:00', 'due'],
      ['m-7', 'p-340', 'Insulin 10U', 'SC', '07:00', 'given'],
      ['m-8', 'p-102', 'Metronidazole 500mg', 'IV', '15:00', 'due'],
      ['m-9', 'p-301', 'Salbutamol inhaler', 'INH', '10:00', 'given'],
      ['m-10', 'p-355', 'Omeprazole 20mg', 'PO', '17:00', 'due'],
    ];
    for (final m in meds) {
      final parts = m[4].split(':');
      final scheduled = at(int.parse(parts[0]), int.parse(parts[1]));
      final isGiven = m[5] == 'given';
      batch.insert('medication_administrations', {
        'id': m[0], 'org_id': 'org-1', 'patient_id': m[1],
        'medication': m[2], 'dose': _doseFor(m[2]),
        'route': m[3], 'scheduled_at': scheduled.toIso8601String(),
        'given_at': isGiven ? scheduled.add(const Duration(minutes: 6)).toIso8601String() : null,
        'given_by': isGiven ? 'u-nurse-a' : null,
        'status': m[5], 'version': 1,
        'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    final conflicts = <({
      String id, String type, String rule, String patient, String summary,
      List<Map<String, dynamic>> candidates, Map<String, dynamic> context
    })>[
      (
        id: 'cf-1', type: 'allergy', rule: 'R-ALLERGY', patient: 'p-102',
        summary: 'Penicillin reaction: rash vs anaphylaxis',
        candidates: [
          {'op': 'set', 'value': {'substance': 'penicillin', 'reaction': 'rash'}, 'source': 'WS-04', 'time': 1},
          {'op': 'set', 'value': {'substance': 'penicillin', 'reaction': 'anaphylaxis'}, 'source': 'WS-07', 'time': 2},
        ],
        context: <String, dynamic>{},
      ),
      (
        id: 'cf-2', type: 'medication', rule: 'R-MEDICATION', patient: 'p-102',
        summary: 'Ceftriaxone dose differs between terminals',
        candidates: [
          {'value': {'status': 'active', 'dose': '1g'}, 'source': 'WS-04', 'time': 1},
          {'value': {'status': 'active', 'dose': '2g'}, 'source': 'WS-07', 'time': 2},
        ],
        context: <String, dynamic>{},
      ),
      (
        id: 'cf-3', type: 'encounter_status', rule: 'R-ADT', patient: 'p-301',
        summary: 'Encounter status: offline admitted vs server discharged',
        candidates: [
          {'value': 'admitted', 'source': 'WS-04', 'time': 1},
          {'value': 'discharged', 'source': 'server', 'time': 2},
        ],
        context: <String, dynamic>{},
      ),
    ];
    for (final cf in conflicts) {
      final candidates =
          cf.candidates.map(ConflictCandidate.fromMap).toList();
      final decision = ConflictArbiter.arbitrate(
        cf.rule, candidates, context: cf.context,
      );
      final rule = kConflictRules[cf.rule];
      batch.insert('conflict_cases', {
        'id': cf.id, 'org_id': 'org-1', 'data_type': cf.type,
        'rule_id': cf.rule, 'mechanism': rule?.mechanism,
        'review_role': rule?.reviewRole,
        'patient_id': cf.patient, 'summary': cf.summary,
        'candidates': jsonEncode(cf.candidates),
        'arbiter_result': decision.resolution?.toString(),
        'arbiter_detail': decision.detail,
        'status': 'open', 'version': 1,
        'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    // Node registry — replica status across the facility LAN and the bridge.
    final nodes = [
      ('node-ws04', 'Workstation 04 (this device)', 'workstation', 'LAN · 10.20.4.4', 'online', 0, 1240, 1),
      ('node-ws07', 'Workstation 07 · Nursing', 'nursing', 'LAN · 10.20.4.7', 'online', 2, 1188, 0),
      ('node-lab02', 'Lab terminal 02', 'lab', 'LAN · 10.20.4.12', 'offline', 5, 1102, 0),
      ('node-cloud', 'Cloud bridge', 'cloud_bridge', 'WAN · backup.tovolabs.io', 'online', 0, 964, 0),
    ];
    for (final n in nodes) {
      batch.insert('nodes', {
        'id': n.$1, 'name': n.$2, 'role': n.$3, 'address': n.$4,
        'status': n.$5, 'pending_count': n.$6, 'replicated_count': n.$7,
        'is_local': n.$8,
        'last_synced_at': n.$5 == 'offline' ? null : now,
        'schema_version': '5', 'policy_version': '1', 'protocol_version': '1',
        'created_at': now, 'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    // Durable outbox — a few pending deltas and two already acknowledged.
    final outbox = [
      ('ob-1', 'patient', 'p-102', 'update', '{"mrn":"MRN-000102","phone":"024 412 8890"}', 1, null),
      ('ob-2', 'order', 'o-1', 'create', '{"name":"Ceftriaxone 1g IV","priority":"urgent"}', 0, null),
      ('ob-3', 'lab_result', 'r-1', 'amend', '{"value":"6.4","flag":"critical"}', 0, null),
      ('ob-4', 'charge', 'ch-3', 'create', '{"service_code":"B02","amount":120.0}', 0, null),
      ('ob-5', 'claim', 'c-1', 'submit', '{"claim_number":"CLM-2026-0412"}', 0, null),
      ('ob-6', 'encounter', 'e-1', 'update', '{"status":"active","bed":"04"}', 1, now),
      ('ob-7', 'patient', 'p-204', 'create', '{"mrn":"MRN-000204"}', 1, now),
    ];
    for (final o in outbox) {
      batch.insert('outbox', {
        'id': o.$1, 'entity': o.$2, 'entity_id': o.$3, 'operation': o.$4,
        'payload': o.$5, 'attempts': o.$6, 'synced_at': o.$7,
        'created_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    // Facility rule registry. Every row maps to a real policy in the engine
    // and carries a reproducible dry-run vector. Critical safety rules are
    // readable but cannot be disabled by a facility administrator.
    // id, policy, name, effect, scope, critical, user, action, patient, facility, context
    final rules = [
      ('fr-01', 'forbid-cross-tenant', 'Cross-tenant isolation', 'forbid', 'organization', 1, 'u-nurse-b', 'viewRecord', 'p-301', 'fac-b', '{}'),
      ('fr-02', 'forbid-untrusted-device', 'Trusted device required', 'forbid', 'device', 1, 'u-nurse-a', 'viewRecord', 'p-102', 'fac-a', '{"trustedDevice":false}'),
      ('fr-03', 'forbid-inactive-user', 'Inactive staff denied', 'forbid', 'staff', 1, 'u-nurse-a', 'viewRecord', 'p-102', 'fac-a', '{"inactive":true}'),
      ('fr-04', 'forbid-expired-policy', 'Stale policy snapshot', 'forbid', 'facility', 1, 'u-nurse-a', 'viewRecord', 'p-102', 'fac-a', '{"stalePolicy":true}'),
      ('fr-05', 'forbid-sensitive-no-mfa', 'Sensitive field requires MFA', 'forbid', 'patient', 1, 'u-doc-a', 'viewSensitive', 'p-102', 'fac-a', '{"mfa":false}'),
      ('fr-06', 'forbid-billing-behavioral', 'Behavioral health not billable', 'forbid', 'patient', 1, 'u-billing', 'viewRecord', 'p-118', 'fac-a', '{"purposeOfUse":"billing"}'),
      ('fr-07', 'forbid-facility-mismatch', 'Facility mismatch', 'forbid', 'facility', 1, 'u-nurse-b', 'viewRecord', 'p-102', 'fac-b', '{}'),
      ('fr-08', 'perm-emergency-breakglass', 'Emergency break-glass', 'permit', 'patient', 1, 'u-nurse-b', 'viewRecord', 'p-102', 'fac-b', '{"purposeOfUse":"emergency","breakGlass":"p-102"}'),
      ('fr-09', 'perm-treatment-record', 'Care-team record access', 'permit', 'care_team', 0, 'u-nurse-a', 'viewRecord', 'p-102', 'fac-a', '{}'),
      ('fr-10', 'perm-treatment-sensitive', 'Care-team sensitive access', 'permit', 'care_team', 0, 'u-doc-a', 'viewSensitive', 'p-102', 'fac-a', '{}'),
      ('fr-11', 'perm-billing-record', 'Billing coding access', 'permit', 'billing', 0, 'u-billing', 'viewRecord', 'p-102', 'fac-a', '{"purposeOfUse":"billing"}'),
      ('fr-12', 'perm-facility-metadata', 'Director metadata access', 'permit', 'facility', 0, 'u-director', 'viewFacilityMetadata', null, 'fac-a', '{}'),
    ];
    for (final r in rules) {
      batch.insert('facility_rules', {
        'id': r.$1, 'org_id': 'org-1', 'facility_id': 'fac-a',
        'policy_id': r.$2,
        'name': r.$3,
        'description': '${r.$4} · ${r.$5}. Configured by Tovo Labs baseline; '
            'facility may ${r.$6 == 1 ? 'inspect only' : 'inspect and toggle'}.',
        'effect': r.$4, 'scope': r.$5,
        'critical': r.$6, 'enabled': 1,
        'test_user': r.$7, 'test_action': r.$8,
        'test_patient': r.$9, 'test_facility': r.$10,
        'test_context': r.$11,
        'version': 1, 'created_at': now, 'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    // Real user accounts. Role templates are the facility defaults; identity
    // and entitlement are separate records and can never lock each other out.
    // id, username, name, role, authz user, email
    final users = [
      ('u-1', 'a.kofi', 'Dr. A. Kofi', 'physician', 'u-doc-a', 'a.kofi@fac-a.klonn.local'),
      ('u-2', 'm.adjei', 'Sr. M. Adjei', 'nurse', 'u-nurse-a', 'm.adjei@fac-a.klonn.local'),
      ('u-3', 'k.owusu', 'K. Owusu', 'biller', 'u-billing', 'k.owusu@fac-a.klonn.local'),
      ('u-4', 'e.danso', 'Mrs. E. Danso', 'director', 'u-director', 'e.danso@fac-a.klonn.local'),
      ('u-5', 's.boateng', 'S. Boateng', 'lab', 'u-lab-a', 's.boateng@fac-a.klonn.local'),
      ('u-6', 'j.mensah', 'J. Mensah', 'physician', 'u-doc-a', 'j.mensah@fac-a.klonn.local'),
      ('u-7', 'a.sarpong', 'A. Sarpong', 'nurse', 'u-nurse-b', 'a.sarpong@fac-b.klonn.local'),
      ('u-8', 'r.help', 'R. Help', 'nurse', 'u-nurse-a', 'r.help@fac-a.klonn.local'),
    ];
    for (final u in users) {
      batch.insert('users', {
        'id': u.$1, 'org_id': 'org-1', 'facility_id': 'fac-a',
        'username': u.$2, 'full_name': u.$3, 'role_id': u.$4,
        'authz_user_id': u.$5, 'email': u.$6,
        'active': 1, 'mfa_enabled': 1,
        'permissions_json': '{}',
        'version': 1, 'created_at': now, 'updated_at': now,
        'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    // Entitlement starts ACTIVE. Its state is never a clinical access control.
    batch.insert('entitlement', {
      'id': 'ent-1', 'org_id': 'org-1', 'state': 'ACTIVE',
      'expires_at': DateTime.now().add(const Duration(days: 214)).toIso8601String(),
      'grace_until': DateTime.now().add(const Duration(days: 244)).toIso8601String(),
      'reason': 'Initial facility licence', 'changed_by': 'system',
      'version': 1, 'created_at': now, 'updated_at': now,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // Phase 1 clinical record. Times are relative so the command-center
    // queues always look live, even on a freshly installed node.
    String hoursAgo(int h) =>
        DateTime.now().subtract(Duration(hours: h)).toIso8601String();
    String daysFromNow(int d) =>
        DateTime.now().add(Duration(days: d)).toIso8601String();
    String atToday(int hour, int minute) {
      final n = DateTime.now();
      return DateTime(n.year, n.month, n.day, hour, minute).toIso8601String();
    }

    final vitals = [
      ('v-1', 'p-102', 'e-1', 4, 128, 82, 76, 16, 37.1, 98, 78.0, 174.0, 2, 'Ward round · pain improving'),
      ('v-2', 'p-102', 'e-1', 26, 132, 86, 80, 18, 37.3, 97, 78.2, 174.0, 3, 'Evening observation'),
      ('v-3', 'p-102', 'e-1', 50, 136, 88, 84, 18, 37.4, 96, 78.4, 174.0, 4, 'On admission'),
      ('v-4', 'p-118', 'e-2', 2, 118, 74, 92, 18, 38.4, 96, 62.0, 165.0, 5, 'Review after medication'),
      ('v-5', 'p-204', 'e-3', 8, 146, 88, 78, 16, 36.8, 97, 84.0, 178.0, 1, 'Routine observation'),
      ('v-6', 'p-256', 'e-5', 20, 124, 78, 88, 20, 37.0, 98, 70.0, 172.0, 0, 'Routine observation'),
      ('v-7', 'p-278', 'e-6', 30, 112, 70, 82, 17, 36.9, 99, 68.0, 168.0, 2, 'Post-operative'),
    ];
    for (final v in vitals) {
      batch.insert('vitals', {
        'id': v.$1, 'org_id': 'org-1', 'patient_id': v.$2, 'encounter_id': v.$3,
        'recorded_at': hoursAgo(v.$4), 'recorded_by': 'u-nurse-a',
        'systolic': v.$5, 'diastolic': v.$6, 'heart_rate': v.$7,
        'respiratory_rate': v.$8, 'temperature_c': v.$9, 'spo2': v.$10,
        'weight_kg': v.$11, 'height_cm': v.$12, 'pain_score': v.$13,
        'notes': v.$14, 'source': 'manual', 'version': 1,
        'created_at': hoursAgo(v.$4), 'updated_at': hoursAgo(v.$4), 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    final notes = [
      ('n-1', 'p-102', 'e-1', 'progress', 'Ward round · day 3',
       'Pain controlled on current regimen. HbA1c remains above target. '
       'Continue metformin, review glycaemic control at follow-up. No new allergy reaction.',
       'u-doc-a', 3, 'signed', 'normal'),
      ('n-2', 'p-102', 'e-1', 'nursing', 'Fluid balance · evening',
       'Intake 1.4 L, output 1.2 L. No oedema. Mobile with assistance.',
       'u-nurse-a', 6, 'signed', 'normal'),
      ('n-3', 'p-102', 'e-1', 'discharge', 'Discharge planning draft',
       'Medication reconciliation pending pharmacy confirmation. '
       'Needs NHIS follow-up card reprint.',
       'u-doc-a', 1, 'draft', 'normal'),
      ('n-4', 'p-118', 'e-2', 'specialist', 'Behavioural health review',
       'Symptom score improving. Sleep still interrupted. '
       'Behavioral health details restricted to direct care team.',
       'u-doc-a', 28, 'signed', 'behavioral_health'),
      ('n-5', 'p-204', 'e-3', 'progress', 'Hypertension review',
       'BP trending down. Continue current therapy and repeat renal panel in the morning.',
       'u-doc-a', 9, 'signed', 'normal'),
      ('n-6', 'p-322', 'e-8', 'nursing', 'Admission assessment',
       'Alert and oriented. Fall risk low. Allergy status confirmed with patient.',
       'u-nurse-a', 12, 'signed', 'normal'),
    ];
    for (final n in notes) {
      final signed = n.$9 == 'signed';
      batch.insert('clinical_notes', {
        'id': n.$1, 'org_id': 'org-1', 'patient_id': n.$2, 'encounter_id': n.$3,
        'note_type': n.$4, 'title': n.$5, 'body': n.$6,
        'authored_by': n.$7, 'authored_at': hoursAgo(n.$8),
        'signed_by': signed ? n.$7 : null,
        'signed_at': signed ? hoursAgo(n.$8 - 1) : null,
        'status': n.$9, 'sensitivity': n.$10,
        'version': 1, 'created_at': hoursAgo(n.$8), 'updated_at': hoursAgo(n.$8),
        'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    final problems = [
      ('pr-1', 'p-102', 'E11.9', 'Type 2 diabetes mellitus', 'diagnosis', '2016-06-01', 'active', 'moderate'),
      ('pr-2', 'p-102', 'I10', 'Essential hypertension', 'diagnosis', '2019-02-11', 'active', 'moderate'),
      ('pr-3', 'p-118', 'F41.1', 'Generalised anxiety disorder', 'behavioral', '2022-09-14', 'active', 'moderate'),
      ('pr-4', 'p-204', 'I10', 'Essential hypertension', 'diagnosis', '2018-03-20', 'active', 'moderate'),
      ('pr-5', 'p-278', 'K80.2', 'Cholelithiasis', 'diagnosis', '2025-11-03', 'active', 'moderate'),
      ('pr-6', 'p-256', 'J18.9', 'Pneumonia', 'diagnosis', '2026-05-08', 'resolved', 'moderate'),
    ];
    for (final pr in problems) {
      batch.insert('problem_list', {
        'id': pr.$1, 'org_id': 'org-1', 'patient_id': pr.$2, 'code': pr.$3,
        'title': pr.$4, 'category': pr.$5, 'onset_date': pr.$6,
        'status': pr.$7, 'severity': pr.$8,
        'notes': '', 'recorded_by': 'u-doc-a', 'version': 1,
        'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    final documents = [
      ('d-1', 'p-102', 'Chest X-ray report', 'imaging', 'cxr-p102.pdf', 'application/pdf', 284000, 'cxr-p102', 72),
      ('d-2', 'p-102', 'NHIS membership card', 'insurance', 'nhis-p102.jpg', 'image/jpeg', 142000, 'nhis-p102', 40),
      ('d-3', 'p-118', 'Behavioural health consent', 'consent', 'consent-p118.pdf', 'application/pdf', 96000, 'consent-p118', 30),
      ('d-4', 'p-204', 'Renal panel printout', 'lab', 'renal-p204.pdf', 'application/pdf', 78000, 'renal-p204', 18),
    ];
    for (final d in documents) {
      batch.insert('documents', {
        'id': d.$1, 'org_id': 'org-1', 'patient_id': d.$2, 'encounter_id': null,
        'title': d.$3, 'document_type': d.$4, 'file_name': d.$5,
        'mime_type': d.$6, 'size_bytes': d.$7,
        'sha256': sha256.convert(utf8.encode(d.$8)).toString(),
        'uri': 'local://documents/${d.$5}', 'status': 'available',
        'uploaded_by': 'u-nurse-a', 'uploaded_at': hoursAgo(d.$9),
        'version': 1, 'created_at': hoursAgo(d.$9), 'updated_at': hoursAgo(d.$9),
        'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    final appointments = [
      ('ap-1', 'p-102', 'follow_up', 'Medical', daysFromNow(1), 'u-doc-a', 'Diabetes and blood pressure review', 'booked', null),
      ('ap-2', 'p-231', 'consultation', 'Clinic', atToday(10, 0), 'u-doc-a', 'Persistent cough', 'completed', atToday(9, 52)),
      ('ap-3', 'p-322', 'follow_up', 'Clinic', atToday(14, 15), 'u-doc-a', 'Review admission notes', 'booked', null),
      ('ap-4', 'p-301', 'emergency', 'Emergency', atToday(11, 30), 'u-doc-a', 'Chest discomfort', 'checked_in', atToday(11, 24)),
      ('ap-5', 'p-355', 'consultation', 'Clinic', daysFromNow(2), 'u-doc-a', 'Routine check', 'booked', null),
    ];
    for (final a in appointments) {
      batch.insert('appointments', {
        'id': a.$1, 'org_id': 'org-1', 'patient_id': a.$2,
        'appointment_type': a.$3, 'department': a.$4, 'scheduled_at': a.$5,
        'duration_minutes': 30, 'provider_id': a.$6, 'reason': a.$7,
        'status': a.$8, 'checked_in_at': a.$9, 'version': 1,
        'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    final queues = [
      ('q-1', 'p-231', null, 'outpatient', 'Clinic', 'routine', 1, atToday(9, 52)),
      ('q-2', 'p-322', null, 'outpatient', 'Clinic', 'routine', 2, atToday(10, 5)),
      ('q-3', 'p-355', null, 'outpatient', 'Clinic', 'routine', 3, atToday(10, 18)),
      ('q-4', 'p-301', 'e-7', 'emergency', 'Emergency', 'urgent', 1, atToday(11, 24)),
      ('q-5', 'p-102', 'e-1', 'ward_round', 'Medical', 'routine', 1, hoursAgo(5)),
    ];
    for (final q in queues) {
      final status = q.$1 == 'q-3' ? 'called' : (q.$1 == 'q-5' ? 'completed' : 'waiting');
      batch.insert('queue_entries', {
        'id': q.$1, 'org_id': 'org-1', 'patient_id': q.$2, 'encounter_id': q.$3,
        'queue_type': q.$4, 'department': q.$5, 'priority': q.$6,
        'status': status, 'position': q.$7, 'checked_in_at': q.$8,
        'called_at': status == 'called' ? atToday(10, 30) : null,
        'started_at': status == 'called' ? atToday(10, 33) : null,
        'completed_at': status == 'completed' ? hoursAgo(4) : null,
        'notes': '', 'version': 1,
        'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    final consents = [
      ('cs-1', 'p-102', 'treatment', 'General inpatient treatment', hoursAgo(720), null, null, 'N. Mensah'),
      ('cs-2', 'p-102', 'procedure', 'Minor surgical procedure', hoursAgo(168), daysFromNow(14), null, 'Dr. A. Kofi'),
      ('cs-3', 'p-118', 'behavioral_health', 'Behavioural health information sharing', hoursAgo(480), null, null, 'K. Serwaa'),
      ('cs-4', 'p-204', 'research', 'De-identified quality improvement', hoursAgo(240), null, hoursAgo(48), 'Y. Boateng'),
    ];
    for (final c in consents) {
      batch.insert('consents', {
        'id': c.$1, 'org_id': 'org-1', 'patient_id': c.$2,
        'consent_type': c.$3, 'purpose': c.$4, 'granted': 1,
        'granted_at': c.$5, 'expires_at': c.$6, 'withdrawn_at': c.$7,
        'witness_name': c.$8, 'recorded_by': 'u-nurse-a', 'notes': '',
        'version': 1, 'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    final identifiers = [
      ('pi-1', 'p-102', 'nhis', 'NHIS-0088-4412', 1),
      ('pi-2', 'p-102', 'legacy_mrn', 'MRN-000077', 1),
      ('pi-3', 'p-118', 'nhis', 'NHIS-0091-2280', 1),
      ('pi-4', 'p-204', 'national_id', 'GHA-22918472-1', 0),
      ('pi-5', 'p-278', 'legacy_mrn', 'MRN-000191', 1),
    ];
    for (final i in identifiers) {
      batch.insert('patient_identifiers', {
        'id': i.$1, 'org_id': 'org-1', 'patient_id': i.$2,
        'identifier_type': i.$3, 'value': i.$4, 'verified': i.$5,
        'version': 1, 'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    // Durable audit seed — a real hash chain, not in-memory demonstration rows.
    final seedEvents = [
      ('u-doc-a', 'Dr. A. Kofi', 'viewRecord', 'p-102', 'perm-treatment-record', true, 'Care-team treatment access', '{}', 240),
      ('u-nurse-a', 'Sr. M. Adjei', 'record_vitals', 'p-102', 'perm-treatment-record', true, 'Vitals recorded during ward round', '{}', 180),
      ('u-billing', 'K. Owusu', 'viewSensitive', 'p-118', 'forbid-billing-behavioral', false, 'Behavioral health records are not billable', '{"purposeOfUse":"billing"}', 120),
      ('u-nurse-b', 'Emergency team', 'viewRecord', 'p-102', 'perm-emergency-breakglass', true, 'Scoped emergency access', '{"purposeOfUse":"emergency"}', 60),
    ];
    String? previous;
    for (var i = 0; i < seedEvents.length; i++) {
      final e = seedEvents[i];
      final at = DateTime.now().subtract(Duration(seconds: e.$9)).toIso8601String();
      final sequence = i + 1;
      final hash = AuditChain.compute(
        sequence: sequence,
        occurredAt: at,
        actorId: e.$1,
        actorName: e.$2,
        action: e.$3,
        patientId: e.$4,
        policyId: e.$5,
        allowed: e.$6,
        reason: e.$7,
        context: e.$8,
        previousHash: previous,
      );
      batch.insert('audit_log', {
        'id': 'audit-seed-${sequence.toString().padLeft(4, '0')}',
        'org_id': 'org-1', 'actor_id': e.$1, 'actor_name': e.$2,
        'action': e.$3, 'patient_id': e.$4, 'resource': e.$4,
        'policy_id': e.$5, 'decision': e.$6 ? 1 : 0,
        'reason': e.$7, 'context': e.$8,
        'occurred_at': at, 'sequence': sequence,
        'prev_hash': previous, 'hash': hash,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      previous = hash;
    }

    await batch.commit(noResult: true);
  }

  // ---------------------------------------------------------------- patients
  Future<List<Patient>> patients({String? search}) async {
    final db = await _database;
    final rows = await db.query(
      'patients',
      where: "merged_into IS NULL",
      orderBy: 'last_name ASC, first_name ASC',
    );
    return rows.map(Patient.fromMap).toList();
  }

  /// Generate an MRN from the durable record, not from a random timestamp.
  /// Existing identifiers are preserved; a new number never reuses a gap.
  Future<String> nextMrn() async {
    final db = await _database;
    final rows = await db.query('patients', columns: ['mrn']);
    var highest = 0;
    for (final row in rows) {
      final suffix = (row['mrn'] as String? ?? '').split('-').last;
      final parsed = int.tryParse(suffix);
      if (parsed != null && parsed > highest) highest = parsed;
    }
    return 'MRN-${(highest + 1).toString().padLeft(6, '0')}';
  }

  /// Directory rows carry identity-quality and chart-depth indicators so the
  /// UI can show registration risk without opening each chart.
  Future<List<PatientRow>> patientRows() async {
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT p.*,
        (SELECT COUNT(*) FROM patient_identifiers i WHERE i.patient_id = p.id)
          AS identifier_count,
        (SELECT COUNT(*) FROM clinical_notes n WHERE n.patient_id = p.id)
          AS note_count,
        (SELECT COUNT(*) FROM documents d WHERE d.patient_id = p.id)
          AS document_count,
        (SELECT COUNT(*) FROM patients q
          WHERE q.id <> p.id
            AND q.merged_into IS NULL
            AND q.is_emergency = 0
            AND p.is_emergency = 0
            AND (
              (TRIM(IFNULL(p.phone, '')) <> ''
               AND LOWER(TRIM(p.phone)) = LOWER(TRIM(q.phone)))
              OR (p.date_of_birth = q.date_of_birth
                  AND LOWER(TRIM(p.first_name)) = LOWER(TRIM(q.first_name))
                  AND LOWER(TRIM(p.last_name)) = LOWER(TRIM(q.last_name)))
            )) AS duplicate_count
      FROM patients p
      WHERE p.merged_into IS NULL
      ORDER BY p.last_name ASC, p.first_name ASC
    ''');
    return rows.map(PatientRow.fromMap).toList();
  }

  Future<List<PatientIdentifier>> allIdentifiers() async {
    final db = await _database;
    final rows = await db.query('patient_identifiers', orderBy: 'identifier_type ASC');
    return rows.map(PatientIdentifier.fromMap).toList();
  }

  Future<Patient?> patient(String id) async {
    final db = await _database;
    final rows = await db.query('patients', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Patient.fromMap(rows.first);
  }

  Future<void> insertPatient(Patient p) async {
    final db = await _database;
    await db.insert('patients', {
      ...p.toMap(),
      'org_id': 'org-1',
      'created_at': _now(),
      'updated_at': _now(),
      'origin_node': 'WS-04',
    });
  }

  Future<void> updatePatient(Patient p) async {
    final db = await _database;
    await db.update(
      'patients',
      {
        'mrn': p.mrn,
        'first_name': p.firstName,
        'last_name': p.lastName,
        'date_of_birth': p.dateOfBirth,
        'sex': p.sex,
        'phone': p.phone,
        'address': p.address,
        'sensitivity': p.sensitivity,
        'status': p.status,
        'version': p.version + 1,
        'updated_at': _now(),
      },
      where: 'id = ?',
      whereArgs: [p.id],
    );
  }

  Future<List<Allergy>> allergiesFor(String patientId) async {
    final db = await _database;
    final rows = await db.query('allergies', where: 'patient_id = ?', whereArgs: [patientId]);
    return rows.map(Allergy.fromMap).toList();
  }

  // -------------------------------------------------------- clinical record

  Future<List<Vital>> vitalsFor(String patientId) async {
    final db = await _database;
    final rows = await db.query(
      'vitals',
      where: 'patient_id = ?',
      whereArgs: [patientId],
      orderBy: 'recorded_at DESC',
    );
    return rows.map(Vital.fromMap).toList();
  }

  Future<Vital?> latestVital(String patientId) async {
    final db = await _database;
    final rows = await db.query(
      'vitals',
      where: 'patient_id = ?',
      whereArgs: [patientId],
      orderBy: 'recorded_at DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : Vital.fromMap(rows.first);
  }

  /// Record an observation set. Vitals are append-only; a correction is a new
  /// row with its own provenance, never a silent overwrite of a clinical fact.
  Future<Vital> recordVitals({
    required String patientId,
    String? encounterId,
    int? systolic,
    int? diastolic,
    int? heartRate,
    int? respiratoryRate,
    double? temperatureC,
    int? spo2,
    double? weightKg,
    double? heightCm,
    int? painScore,
    String notes = '',
    String recordedBy = 'u-nurse-a',
    String source = 'manual',
  }) async {
    if ((await patient(patientId)) == null) {
      throw StateError('Patient $patientId does not exist');
    }
    final db = await _database;
    final now = _now();
    final id = 'v-${DateTime.now().microsecondsSinceEpoch}';
    await db.insert('vitals', {
      'id': id,
      'org_id': 'org-1',
      'patient_id': patientId,
      'encounter_id': encounterId,
      'recorded_at': now,
      'recorded_by': recordedBy,
      'systolic': systolic,
      'diastolic': diastolic,
      'heart_rate': heartRate,
      'respiratory_rate': respiratoryRate,
      'temperature_c': temperatureC,
      'spo2': spo2,
      'weight_kg': weightKg,
      'height_cm': heightCm,
      'pain_score': painScore,
      'notes': notes.trim(),
      'source': source,
      'version': 1,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    return (await db.query('vitals', where: 'id = ?', whereArgs: [id], limit: 1))
        .map(Vital.fromMap)
        .first;
  }

  /// Append an explicit, justified state change to the audit chain. A failed
  /// write is reported to the caller instead of silently hiding a failure.
  Future<void> logClinicalAction({
    required String actor,
    required String action,
    required String patientId,
    required String reason,
    Map<String, Object?> context = const {},
  }) {
    return appendAudit(
      actorId: actor,
      actorName: actor,
      action: action,
      patientId: patientId,
      policyId: 'clinical-workflow',
      allowed: true,
      reason: reason,
      context: jsonEncode(context),
    ).then((_) {});
  }

  Future<List<QueueView>> queueViews({String? department, bool activeOnly = false}) async {
    final db = await _database;
    return db.queueViews(department: department, activeOnly: activeOnly);
  }

  Future<List<AppointmentView>> appointmentViews({bool todayOnly = false}) async {
    final db = await _database;
    return db.appointmentViews(todayOnly: todayOnly);
  }

  Future<List<ClinicalNote>> notesFor(String patientId) async {
    final db = await _database;
    final rows = await db.query(
      'clinical_notes',
      where: 'patient_id = ?',
      whereArgs: [patientId],
      orderBy: 'authored_at DESC',
    );
    return rows.map(ClinicalNote.fromMap).toList();
  }

  Future<ClinicalNote> createNote({
    required String patientId,
    String? encounterId,
    required String noteType,
    required String title,
    required String body,
    String authoredBy = 'u-doc-a',
    String sensitivity = 'normal',
  }) async {
    if ((await patient(patientId)) == null) {
      throw StateError('Patient $patientId does not exist');
    }
    if (title.trim().isEmpty || body.trim().isEmpty) {
      throw StateError('A note needs a title and content');
    }
    final normalizedType = noteType.trim().toLowerCase();
    if (!const {'progress', 'nursing', 'specialist', 'discharge', 'consultation'}.contains(normalizedType)) {
      throw StateError('Unsupported clinical note type');
    }
    if (!const {'normal', 'behavioral_health', 'high_risk'}.contains(sensitivity)) {
      throw StateError('Unsupported note sensitivity');
    }
    final db = await _database;
    final now = _now();
    final id = const Uuid().v4();
    await db.insert('clinical_notes', {
      'id': id,
      'org_id': 'org-1',
      'patient_id': patientId,
      'encounter_id': encounterId,
      'note_type': normalizedType,
      'title': title.trim(),
      'body': body.trim(),
      'authored_by': authoredBy,
      'authored_at': now,
      'status': 'draft',
      'sensitivity': sensitivity,
      'version': 1,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    return (await db.query('clinical_notes', where: 'id = ?', whereArgs: [id], limit: 1))
        .map(ClinicalNote.fromMap)
        .first;
  }

  /// Signing is accountable and terminal. Editing a signed note is impossible;
  /// [amendNote] creates a linked correction instead.
  Future<void> signNote(String id, {String? signedBy}) async {
    final db = await _database;
    final rows = await db.query(
      'clinical_notes', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) return;
    final row = rows.first;
    if (row['status'] == 'signed') {
      throw StateError('A signed note cannot be signed again');
    }
    final now = _now();
    final signer = (signedBy == null || signedBy.trim().isEmpty)
        ? row['authored_by']
        : signedBy.trim();
    await db.update('clinical_notes', {
      'status': 'signed',
      'signed_by': signer,
      'signed_at': now,
      'updated_at': now,
      'version': ((row['version'] as int?) ?? 1) + 1,
    }, where: 'id = ?', whereArgs: [id]);
  }

  /// Update only an unsigned draft. Signed content is never overwritten, even
  /// when a draft editor is opened before another user signs it.
  Future<void> updateDraftNote(
    String id, {
    required String title,
    required String body,
    String? noteType,
    String? sensitivity,
  }) async {
    if (title.trim().isEmpty || body.trim().isEmpty) {
      throw StateError('A note needs a title and content');
    }
    final normalizedType = noteType?.trim().toLowerCase();
    if (normalizedType != null &&
        !const {'progress', 'nursing', 'specialist', 'discharge', 'consultation'}.contains(normalizedType)) {
      throw StateError('Unsupported clinical note type');
    }
    if (sensitivity != null && !const {'normal', 'behavioral_health', 'high_risk'}.contains(sensitivity)) {
      throw StateError('Unsupported note sensitivity');
    }
    final db = await _database;
    final rows = await db.query('clinical_notes', where: 'id = ? and status = ?',
        whereArgs: [id, 'draft'], limit: 1);
    if (rows.isEmpty) {
      throw StateError('This note is no longer an editable draft');
    }
    final changed = await db.transaction((txn) async {
      // Read and write the same row in the transaction so another station
      // cannot sign the note between the check and this optimistic update.
      final current = await txn.query('clinical_notes',
          where: 'id = ? and status = ? and version = ?',
          whereArgs: [id, 'draft', rows.first['version']],
          limit: 1);
      if (current.isEmpty) {
        throw StateError('This note is no longer an editable draft');
      }
      return txn.update('clinical_notes', {
        'title': title.trim(),
        'body': body.trim(),
        'note_type': ?normalizedType,
        'sensitivity': ?sensitivity,
        'updated_at': _now(),
        'version': ((rows.first['version'] as int?) ?? 1) + 1,
      }, where: 'id = ? and status = ? and version = ?',
          whereArgs: [id, 'draft', rows.first['version']]);
    });
    if (changed != 1) throw StateError('This note is no longer an editable draft');
  }

  Future<ClinicalNote> amendNote(
    String originalId, {
    required String title,
    required String body,
    String authoredBy = 'u-doc-a',
  }) async {
    final db = await _database;
    final rows = await db.query(
      'clinical_notes', where: 'id = ?', whereArgs: [originalId], limit: 1,
    );
    if (rows.isEmpty) throw StateError('Note not found');
    final original = ClinicalNote.fromMap(rows.first);
    if (!original.signed) {
      throw StateError('Only a signed note can be amended');
    }
    if (title.trim().isEmpty || body.trim().isEmpty) {
      throw StateError('An amendment needs a title and content');
    }
    final now = _now();
    final id = const Uuid().v4();
    await db.insert('clinical_notes', {
      'id': id,
      'org_id': 'org-1',
      'patient_id': original.patientId,
      'encounter_id': original.encounterId,
      'note_type': original.noteType,
      'title': title.trim(),
      'body': body.trim(),
      'authored_by': authoredBy,
      'authored_at': now,
      'signed_by': authoredBy,
      'signed_at': now,
      'status': 'signed',
      'sensitivity': original.sensitivity,
      'amended_from': originalId,
      'version': 1,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    return (await db.query('clinical_notes', where: 'id = ?', whereArgs: [id], limit: 1))
        .map(ClinicalNote.fromMap)
        .first;
  }

  Future<List<Problem>> problemsFor(String patientId) async {
    final db = await _database;
    final rows = await db.query(
      'problem_list',
      where: 'patient_id = ?',
      whereArgs: [patientId],
      orderBy: "CASE status WHEN 'active' THEN 0 ELSE 1 END, title ASC",
    );
    return rows.map(Problem.fromMap).toList();
  }

  Future<Problem> createProblem({
    required String patientId,
    required String title,
    String? code,
    String category = 'diagnosis',
    String? onsetDate,
    String severity = 'moderate',
    String notes = '',
    String recordedBy = 'u-doc-a',
  }) async {
    if ((await patient(patientId)) == null) {
      throw StateError('Patient $patientId does not exist');
    }
    if (title.trim().isEmpty) throw StateError('A problem needs a title');
    final diagnosisCode = code?.trim().toUpperCase() ?? '';
    if (diagnosisCode.isNotEmpty && !IcdLookup.isValid(diagnosisCode)) {
      throw StateError('Choose a code from the local ICD-10 reference or leave it blank');
    }
    if (onsetDate != null && DateTime.tryParse(onsetDate) == null) {
      throw StateError('Enter the problem onset as YYYY-MM-DD');
    }
    final db = await _database;
    final now = _now();
    final id = 'pr-${DateTime.now().microsecondsSinceEpoch}';
    await db.insert('problem_list', {
      'id': id,
      'org_id': 'org-1',
      'patient_id': patientId,
      'code': code?.trim().isEmpty == true ? null : code?.trim(),
      'title': title.trim(),
      'category': category,
      'onset_date': onsetDate,
      'status': 'active',
      'severity': severity,
      'notes': notes.trim(),
      'recorded_by': recordedBy,
      'version': 1,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    return (await db.query('problem_list', where: 'id = ?', whereArgs: [id], limit: 1))
        .map(Problem.fromMap)
        .first;
  }

  Future<void> setProblemStatus(String id, String status) async {
    if (!const {'active', 'resolved', 'inactive'}.contains(status)) {
      throw StateError('Unknown problem status $status');
    }
    final db = await _database;
    final rows = await db.query(
      'problem_list', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) return;
    await db.update('problem_list', {
      'status': status,
      'updated_at': _now(),
      'version': ((rows.first['version'] as int?) ?? 1) + 1,
    }, where: 'id = ?', whereArgs: [id]);
  }

  Future<List<PatientDocument>> documentsFor(String patientId) async {
    final db = await _database;
    final rows = await db.query(
      'documents',
      where: 'patient_id = ?',
      whereArgs: [patientId],
      orderBy: 'uploaded_at DESC',
    );
    return rows.map(PatientDocument.fromMap).toList();
  }

  Future<PatientDocument> addDocument({
    required String patientId,
    required String title,
    required String documentType,
    required String fileName,
    required String mimeType,
    required int sizeBytes,
    required String sha256,
    String? uri,
    String? encounterId,
    String uploadedBy = 'u-nurse-a',
  }) async {
    if ((await patient(patientId)) == null) {
      throw StateError('Patient $patientId does not exist');
    }
    if (sha256.trim().length != 64) {
      throw StateError('A document needs a SHA-256 integrity digest');
    }
    final db = await _database;
    final now = _now();
    final id = 'd-${DateTime.now().microsecondsSinceEpoch}';
    await db.insert('documents', {
      'id': id,
      'org_id': 'org-1',
      'patient_id': patientId,
      'encounter_id': encounterId,
      'title': title.trim(),
      'document_type': documentType,
      'file_name': fileName,
      'mime_type': mimeType,
      'size_bytes': sizeBytes,
      'sha256': sha256.trim().toLowerCase(),
      'uri': uri,
      'status': 'available',
      'uploaded_by': uploadedBy,
      'uploaded_at': now,
      'version': 1,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    return (await db.query('documents', where: 'id = ?', whereArgs: [id], limit: 1))
        .map(PatientDocument.fromMap)
        .first;
  }

  // ---- Encrypted document vault ------------------------------------------
  //
  // The session key lives only in this field. It is derived from a passphrase
  // that is never persisted, so a locked vault cannot block clinical work:
  // chart metadata remains readable and other modules are unaffected.
  Uint8List? _vaultKey;

  bool get vaultUnlocked => _vaultKey != null;

  Future<VaultConfig?> vaultConfig() async {
    final db = await _database;
    final rows = await db.query('vault_config', limit: 1);
    if (rows.isEmpty) return null;
    return VaultConfig.fromMap(rows.first);
  }

  Future<void> configureVault({
    required String passphrase,
    required String actor,
  }) async {
    if ((await vaultConfig()) != null) {
      throw StateError('The vault is already configured on this workstation');
    }
    final salt = VaultCrypto.newSalt();
    final key = VaultCrypto.deriveKey(passphrase, salt);
    final verifier = VaultCrypto.makeVerifier(key);
    final db = await _database;
    final now = _now();
    await db.insert('vault_config', {
      'id': 'vcfg-${DateTime.now().microsecondsSinceEpoch}',
      'org_id': 'org-1',
      'salt': salt,
      'verifier': verifier,
      'kdf_iterations': VaultCrypto.kdfIterations,
      'algorithm': VaultCrypto.algorithm,
      'created_by': actor,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    _vaultKey = key;
    await _vaultEvent(
      action: 'vault_configured',
      actor: actor,
      reason: 'AES-256-GCM vault configured locally',
    );
    await appendAudit(
      actorId: actor,
      actorName: actor,
      action: 'vault_configured',
      policyId: 'document-vault',
      allowed: true,
      reason: 'Passphrase-derived key created for this session only',
      context: jsonEncode({'algorithm': VaultCrypto.algorithm}),
    );
  }

  Future<bool> unlockVault({
    required String passphrase,
    required String actor,
  }) async {
    final config = await vaultConfig();
    if (config == null) {
      throw StateError('The vault has not been configured on this workstation');
    }
    final key = VaultCrypto.deriveKey(
      passphrase,
      config.salt,
      iterations: config.kdfIterations,
    );
    final ok = VaultCrypto.verifyKey(key, config.verifier);
    if (ok) {
      _vaultKey = key;
    } else {
      _vaultKey = null;
    }
    await _vaultEvent(
      action: ok ? 'vault_unlocked' : 'vault_unlock_failed',
      actor: actor,
      reason: ok ? 'Vault key verified' : 'Passphrase verification failed',
    );
    await appendAudit(
      actorId: actor,
      actorName: actor,
      action: 'vault_unlock',
      policyId: 'document-vault',
      allowed: ok,
      reason: ok ? 'Vault key verified' : 'Passphrase verification failed',
      context: jsonEncode({'algorithm': config.algorithm}),
    );
    return ok;
  }

  void lockVault() {
    _vaultKey = null;
  }

  Future<void> _vaultEvent({
    required String action,
    required String actor,
    required String reason,
    String? documentId,
    String patientId = '',
    Map<String, Object?> context = const {},
  }) async {
    final db = await _database;
    final now = _now();
    await db.insert('vault_events', {
      'id': 've-${DateTime.now().microsecondsSinceEpoch}-${const Uuid().v4().substring(0, 6)}',
      'org_id': 'org-1',
      'document_id': documentId,
      'patient_id': patientId,
      'action': action,
      'actor': actor,
      'reason': reason,
      'context': jsonEncode(context),
      'occurred_at': now,
      'version': 1,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
  }

  Future<VaultDocument> addVaultDocument({
    required String patientId,
    required String title,
    required String documentType,
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
    String encounterId = '',
    required String actor,
  }) async {
    final key = _vaultKey;
    if (key == null) throw StateError('Unlock the vault before adding documents');
    if ((await patient(patientId)) == null) {
      throw StateError('Patient $patientId does not exist');
    }
    if (title.trim().isEmpty || fileName.trim().isEmpty) {
      throw StateError('A vault document needs a title and file name');
    }
    if (bytes.isEmpty) throw StateError('The document is empty');
    final payload = VaultCrypto.encrypt(bytes, key);
    final db = await _database;
    final now = _now();
    final id = 'doc-${const Uuid().v4()}';
    await db.insert('documents', {
      'id': id,
      'org_id': 'org-1',
      'patient_id': patientId,
      'encounter_id': encounterId.isEmpty ? null : encounterId,
      'title': title.trim(),
      'document_type': documentType.trim(),
      'file_name': fileName.trim(),
      'mime_type': mimeType.trim().isEmpty
          ? 'application/octet-stream'
          : mimeType.trim(),
      'size_bytes': bytes.length,
      'sha256': payload.digest,
      'uri': 'vault://$id',
      'status': 'available',
      'ciphertext': payload.ciphertext,
      'iv': payload.iv,
      'crypto_algorithm': VaultCrypto.algorithm,
      'integrity_hash': payload.digest,
      'encrypted_at': now,
      'vault_status': 'sealed',
      'uploaded_by': actor,
      'uploaded_at': now,
      'version': 1,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    await _vaultEvent(
      action: 'document_sealed',
      actor: actor,
      reason: 'Document sealed with ${VaultCrypto.algorithm}',
      documentId: id,
      patientId: patientId,
    );
    await logClinicalAction(
      actor: actor,
      action: 'vault_document_added',
      patientId: patientId,
      reason: 'Encrypted document added: ${title.trim()}',
      context: {'document_id': id, 'algorithm': VaultCrypto.algorithm},
    );
    return (await db.query(
      'documents', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(VaultDocument.fromMap).first;
  }

  Future<List<VaultDocument>> vaultDocuments({String? patientId}) async {
    final db = await _database;
    final rows = await db.query(
      'documents',
      where: patientId == null ? null : 'patient_id = ?',
      whereArgs: patientId == null ? null : [patientId],
      orderBy: "CASE vault_status WHEN 'quarantined' THEN 0 ELSE 1 END, uploaded_at DESC",
    );
    return rows.map(VaultDocument.fromMap).toList();
  }

  Future<List<VaultEvent>> vaultEvents({
    String? documentId,
    String? patientId,
  }) async {
    final db = await _database;
    final where = <String>[];
    final args = <Object?>[];
    if (documentId != null) {
      where.add('document_id = ?');
      args.add(documentId);
    }
    if (patientId != null) {
      where.add('patient_id = ?');
      args.add(patientId);
    }
    final rows = await db.query(
      'vault_events',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: where.isEmpty ? null : args,
      orderBy: 'occurred_at DESC, rowid DESC',
    );
    return rows.map(VaultEvent.fromMap).toList();
  }

  Future<Uint8List> readVaultDocument(String id, String actor) async {
    final key = _vaultKey;
    if (key == null) throw StateError('Unlock the vault before reading documents');
    final db = await _database;
    final rows = await db.query(
      'documents', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) throw StateError('Document not found');
    final row = rows.first;
    if (row['vault_status'] == 'quarantined') {
      throw StateError('The document is quarantined and cannot be read');
    }
    if (row['vault_status'] != 'sealed') {
      throw StateError('The document is not in the encrypted vault');
    }
    final bytes = await _decryptAndVerify(row, key, id, actor);
    await _vaultEvent(
      action: 'document_opened',
      actor: actor,
      reason: 'Decrypted document passed integrity verification',
      documentId: id,
      patientId: row['patient_id'] as String,
    );
    await logClinicalAction(
      actor: actor,
      action: 'vault_document_read',
      patientId: row['patient_id'] as String,
      reason: 'Encrypted document opened',
      context: {'document_id': id},
    );
    return bytes;
  }

  Future<bool> verifyVaultDocument(String id, String actor) async {
    final key = _vaultKey;
    if (key == null) throw StateError('Unlock the vault before verifying documents');
    final db = await _database;
    final rows = await db.query(
      'documents', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) throw StateError('Document not found');
    final row = rows.first;
    if (row['vault_status'] != 'sealed') return false;
    try {
      await _decryptAndVerify(row, key, id, actor);
      await _vaultEvent(
        action: 'document_verified',
        actor: actor,
        reason: 'Ciphertext and integrity hash verified',
        documentId: id,
        patientId: row['patient_id'] as String,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Uint8List> _decryptAndVerify(
    Map<String, dynamic> row,
    Uint8List key,
    String id,
    String actor,
  ) async {
    final ciphertext = _asBlob(row['ciphertext']);
    final iv = _asBlob(row['iv']);
    final expected = row['integrity_hash'] as String? ?? '';
    try {
      final plain = VaultCrypto.decrypt(ciphertext, key, iv);
      final digest = sha256.convert(plain).toString();
      if (digest != expected || digest != (row['sha256'] as String? ?? '')) {
        throw StateError('Integrity hash mismatch');
      }
      return plain;
    } catch (_) {
      await quarantineVaultDocument(
        id,
        reason: 'Decryption or integrity verification failed',
        actor: actor,
      );
      rethrow;
    }
  }

  Uint8List _asBlob(Object? value) {
    if (value is Uint8List) return value;
    if (value is List<int>) return Uint8List.fromList(value);
    return Uint8List(0);
  }

  Future<void> quarantineVaultDocument(
    String id, {
    required String reason,
    required String actor,
  }) async {
    if (reason.trim().isEmpty) {
      throw StateError('A quarantine reason is required');
    }
    final db = await _database;
    final rows = await db.query(
      'documents', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) return;
    await db.update('documents', {
      'vault_status': 'quarantined',
      'status': 'quarantined',
      'updated_at': _now(),
      'version': ((rows.first['version'] as int?) ?? 1) + 1,
    }, where: 'id = ?', whereArgs: [id]);
    await _vaultEvent(
      action: 'document_quarantined',
      actor: actor,
      reason: reason.trim(),
      documentId: id,
      patientId: rows.first['patient_id'] as String? ?? '',
    );
    await logClinicalAction(
      actor: actor,
      action: 'vault_document_quarantined',
      patientId: rows.first['patient_id'] as String? ?? '',
      reason: reason.trim(),
      context: {'document_id': id},
    );
  }

  // ---- Care plans and disease programmes ---------------------------------
  //
  // A plan is actionable: goals and interventions have their own status and
  // named actor. Status changes append history rows; nothing is overwritten.
  static const Map<String, List<String>> carePlanTransitions = {
    'active': ['completed', 'cancelled'],
    'completed': [],
    'cancelled': [],
  };
  static const Set<String> careGoalTransitions = {
    'active', 'achieved', 'discontinued',
  };
  static const Set<String> careInterventionTransitions = {
    'planned', 'in_progress', 'done', 'cancelled', 'deferred',
  };
  static const Set<String> programmeStatuses = {
    'active', 'completed', 'exited',
  };

  Future<CarePlan> createCarePlan({
    required String patientId,
    required String title,
    String programmeId = 'general',
    String description = '',
    String ownerId = 'u-doc-a',
    String createdBy = 'u-doc-a',
    String? encounterId,
    String? startedOn,
    String? targetReviewDate,
    String? nextReviewDate,
  }) async {
    if ((await patient(patientId)) == null) {
      throw StateError('Patient $patientId does not exist');
    }
    if (title.trim().isEmpty) throw StateError('A care plan needs a title');
    if (programmeId.trim().isEmpty) {
      throw StateError('A care plan needs a programme');
    }
    final started = startedOn ?? _now();
    if (DateTime.tryParse(started) == null) {
      throw StateError('A care plan needs a valid start date');
    }
    for (final value in [targetReviewDate, nextReviewDate]) {
      if (value != null && DateTime.tryParse(value) == null) {
        throw StateError('Care plan review dates must be valid');
      }
    }
    final db = await _database;
    final now = _now();
    final id = 'cp-${DateTime.now().microsecondsSinceEpoch}';
    await db.insert('care_plans', {
      'id': id,
      'org_id': 'org-1',
      'patient_id': patientId,
      'encounter_id': encounterId,
      'programme_id': programmeId.trim(),
      'title': title.trim(),
      'description': description.trim(),
      'status': 'active',
      'owner_id': ownerId,
      'started_on': started,
      'target_review_date': targetReviewDate,
      'next_review_date': nextReviewDate ?? targetReviewDate,
      'created_by': createdBy,
      'version': 1,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    await logClinicalAction(
      actor: createdBy,
      action: 'care_plan_created',
      patientId: patientId,
      reason: 'Care plan started',
      context: {
        'care_plan_id': id,
        'programme_id': programmeId.trim(),
      },
    );
    return (await db.query('care_plans', where: 'id = ?', whereArgs: [id], limit: 1))
        .map(CarePlan.fromMap)
        .first;
  }

  Future<List<CarePlan>> carePlansFor(
    String patientId, {
    String? programmeId,
    bool activeOnly = false,
  }) async {
    final db = await _database;
    final where = <String>['patient_id = ?'];
    final args = <Object?>[patientId];
    if (programmeId != null) {
      where.add('programme_id = ?');
      args.add(programmeId);
    }
    if (activeOnly) where.add("status = 'active'");
    final rows = await db.query(
      'care_plans',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: "CASE status WHEN 'active' THEN 0 ELSE 1 END, next_review_date ASC, started_on DESC",
    );
    return rows.map(CarePlan.fromMap).toList();
  }

  /// Cross-patient worklist used by the care-programme screen. This is a
  /// read-only view; patient-scoped writes still go through the methods below.
  Future<List<CarePlan>> allCarePlans({
    String? programmeId,
    bool activeOnly = false,
    bool reviewDueOnly = false,
  }) async {
    final db = await _database;
    final where = <String>[];
    final args = <Object?>[];
    if (programmeId != null) {
      where.add('programme_id = ?');
      args.add(programmeId);
    }
    if (activeOnly) where.add("status = 'active'");
    final rows = await db.query(
      'care_plans',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: where.isEmpty ? null : args,
      orderBy: "CASE status WHEN 'active' THEN 0 ELSE 1 END, next_review_date ASC, started_on DESC",
    );
    var plans = rows.map(CarePlan.fromMap).toList();
    if (reviewDueOnly) plans = plans.where((p) => p.isReviewDue).toList();
    return plans;
  }

  Future<CarePlan?> carePlan(String id) async {
    final db = await _database;
    final rows = await db.query('care_plans', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return CarePlan.fromMap(rows.first);
  }

  Future<List<CarePlanGoal>> carePlanGoals(String planId) async {
    final db = await _database;
    final rows = await db.query(
      'care_plan_goals',
      where: 'care_plan_id = ?',
      whereArgs: [planId],
      orderBy: "CASE status WHEN 'active' THEN 0 ELSE 1 END, sequence ASC",
    );
    return rows.map(CarePlanGoal.fromMap).toList();
  }

  Future<List<CarePlanIntervention>> carePlanInterventions(String planId) async {
    final db = await _database;
    final rows = await db.query(
      'care_plan_interventions',
      where: 'care_plan_id = ?',
      whereArgs: [planId],
      orderBy: "CASE status WHEN 'done' THEN 2 WHEN 'cancelled' THEN 2 ELSE 0 END, due_date ASC, sequence ASC",
    );
    return rows.map(CarePlanIntervention.fromMap).toList();
  }

  Future<List<CarePlanStatusEvent>> carePlanHistory(String planId) async {
    final db = await _database;
    final rows = await db.query(
      'care_plan_status_history',
      where: 'care_plan_id = ?',
      whereArgs: [planId],
      orderBy: 'changed_at DESC',
    );
    return rows.map(CarePlanStatusEvent.fromMap).toList();
  }

  Future<CarePlanGoal> addCarePlanGoal({
    required String planId,
    required String description,
    String measure = '',
    String baseline = '',
    String targetValue = '',
    String unit = '',
    String? targetDate,
    int sequence = 0,
    String actor = 'u-doc-a',
  }) async {
    final plan = await carePlan(planId);
    if (plan == null) throw StateError('Care plan not found');
    if (!plan.isActive) throw StateError('Goals cannot be added to a closed care plan');
    if (description.trim().isEmpty) throw StateError('A goal needs a description');
    if (targetDate != null && DateTime.tryParse(targetDate) == null) {
      throw StateError('A goal target date must be valid');
    }
    final db = await _database;
    final now = _now();
    final id = 'cg-${DateTime.now().microsecondsSinceEpoch}';
    await db.insert('care_plan_goals', {
      'id': id,
      'org_id': 'org-1',
      'care_plan_id': planId,
      'patient_id': plan.patientId,
      'description': description.trim(),
      'measure': measure.trim(),
      'baseline': baseline.trim(),
      'target_value': targetValue.trim(),
      'unit': unit.trim(),
      'target_date': targetDate,
      'status': 'active',
      'sequence': sequence,
      'version': 1,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    await logClinicalAction(
      actor: actor,
      action: 'care_plan_goal_added',
      patientId: plan.patientId,
      reason: 'Goal added: ${description.trim()}',
      context: {'care_plan_id': planId, 'goal_id': id},
    );
    return (await db.query('care_plan_goals', where: 'id = ?', whereArgs: [id], limit: 1))
        .map(CarePlanGoal.fromMap)
        .first;
  }

  Future<void> setCarePlanGoalStatus(
    String id,
    String status, {
    String actor = 'u-doc-a',
  }) async {
    if (!careGoalTransitions.contains(status)) {
      throw StateError('Unsupported care goal status');
    }
    final db = await _database;
    final rows = await db.query('care_plan_goals', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return;
    final row = rows.first;
    if (row['status'] == status) return;
    if (row['status'] != 'active') {
      throw StateError('A closed care goal cannot be reopened; add a new goal');
    }
    await db.update('care_plan_goals', {
      'status': status,
      'updated_at': _now(),
      'version': ((row['version'] as int?) ?? 1) + 1,
    }, where: 'id = ?', whereArgs: [id]);
    await logClinicalAction(
      actor: actor,
      action: 'care_plan_goal_status',
      patientId: row['patient_id'] as String,
      reason: 'Goal moved to $status',
      context: {
        'care_plan_id': row['care_plan_id'],
        'goal_id': id,
        'to': status,
      },
    );
  }

  Future<CarePlanIntervention> addCarePlanIntervention({
    required String planId,
    required String description,
    String? goalId,
    String type = 'task',
    String frequency = '',
    String? dueDate,
    String assignedTo = '',
    int sequence = 0,
    String actor = 'u-doc-a',
  }) async {
    final plan = await carePlan(planId);
    if (plan == null) throw StateError('Care plan not found');
    if (!plan.isActive) throw StateError('Actions cannot be added to a closed care plan');
    if (description.trim().isEmpty) throw StateError('An intervention needs a description');
    if (dueDate != null && DateTime.tryParse(dueDate) == null) {
      throw StateError('An intervention due date must be valid');
    }
    if (goalId != null) {
      final goals = await carePlanGoals(planId);
      if (!goals.any((g) => g.id == goalId)) {
        throw StateError('The goal does not belong to this care plan');
      }
    }
    final db = await _database;
    final now = _now();
    final id = 'ci-${DateTime.now().microsecondsSinceEpoch}';
    await db.insert('care_plan_interventions', {
      'id': id,
      'org_id': 'org-1',
      'care_plan_id': planId,
      'goal_id': goalId,
      'patient_id': plan.patientId,
      'description': description.trim(),
      'type': type.trim().isEmpty ? 'task' : type.trim(),
      'frequency': frequency.trim(),
      'due_date': dueDate,
      'assigned_to': assignedTo.trim(),
      'status': 'planned',
      'sequence': sequence,
      'version': 1,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    await logClinicalAction(
      actor: actor,
      action: 'care_plan_intervention_added',
      patientId: plan.patientId,
      reason: 'Intervention added: ${description.trim()}',
      context: {'care_plan_id': planId, 'intervention_id': id, 'goal_id': goalId},
    );
    return (await db.query('care_plan_interventions', where: 'id = ?', whereArgs: [id], limit: 1))
        .map(CarePlanIntervention.fromMap)
        .first;
  }

  Future<void> setCarePlanInterventionStatus(
    String id,
    String status, {
    String completedBy = '',
    String actor = 'u-doc-a',
  }) async {
    if (!careInterventionTransitions.contains(status)) {
      throw StateError('Unsupported intervention status');
    }
    final db = await _database;
    final rows = await db.query(
      'care_plan_interventions', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) return;
    final row = rows.first;
    if (row['status'] == status) return;
    if (row['status'] == 'done' || row['status'] == 'cancelled') {
      throw StateError('A completed intervention cannot be reopened');
    }
    final now = _now();
    final changes = <String, Object?>{
      'status': status,
      'updated_at': now,
      'version': ((row['version'] as int?) ?? 1) + 1,
    };
    if (status == 'done' || status == 'cancelled') {
      changes['completed_at'] = now;
      changes['completed_by'] = completedBy;
    }
    await db.update('care_plan_interventions', changes,
        where: 'id = ?', whereArgs: [id]);
    await logClinicalAction(
      actor: actor,
      action: 'care_plan_intervention_status',
      patientId: row['patient_id'] as String,
      reason: 'Intervention moved to $status',
      context: {
        'care_plan_id': row['care_plan_id'],
        'intervention_id': id,
        'to': status,
      },
    );
  }

  Future<void> updateCarePlanStatus(
    String id, {
    required String status,
    required String reason,
    required String actor,
  }) async {
    if (reason.trim().isEmpty) throw StateError('A status change needs a reason');
    if (actor.trim().isEmpty) throw StateError('A status change needs a named actor');
    final db = await _database;
    final rows = await db.query('care_plans', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return;
    final row = rows.first;
    final current = row['status'] as String;
    if (!(carePlanTransitions[current] ?? const <String>[]).contains(status)) {
      throw StateError('Cannot move care plan from $current to $status');
    }
    final now = _now();
    await db.transaction((txn) async {
      final latest = await txn.query(
        'care_plans', where: 'id = ? and version = ?',
        whereArgs: [id, row['version']], limit: 1,
      );
      if (latest.isEmpty) {
        throw StateError('The care plan changed on another workstation; reload before retrying');
      }
      await txn.insert('care_plan_status_history', {
        'id': 'ch-${DateTime.now().microsecondsSinceEpoch}',
        'org_id': 'org-1',
        'care_plan_id': id,
        'patient_id': row['patient_id'] as String,
        'from_status': current,
        'to_status': status,
        'reason': reason.trim(),
        'changed_by': actor.trim(),
        'changed_at': now,
        'version': 1,
        'created_at': now,
        'updated_at': now,
        'origin_node': 'WS-04',
      });
      await txn.update('care_plans', {
        'status': status,
        'closed_at': now,
        'closed_reason': reason.trim(),
        'updated_at': now,
        'version': ((row['version'] as int?) ?? 1) + 1,
      }, where: 'id = ? and version = ?', whereArgs: [id, row['version']]);
    });
    await logClinicalAction(
      actor: actor.trim(),
      action: 'care_plan_status',
      patientId: row['patient_id'] as String,
      reason: reason.trim(),
      context: {'care_plan_id': id, 'from': current, 'to': status},
    );
  }

  Future<void> recordCarePlanReview(
    String id, {
    required String reviewer,
    required String outcome,
    String? nextReviewAt,
    String notes = '',
  }) async {
    final plan = await carePlan(id);
    if (plan == null) throw StateError('Care plan not found');
    if (!plan.isActive) throw StateError('A closed care plan cannot be reviewed');
    if (outcome.trim().isEmpty) throw StateError('A review needs an outcome');
    if (nextReviewAt != null && DateTime.tryParse(nextReviewAt) == null) {
      throw StateError('The next review date must be valid');
    }
    final db = await _database;
    final now = _now();
    await db.transaction((txn) async {
      await txn.insert('care_plan_status_history', {
        'id': 'ch-${DateTime.now().microsecondsSinceEpoch}',
        'org_id': 'org-1',
        'care_plan_id': id,
        'patient_id': plan.patientId,
        'from_status': plan.status,
        'to_status': 'reviewed',
        'reason': '${outcome.trim()}${notes.trim().isEmpty ? '' : ' · ${notes.trim()}'}',
        'changed_by': reviewer,
        'changed_at': now,
        'version': 1,
        'created_at': now,
        'updated_at': now,
        'origin_node': 'WS-04',
      });
      await txn.update('care_plans', {
        'next_review_date': nextReviewAt,
        'updated_at': now,
        'version': planStatusVersion(await txn.query(
          'care_plans', where: 'id = ?', whereArgs: [id], limit: 1,
        )),
      }, where: 'id = ?', whereArgs: [id]);
    });
    await logClinicalAction(
      actor: reviewer,
      action: 'care_plan_reviewed',
      patientId: plan.patientId,
      reason: outcome.trim(),
      context: {'care_plan_id': id, 'next_review_at': nextReviewAt},
    );
  }

  int planStatusVersion(List<Map<String, dynamic>> rows) =>
      ((rows.isEmpty ? 1 : rows.first['version'] as int?) ?? 1) + 1;

  Future<ProgrammeEnrolment> enrolInProgramme({
    required String patientId,
    required String programmeId,
    String stage = 'enrolled',
    String riskTier = 'routine',
    String? nextDueAt,
    String enrolledBy = 'u-doc-a',
    String notes = '',
  }) async {
    if ((await patient(patientId)) == null) {
      throw StateError('Patient $patientId does not exist');
    }
    if (programmeId.trim().isEmpty) {
      throw StateError('A programme is required');
    }
    if (nextDueAt != null && DateTime.tryParse(nextDueAt) == null) {
      throw StateError('The next due date must be valid');
    }
    final db = await _database;
    final existing = await db.query(
      'programme_enrolments',
      where: 'patient_id = ? and programme_id = ?',
      whereArgs: [patientId, programmeId.trim()],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      throw StateError('This patient is already enrolled in that programme');
    }
    final catalogue = DiseaseProgrammeCatalog.byId(programmeId.trim());
    final due = nextDueAt ??
        DateTime.now()
            .add(Duration(days: catalogue.defaultReviewDays))
            .toIso8601String();
    final now = _now();
    final id = 'pe-${DateTime.now().microsecondsSinceEpoch}';
    await db.insert('programme_enrolments', {
      'id': id,
      'org_id': 'org-1',
      'patient_id': patientId,
      'programme_id': programmeId.trim(),
      'status': 'active',
      'stage': stage.trim().isEmpty ? 'enrolled' : stage.trim(),
      'risk_tier': riskTier.trim().isEmpty ? 'routine' : riskTier.trim(),
      'enrolled_at': now,
      'next_due_at': due,
      'enrolled_by': enrolledBy,
      'notes': notes.trim(),
      'version': 1,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    await logClinicalAction(
      actor: enrolledBy,
      action: 'programme_enrolment',
      patientId: patientId,
      reason: 'Enrolled in ${catalogue.name}',
      context: {'programme_id': programmeId.trim(), 'enrolment_id': id},
    );
    return (await db.query(
      'programme_enrolments', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(ProgrammeEnrolment.fromMap).first;
  }

  Future<List<ProgrammeEnrolment>> programmeEnrolments({
    String? programmeId,
    bool activeOnly = false,
  }) async {
    final db = await _database;
    final where = <String>[];
    final args = <Object?>[];
    if (programmeId != null) {
      where.add('programme_id = ?');
      args.add(programmeId);
    }
    if (activeOnly) where.add("status = 'active'");
    final rows = await db.query(
      'programme_enrolments',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: where.isEmpty ? null : args,
      orderBy: "CASE status WHEN 'active' THEN 0 ELSE 1 END, next_due_at ASC, enrolled_at DESC",
    );
    return rows.map(ProgrammeEnrolment.fromMap).toList();
  }

  Future<void> updateProgrammeEnrolment(
    String id, {
    String? stage,
    String? status,
    String? nextDueAt,
    String note = '',
    required String actor,
  }) async {
    if (status != null && !programmeStatuses.contains(status)) {
      throw StateError('Unsupported programme status');
    }
    if (nextDueAt != null && DateTime.tryParse(nextDueAt) == null) {
      throw StateError('The next due date must be valid');
    }
    if ((status == 'exited' || status == 'completed') && note.trim().isEmpty) {
      throw StateError('Ending a programme enrolment needs a reason');
    }
    final db = await _database;
    final rows = await db.query(
      'programme_enrolments', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) return;
    final row = rows.first;
    if (row['status'] != 'active' && status != null) {
      throw StateError('A closed programme enrolment cannot be reopened');
    }
    final now = _now();
    final changes = <String, Object?>{
      'updated_at': now,
      'version': ((row['version'] as int?) ?? 1) + 1,
    };
    if (stage != null) changes['stage'] = stage.trim();
    if (nextDueAt != null) changes['next_due_at'] = nextDueAt;
    if (status != null) {
      changes['status'] = status;
      if (status != 'active') {
        changes['exited_at'] = now;
        changes['exit_reason'] = note.trim();
      }
    }
    await db.update('programme_enrolments', changes, where: 'id = ?', whereArgs: [id]);
    await logClinicalAction(
      actor: actor,
      action: 'programme_enrolment_updated',
      patientId: row['patient_id'] as String,
      reason: note.trim().isEmpty ? 'Programme follow-up updated' : note.trim(),
      context: {
        'enrolment_id': id,
        'programme_id': row['programme_id'],
        'status': status ?? row['status'],
      },
    );
  }

  // ---- Structured CPOE ---------------------------------------------------
  //
  // Medication orders move only through documented transitions. Each change
  // appends an order event and mirrors to the durable audit chain. Prescribing
  // is checked against the bounded offline interaction catalogue; checking is
  // advisory and never silently blocks a clinician.

  static const Map<String, List<String>> medicationOrderTransitions = {
    'pending': ['verified', 'cancelled'],
    'verified': ['active', 'cancelled', 'discontinued'],
    'active': ['completed', 'discontinued'],
    'completed': [],
    'discontinued': [],
    'cancelled': [],
  };

  Future<MedicationOrder> createMedicationOrder({
    required String patientId,
    required String drugName,
    required String dose,
    required String route,
    String strength = '',
    String frequency = '',
    int durationDays = 0,
    int quantity = 0,
    int refills = 0,
    String indication = '',
    String priority = 'routine',
    String departmentRoute = 'pharmacy',
    String? encounterId,
    String? orderSetId,
    String? formularyId,
    String notes = '',
    required String actor,
  }) async {
    if ((await patient(patientId)) == null) {
      throw StateError('Patient $patientId does not exist');
    }
    if (drugName.trim().isEmpty || dose.trim().isEmpty || route.trim().isEmpty) {
      throw StateError('A medication order needs a drug, dose and route');
    }
    if (formularyId != null) {
      final f = await formularyItem(formularyId);
      if (f == null) throw StateError('Formulary item $formularyId does not exist');
    }
    final db = await _database;
    final now = _now();
    final id = const Uuid().v4();
    await db.transaction((txn) async {
      await txn.insert('medication_orders', {
        'id': id, 'org_id': 'org-1', 'patient_id': patientId,
        'encounter_id': encounterId, 'order_set_id': orderSetId,
        'formulary_id': formularyId,
        'drug_name': drugName.trim(), 'strength': strength.trim(),
        'dose': dose.trim(), 'route': route.trim(),
        'frequency': frequency.trim(), 'duration_days': durationDays,
        'quantity': quantity, 'refills': refills,
        'indication': indication.trim(),
        'priority': priority.trim().isEmpty ? 'routine' : priority.trim(),
        'status': 'pending',
        'department_route': departmentRoute.trim().isEmpty
            ? 'pharmacy' : departmentRoute.trim(),
        'ordered_by': actor, 'ordered_at': now, 'notes': notes.trim(),
        'version': 1, 'created_at': now, 'updated_at': now,
        'origin_node': 'WS-04',
      });
      await txn.insert('medication_order_events', {
        'id': const Uuid().v4(), 'org_id': 'org-1', 'order_id': id,
        'patient_id': patientId, 'from_status': '', 'to_status': 'pending',
        'actor': actor, 'reason': 'Medication order placed',
        'context': jsonEncode({'drug': drugName.trim()}),
        'occurred_at': now, 'version': 1, 'created_at': now,
        'updated_at': now, 'origin_node': 'WS-04',
      });
    });
    await logClinicalAction(
      actor: actor, action: 'medication_order_placed', patientId: patientId,
      reason: 'Ordered ${drugName.trim()} ${dose.trim()} ${route.trim()}',
      context: {'order_id': id, 'formulary_id': formularyId},
    );
    return (await db.query(
      'medication_orders', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(MedicationOrder.fromMap).first;
  }

  Future<MedicationOrder?> medicationOrder(String id) async {
    final rows = await dbQuery('medication_orders', 'id = ?', [id]);
    return rows.isEmpty ? null : MedicationOrder.fromMap(rows.first);
  }

  Future<List<MedicationOrder>> medicationOrdersFor(String patientId) async {
    final db = await _database;
    final rows = await db.query(
      'medication_orders', where: 'patient_id = ?', whereArgs: [patientId],
      orderBy: "CASE status WHEN 'active' THEN 0 WHEN 'pending' THEN 1 WHEN 'verified' THEN 1 ELSE 2 END, ordered_at DESC",
    );
    return rows.map(MedicationOrder.fromMap).toList();
  }

  Future<List<MedicationOrderView>> medicationOrderViews({String? patientId}) async {
    final db = await _database;
    final rows = await db.query(
      'medication_orders',
      where: patientId == null ? null : 'patient_id = ?',
      whereArgs: patientId == null ? null : [patientId],
      orderBy: "CASE status WHEN 'active' THEN 0 WHEN 'pending' THEN 1 WHEN 'verified' THEN 1 ELSE 2 END, ordered_at DESC",
    );
    final patientRows = await patients();
    return rows.map((row) {
      final o = MedicationOrder.fromMap(row);
      final p = patientRows.where((e) => e.id == o.patientId).toList();
      return MedicationOrderView(
        order: o,
        patientName: p.isEmpty ? 'Unknown patient' : p.first.fullName,
        mrn: p.isEmpty ? '' : p.first.mrn,
      );
    }).toList();
  }

  Future<List<MedicationOrderEvent>> medicationOrderEvents(String orderId) async {
    final db = await _database;
    final rows = await db.query(
      'medication_order_events', where: 'order_id = ?', whereArgs: [orderId],
      orderBy: 'occurred_at DESC, rowid DESC',
    );
    return rows.map(MedicationOrderEvent.fromMap).toList();
  }

  Future<void> _transitionMedicationOrder(
    String id, {
    required String to,
    required String actor,
    required String reason,
    Map<String, Object?> changes = const {},
    Map<String, Object?> context = const {},
    required String auditAction,
  }) async {
    final db = await _database;
    final rows = await db.query(
      'medication_orders', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) throw StateError('Medication order not found');
    final row = rows.first;
    final from = row['status'] as String;
    if (!(medicationOrderTransitions[from] ?? const <String>[]).contains(to)) {
      throw StateError('Cannot move medication order from $from to $to');
    }
    if (reason.trim().isEmpty) {
      throw StateError('A medication order transition needs a reason');
    }
    final now = _now();
    await db.transaction((txn) async {
      final latest = await txn.query(
        'medication_orders', where: 'id = ? and version = ?',
        whereArgs: [id, row['version']], limit: 1,
      );
      if (latest.isEmpty) {
        throw StateError('Order changed on another workstation; reload before retrying');
      }
      await txn.insert('medication_order_events', {
        'id': const Uuid().v4(), 'org_id': 'org-1', 'order_id': id,
        'patient_id': row['patient_id'] as String,
        'from_status': from, 'to_status': to, 'actor': actor,
        'reason': reason.trim(), 'context': jsonEncode(context),
        'occurred_at': now, 'version': 1, 'created_at': now,
        'updated_at': now, 'origin_node': 'WS-04',
      });
      await txn.update('medication_orders', {
        ...changes, 'status': to, 'updated_at': now,
        'version': ((row['version'] as int?) ?? 1) + 1,
      }, where: 'id = ? and version = ?', whereArgs: [id, row['version']]);
    });
    await logClinicalAction(
      actor: actor, action: auditAction,
      patientId: row['patient_id'] as String, reason: reason.trim(),
      context: {'order_id': id, 'from': from, 'to': to, ...context},
    );
  }

  Future<void> verifyMedicationOrder(
    String id, {
    required String actor,
    String note = '',
  }) async {
    await _transitionMedicationOrder(
      id, to: 'verified', actor: actor,
      reason: note.trim().isEmpty ? 'Order verified by $actor' : note.trim(),
      changes: {'verified_by': actor, 'verified_at': _now()},
      auditAction: 'medication_order_verified',
    );
  }

  Future<void> activateMedicationOrder(
    String id, {
    required String actor,
    String note = '',
  }) async {
    await _transitionMedicationOrder(
      id, to: 'active', actor: actor,
      reason: note.trim().isEmpty ? 'Order activated — sent to department' : note.trim(),
      auditAction: 'medication_order_activated',
    );
  }

  Future<void> completeMedicationOrder(
    String id, {
    required String actor,
    String note = '',
  }) async {
    await _transitionMedicationOrder(
      id, to: 'completed', actor: actor,
      reason: note.trim().isEmpty ? 'Order course completed' : note.trim(),
      auditAction: 'medication_order_completed',
    );
  }

  Future<void> discontinueMedicationOrder(
    String id, {
    required String reason,
    required String actor,
  }) async {
    if (reason.trim().isEmpty) {
      throw StateError('A discontinued order needs a reason');
    }
    await _transitionMedicationOrder(
      id, to: 'discontinued', actor: actor, reason: reason.trim(),
      changes: {'discontinued_at': _now(), 'discontinue_reason': reason.trim()},
      auditAction: 'medication_order_discontinued',
    );
  }

  Future<void> cancelMedicationOrder(
    String id, {
    required String reason,
    required String actor,
  }) async {
    if (reason.trim().isEmpty) {
      throw StateError('A cancelled order needs a reason');
    }
    await _transitionMedicationOrder(
      id, to: 'cancelled', actor: actor, reason: reason.trim(),
      changes: {'discontinued_at': _now(), 'discontinue_reason': reason.trim()},
      auditAction: 'medication_order_cancelled',
    );
  }

  Future<OrderSet> createOrderSet({
    required String code,
    required String name,
    String category = 'general',
    required String actor,
  }) async {
    if (code.trim().isEmpty || name.trim().isEmpty) {
      throw StateError('An order set needs a code and name');
    }
    final db = await _database;
    final existing = await db.query(
      'order_sets', where: 'org_id = ? and code = ?',
      whereArgs: ['org-1', code.trim()], limit: 1,
    );
    if (existing.isNotEmpty) throw StateError('Order set code ${code.trim()} already exists');
    final id = const Uuid().v4();
    final now = _now();
    await db.insert('order_sets', {
      'id': id, 'org_id': 'org-1', 'code': code.trim(), 'name': name.trim(),
      'category': category.trim().isEmpty ? 'general' : category.trim(),
      'created_by': actor, 'status': 'active', 'version': 1,
      'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
    });
    await logClinicalAction(
      actor: actor, action: 'order_set_created', patientId: '',
      reason: 'Order set created: ${name.trim()}',
      context: {'order_set_id': id},
    );
    return (await db.query(
      'order_sets', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(OrderSet.fromMap).first;
  }

  Future<OrderSetItem> addOrderSetItem({
    required String orderSetId,
    required String drugName,
    required String dose,
    required String route,
    String strength = '',
    String frequency = '',
    int durationDays = 0,
    int? sequence,
  }) async {
    final set = await dbQuery('order_sets', 'id = ?', [orderSetId]);
    if (set.isEmpty) throw StateError('Order set $orderSetId does not exist');
    if (drugName.trim().isEmpty || dose.trim().isEmpty || route.trim().isEmpty) {
      throw StateError('An order set item needs a drug, dose and route');
    }
    final db = await _database;
    final seq = sequence ?? (await db.query(
      'order_set_items', where: 'order_set_id = ?', whereArgs: [orderSetId],
    )).length;
    final id = const Uuid().v4();
    final now = _now();
    await db.insert('order_set_items', {
      'id': id, 'org_id': 'org-1', 'order_set_id': orderSetId,
      'drug_name': drugName.trim(), 'strength': strength.trim(),
      'dose': dose.trim(), 'route': route.trim(),
      'frequency': frequency.trim(), 'duration_days': durationDays,
      'sequence': seq, 'version': 1, 'created_at': now,
      'updated_at': now, 'origin_node': 'WS-04',
    });
    return (await db.query(
      'order_set_items', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(OrderSetItem.fromMap).first;
  }

  Future<List<OrderSet>> orderSets({bool activeOnly = false}) async {
    final db = await _database;
    final rows = await db.query(
      'order_sets', where: activeOnly ? "status = 'active'" : null,
      orderBy: 'name COLLATE NOCASE',
    );
    return rows.map(OrderSet.fromMap).toList();
  }

  Future<List<OrderSetItem>> orderSetItems(String orderSetId) async {
    final db = await _database;
    final rows = await db.query(
      'order_set_items', where: 'order_set_id = ?', whereArgs: [orderSetId],
      orderBy: 'sequence, drug_name',
    );
    return rows.map(OrderSetItem.fromMap).toList();
  }

  Future<InteractionRule> addInteractionRule({
    required String drugA,
    required String drugB,
    String severity = 'moderate',
    String description = '',
    String recommendation = '',
  }) async {
    if (drugA.trim().isEmpty || drugB.trim().isEmpty) {
      throw StateError('An interaction rule needs two drugs');
    }
    final db = await _database;
    final id = const Uuid().v4();
    final now = _now();
    await db.insert('interaction_rules', {
      'id': id, 'org_id': 'org-1',
      'drug_a': drugA.trim().toLowerCase(),
      'drug_b': drugB.trim().toLowerCase(),
      'severity': severity.trim().isEmpty ? 'moderate' : severity.trim(),
      'description': description.trim(), 'recommendation': recommendation.trim(),
      'version': 1, 'created_at': now, 'updated_at': now,
      'origin_node': 'WS-04',
    });
    return (await db.query(
      'interaction_rules', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(InteractionRule.fromMap).first;
  }

  /// Advisory, bounded offline interaction check. Never throws and never
  /// blocks a clinical order — it returns guidance for the prescriber.
  Future<List<InteractionRule>> checkInteractions(List<String> drugNames) async {
    if (drugNames.length < 2) return const [];
    final db = await _database;
    final normalized = drugNames.map((d) => d.trim().toLowerCase()).toList();
    final hits = <InteractionRule>[];
    for (var i = 0; i < normalized.length; i++) {
      for (var j = i + 1; j < normalized.length; j++) {
        final rows = await db.query(
          'interaction_rules',
          where: "(drug_a = ? AND drug_b = ?) OR (drug_a = ? AND drug_b = ?)",
          whereArgs: [normalized[i], normalized[j], normalized[j], normalized[i]],
        );
        hits.addAll(rows.map(InteractionRule.fromMap));
      }
    }
    return hits;
  }

  Future<List<InteractionRule>> interactionRules() async {
    final db = await _database;
    final rows = await db.query('interaction_rules', orderBy: 'severity, drug_a');
    return rows.map(InteractionRule.fromMap).toList();
  }

  // ---- Nursing depth --------------------------------------------------------
  //
  // Refused/withheld doses, IV therapy, signed nursing notes, shift handover,
  // risk assessments and fluid balance. Everything is attributed and mirrored to
  // the durable audit chain. A refused dose is never deleted or rewritten.

  Future<Map<String, dynamic>> _requirePatientRow(String patientId) async {
    final db = await _database;
    final rows = await db.query(
      'patients', where: 'id = ?', whereArgs: [patientId], limit: 1,
    );
    if (rows.isEmpty) throw StateError('Patient $patientId does not exist');
    return rows.first;
  }

  static const Map<String, List<double>> _riskBands = {
    'falls': [16.0, 26.0],
    'pressure': [5.0, 11.0],
    'news2': [3.0, 5.0],
    'vte': [3.0, 6.0],
    'nutrition': [4.0, 7.0],
    'ewscore': [3.0, 5.0],
  };

  /// Compute a risk band from a raw score. Unknown instruments are treated as
  /// low band unless the score is high, so a new assessment type never throws.
  static String riskCategory(String type, int score) {
    final bands = _riskBands[type];
    if (bands == null) return score >= 7 ? 'high' : score >= 4 ? 'moderate' : 'low';
    if (score >= bands[1]) return 'high';
    if (score >= bands[0]) return 'moderate';
    return 'low';
  }

  Future<NursingDoseEvent> recordDoseEvent({
    required String patientId,
    required String drugName,
    required String action,
    required String reason,
    String? administrationId,
    String witness = '',
    required String actor,
  }) async {
    await _requirePatientRow(patientId);
    const allowed = {'withheld', 'refused', 'self_administered'};
    if (!allowed.contains(action)) {
      throw StateError('Unknown dose event action $action');
    }
    if (drugName.trim().isEmpty) throw StateError('A drug name is required');
    if (reason.trim().isEmpty) throw StateError('A reason is required');
    final db = await _database;
    final id = const Uuid().v4();
    final now = _now();
    await db.insert('nursing_dose_events', {
      'id': id, 'org_id': 'org-1', 'patient_id': patientId,
      'administration_id': administrationId, 'drug_name': drugName.trim(),
      'action': action, 'reason': reason.trim(), 'witness': witness.trim(),
      'actor': actor, 'occurred_at': now, 'version': 1,
      'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
    });
    await logClinicalAction(
      actor: actor, action: 'dose_$action', patientId: patientId,
      reason: reason.trim(),
      context: {'dose_event_id': id, 'drug': drugName.trim(),
        'administration_id': administrationId},
    );
    return (await db.query(
      'nursing_dose_events', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(NursingDoseEvent.fromMap).first;
  }

  Future<List<NursingDoseEvent>> doseEvents(String patientId) async {
    final db = await _database;
    final rows = await db.query(
      'nursing_dose_events', where: 'patient_id = ?', whereArgs: [patientId],
      orderBy: 'occurred_at DESC, rowid DESC',
    );
    return rows.map(NursingDoseEvent.fromMap).toList();
  }

  Future<IvRecord> startIv({
    required String patientId,
    required String solution,
    double rateMlPerHour = 0,
    String additive = '',
    String site = '',
    String notes = '',
    required String actor,
  }) async {
    await _requirePatientRow(patientId);
    if (solution.trim().isEmpty) throw StateError('A solution is required');
    if (rateMlPerHour < 0) throw StateError('Rate cannot be negative');
    final db = await _database;
    final id = const Uuid().v4();
    final now = _now();
    await db.insert('iv_records', {
      'id': id, 'org_id': 'org-1', 'patient_id': patientId,
      'solution': solution.trim(), 'additive': additive.trim(),
      'rate_ml_per_hour': rateMlPerHour, 'site': site.trim(),
      'started_at': now, 'status': 'running', 'started_by': actor,
      'notes': notes.trim(), 'version': 1,
      'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
    });
    await logClinicalAction(
      actor: actor, action: 'iv_started', patientId: patientId,
      reason: 'Started IV ${solution.trim()} at $rateMlPerHour ml/h',
      context: {'iv_id': id},
    );
    return (await db.query(
      'iv_records', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(IvRecord.fromMap).first;
  }

  Future<void> stopIv(
    String ivId, {
    required String reason,
    required String actor,
  }) async {
    if (reason.trim().isEmpty) throw StateError('A stop reason is required');
    final db = await _database;
    final rows = await db.query(
      'iv_records', where: 'id = ?', whereArgs: [ivId], limit: 1,
    );
    if (rows.isEmpty) throw StateError('IV record $ivId does not exist');
    final iv = IvRecord.fromMap(rows.first);
    if (!iv.isRunning) throw StateError('The IV is already stopped');
    final now = _now();
    await db.update('iv_records', {
      'status': 'stopped', 'stopped_at': now, 'stopped_by': actor,
      'stop_reason': reason.trim(), 'updated_at': now,
      'version': ((rows.first['version'] as int?) ?? 1) + 1,
    }, where: 'id = ? and status = ?', whereArgs: [ivId, 'running']);
    await logClinicalAction(
      actor: actor, action: 'iv_stopped', patientId: iv.patientId,
      reason: reason.trim(), context: {'iv_id': ivId},
    );
  }

  Future<List<IvRecord>> ivRecords(String patientId, {bool runningOnly = false}) async {
    final db = await _database;
    final rows = await db.query(
      'iv_records',
      where: runningOnly
          ? 'patient_id = ? AND status = ?'
          : 'patient_id = ?',
      whereArgs: runningOnly ? [patientId, 'running'] : [patientId],
      orderBy: 'started_at DESC, rowid DESC',
    );
    return rows.map(IvRecord.fromMap).toList();
  }

  Future<NursingNote> createNursingNote({
    required String patientId,
    String noteType = 'progress',
    String assessment = '',
    String intervention = '',
    String response = '',
    required String actor,
  }) async {
    await _requirePatientRow(patientId);
    if (assessment.trim().isEmpty && intervention.trim().isEmpty) {
      throw StateError('A nursing note needs an assessment or intervention');
    }
    final db = await _database;
    final id = const Uuid().v4();
    final now = _now();
    await db.insert('nursing_notes', {
      'id': id, 'org_id': 'org-1', 'patient_id': patientId,
      'note_type': noteType, 'assessment': assessment.trim(),
      'intervention': intervention.trim(), 'response': response.trim(),
      'status': 'draft', 'authored_by': actor, 'authored_at': now,
      'version': 1, 'created_at': now, 'updated_at': now,
      'origin_node': 'WS-04',
    });
    return (await db.query(
      'nursing_notes', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(NursingNote.fromMap).first;
  }

  Future<void> updateNursingNoteDraft({
    required String id,
    String? assessment,
    String? intervention,
    String? response,
  }) async {
    final db = await _database;
    final rows = await db.query(
      'nursing_notes', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) throw StateError('Nursing note $id does not exist');
    if (rows.first['status'] != 'draft') {
      throw StateError('Only draft nursing notes can be edited');
    }
    final next = {
      'assessment': assessment?.trim() ?? rows.first['assessment'],
      'intervention': intervention?.trim() ?? rows.first['intervention'],
      'response': response?.trim() ?? rows.first['response'],
      'updated_at': _now(),
      'version': ((rows.first['version'] as int?) ?? 1) + 1,
    };
    if ((next['assessment'] as String).isEmpty &&
        (next['intervention'] as String).isEmpty) {
      throw StateError('A nursing note needs an assessment or intervention');
    }
    await db.update('nursing_notes', next,
        where: 'id = ? and status = ?', whereArgs: [id, 'draft']);
  }

  Future<void> signNursingNote(String id, {required String actor}) async {
    final db = await _database;
    final rows = await db.query(
      'nursing_notes', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) throw StateError('Nursing note $id does not exist');
    if (rows.first['status'] != 'draft') {
      throw StateError('Only draft nursing notes can be signed');
    }
    final now = _now();
    await db.update('nursing_notes', {
      'status': 'signed', 'signed_by': actor, 'signed_at': now,
      'updated_at': now, 'version': ((rows.first['version'] as int?) ?? 1) + 1,
    }, where: 'id = ? and status = ?', whereArgs: [id, 'draft']);
    await logClinicalAction(
      actor: actor, action: 'nursing_note_signed',
      patientId: rows.first['patient_id'] as String,
      reason: 'Signed nursing note', context: {'note_id': id},
    );
  }

  Future<NursingNote> amendNursingNote({
    required String id,
    required String assessment,
    required String intervention,
    required String response,
    required String reason,
    required String actor,
  }) async {
    if (reason.trim().isEmpty) throw StateError('An amendment needs a reason');
    final db = await _database;
    final rows = await db.query(
      'nursing_notes', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) throw StateError('Nursing note $id does not exist');
    if (rows.first['status'] != 'signed') {
      throw StateError('Only signed nursing notes can be amended');
    }
    final patientId = rows.first['patient_id'] as String;
    final newId = const Uuid().v4();
    final now = _now();
    await db.insert('nursing_notes', {
      'id': newId, 'org_id': 'org-1', 'patient_id': patientId,
      'note_type': rows.first['note_type'],
      'assessment': assessment.trim(), 'intervention': intervention.trim(),
      'response': response.trim(), 'status': 'signed',
      'authored_by': actor, 'authored_at': now,
      'signed_by': actor, 'signed_at': now,
      'amendment_of': id, 'amendment_reason': reason.trim(),
      'version': 1, 'created_at': now, 'updated_at': now,
      'origin_node': 'WS-04',
    });
    await logClinicalAction(
      actor: actor, action: 'nursing_note_amended', patientId: patientId,
      reason: reason.trim(),
      context: {'note_id': id, 'amendment_id': newId},
    );
    return (await db.query(
      'nursing_notes', where: 'id = ?', whereArgs: [newId], limit: 1,
    )).map(NursingNote.fromMap).first;
  }

  Future<List<NursingNote>> nursingNotes(String patientId) async {
    final db = await _database;
    final rows = await db.query(
      'nursing_notes', where: 'patient_id = ?', whereArgs: [patientId],
      orderBy: 'authored_at DESC, rowid DESC',
    );
    return rows.map(NursingNote.fromMap).toList();
  }

  Future<ShiftHandover> createShiftHandover({
    required String patientId,
    required String shift,
    required String handoverFrom,
    String handoverTo = '',
    required String summary,
    String pendingTasks = '',
    String risks = '',
    required String actor,
  }) async {
    await _requirePatientRow(patientId);
    if (shift.trim().isEmpty) throw StateError('A shift is required');
    if (summary.trim().isEmpty) throw StateError('A handover summary is required');
    final db = await _database;
    final id = const Uuid().v4();
    final now = _now();
    await db.insert('shift_handovers', {
      'id': id, 'org_id': 'org-1', 'patient_id': patientId,
      'shift': shift.trim(), 'handover_from': handoverFrom.trim(),
      'handover_to': handoverTo.trim(), 'summary': summary.trim(),
      'pending_tasks': pendingTasks.trim(), 'risks': risks.trim(),
      'status': 'open', 'created_by': actor, 'created_at': now,
      'version': 1, 'updated_at': now, 'origin_node': 'WS-04',
    });
    await logClinicalAction(
      actor: actor, action: 'shift_handover_created', patientId: patientId,
      reason: 'Created handover for ${shift.trim()}',
      context: {'handover_id': id},
    );
    return (await db.query(
      'shift_handovers', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(ShiftHandover.fromMap).first;
  }

  Future<void> acknowledgeHandover(String id, {required String actor}) async {
    final db = await _database;
    final rows = await db.query(
      'shift_handovers', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) throw StateError('Handover $id does not exist');
    if (rows.first['status'] != 'open') {
      throw StateError('The handover is already acknowledged');
    }
    final now = _now();
    await db.update('shift_handovers', {
      'status': 'acknowledged', 'acknowledged_by': actor,
      'acknowledged_at': now, 'updated_at': now,
      'version': ((rows.first['version'] as int?) ?? 1) + 1,
    }, where: 'id = ? and status = ?', whereArgs: [id, 'open']);
    await logClinicalAction(
      actor: actor, action: 'shift_handover_acknowledged',
      patientId: rows.first['patient_id'] as String,
      reason: 'Acknowledged handover', context: {'handover_id': id},
    );
  }

  Future<List<ShiftHandover>> handovers(String patientId) async {
    final db = await _database;
    final rows = await db.query(
      'shift_handovers', where: 'patient_id = ?', whereArgs: [patientId],
      orderBy: 'created_at DESC, rowid DESC',
    );
    return rows.map(ShiftHandover.fromMap).toList();
  }

  Future<RiskAssessment> recordRiskAssessment({
    required String patientId,
    required String assessmentType,
    required int score,
    String findings = '',
    String actions = '',
    String? nextReviewAt,
    required String actor,
  }) async {
    await _requirePatientRow(patientId);
    if (assessmentType.trim().isEmpty) {
      throw StateError('An assessment type is required');
    }
    if (score < 0) throw StateError('A score cannot be negative');
    if (nextReviewAt != null && DateTime.tryParse(nextReviewAt) == null) {
      throw StateError('Review date must be valid');
    }
    final type = assessmentType.trim();
    final category = riskCategory(type, score);
    final db = await _database;
    final id = const Uuid().v4();
    final now = _now();
    await db.insert('risk_assessments', {
      'id': id, 'org_id': 'org-1', 'patient_id': patientId,
      'assessment_type': type, 'score': score, 'category': category,
      'findings': findings.trim(), 'actions': actions.trim(),
      'assessed_by': actor, 'assessed_at': now,
      'next_review_at': nextReviewAt, 'version': 1,
      'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
    });
    await logClinicalAction(
      actor: actor, action: 'risk_assessed', patientId: patientId,
      reason: '$type score $score ($category)',
      context: {'risk_id': id, 'category': category},
    );
    return (await db.query(
      'risk_assessments', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(RiskAssessment.fromMap).first;
  }

  Future<List<RiskAssessment>> riskAssessments(String patientId) async {
    final db = await _database;
    final rows = await db.query(
      'risk_assessments', where: 'patient_id = ?', whereArgs: [patientId],
      orderBy: 'assessed_at DESC, rowid DESC',
    );
    return rows.map(RiskAssessment.fromMap).toList();
  }

  Future<FluidBalanceEntry> recordFluidEntry({
    required String patientId,
    int intakeMl = 0,
    int outputMl = 0,
    String fluidType = '',
    String route = 'oral',
    String note = '',
    required String actor,
  }) async {
    await _requirePatientRow(patientId);
    if (intakeMl < 0 || outputMl < 0) {
      throw StateError('Fluid volumes cannot be negative');
    }
    if (intakeMl == 0 && outputMl == 0) {
      throw StateError('A fluid entry needs an intake or output volume');
    }
    final db = await _database;
    final id = const Uuid().v4();
    final now = _now();
    await db.insert('fluid_balance', {
      'id': id, 'org_id': 'org-1', 'patient_id': patientId,
      'intake_ml': intakeMl, 'output_ml': outputMl,
      'fluid_type': fluidType.trim(),
      'route': route.trim().isEmpty ? 'oral' : route.trim(),
      'balance_note': note.trim(), 'recorded_by': actor,
      'recorded_at': now, 'version': 1, 'created_at': now,
      'updated_at': now, 'origin_node': 'WS-04',
    });
    return (await db.query(
      'fluid_balance', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(FluidBalanceEntry.fromMap).first;
  }

  Future<List<FluidBalanceEntry>> fluidEntries(String patientId) async {
    final db = await _database;
    final rows = await db.query(
      'fluid_balance', where: 'patient_id = ?', whereArgs: [patientId],
      orderBy: 'recorded_at DESC, rowid DESC',
    );
    return rows.map(FluidBalanceEntry.fromMap).toList();
  }

  /// Per-patient nursing summary for the worklist. Net fluid is derived from
  /// the entries, never stored on the patient.
  Future<List<NursingView>> nursingViews() async {
    final db = await _database;
    final people = await patients();
    final ivs = await db.query('iv_records', where: "status = 'running'");
    final hand = await db.query('shift_handovers', where: "status = 'open'");
    final risks = await db.query('risk_assessments', where: "category = 'high'");
    final fluid = await db.query('fluid_balance');
    final views = <NursingView>[];
    for (final p in people) {
      final net = fluid
          .where((e) => e['patient_id'] == p.id)
          .fold<int>(0, (sum, e) =>
              sum + ((e['intake_ml'] as int?) ?? 0) - ((e['output_ml'] as int?) ?? 0));
      views.add(NursingView(
        patient: p,
        runningIv: ivs.where((e) => e['patient_id'] == p.id).length,
        openHandovers: hand.where((e) => e['patient_id'] == p.id).length,
        netFluid: net,
        highRisks: risks.where((e) => e['patient_id'] == p.id).length,
      ));
    }
    return views;
  }

  // ---- Pharmacy formulary, FEFO stock and dispensing ----------------------
  //
  // Stock is never silently deleted. Every quantity change appends a
  // `stock_events` row with before/after values and is mirrored to the durable
  // audit chain. Dispensations and controlled-drug entries are terminal.

  Future<FormularyItem> addFormularyItem({
    required String code,
    required String name,
    String strength = '',
    String form = '',
    String unit = 'tablet',
    String route = 'oral',
    String category = 'general',
    bool controlled = false,
    required String actor,
  }) async {
    final c = code.trim();
    final n = name.trim();
    if (c.isEmpty || n.isEmpty) {
      throw StateError('A formulary item needs a code and name');
    }
    final db = await _database;
    final existing = await db.query(
      'formulary_items', where: 'org_id = ? and code = ?',
      whereArgs: ['org-1', c], limit: 1,
    );
    if (existing.isNotEmpty) {
      throw StateError('Formulary code $c already exists');
    }
    final id = const Uuid().v4();
    final now = _now();
    await db.insert('formulary_items', {
      'id': id, 'org_id': 'org-1', 'code': c, 'name': n,
      'strength': strength.trim(), 'form': form.trim(),
      'unit': unit.trim().isEmpty ? 'tablet' : unit.trim(),
      'route': route.trim().isEmpty ? 'oral' : route.trim(),
      'category': category.trim().isEmpty ? 'general' : category.trim(),
      'controlled': controlled ? 1 : 0, 'status': 'active',
      'created_by': actor, 'version': 1,
      'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
    });
    await logClinicalAction(
      actor: actor, action: 'formulary_item_added', patientId: '',
      reason: 'Formulary item added: $n ($c)',
      context: {'formulary_id': id, 'controlled': controlled},
    );
    return (await db.query(
      'formulary_items', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(FormularyItem.fromMap).first;
  }

  Future<List<FormularyItem>> formularyItems({bool activeOnly = false}) async {
    final db = await _database;
    final rows = await db.query(
      'formulary_items',
      where: activeOnly ? "status = 'active'" : null,
      orderBy: 'name COLLATE NOCASE, code',
    );
    return rows.map(FormularyItem.fromMap).toList();
  }

  Future<FormularyItem?> formularyItem(String id) async {
    final rows = await dbQuery('formulary_items', 'id = ?', [id]);
    return rows.isEmpty ? null : FormularyItem.fromMap(rows.first);
  }

  /// Durable per-year goods-received sequence, mirroring accession numbering.
  Future<String> nextGrnNumber() async {
    final db = await _database;
    final year = DateTime.now().year;
    final value = await db.transaction((txn) async {
      final rows = await txn.query(
        'grn_sequence', where: 'org_id = ?', whereArgs: ['org-1'], limit: 1,
      );
      final current = rows.isEmpty ? 0 : (rows.first['next_value'] as int?) ?? 0;
      final storedYear = rows.isEmpty ? 0 : (rows.first['year'] as int?) ?? 0;
      final next = storedYear == year ? current : 0;
      final value = next + 1;
      if (rows.isEmpty) {
        await txn.insert('grn_sequence', {
          'org_id': 'org-1', 'year': year, 'next_value': value,
          'version': 1, 'created_at': _now(), 'updated_at': _now(),
          'origin_node': 'WS-04',
        });
      } else {
        await txn.update('grn_sequence', {
          'year': year, 'next_value': value, 'updated_at': _now(),
          'version': ((rows.first['version'] as int?) ?? 1) + 1,
        }, where: 'org_id = ?', whereArgs: ['org-1']);
      }
      return value;
    });
    return 'GRN-$year-${value.toString().padLeft(5, '0')}';
  }

  /// Receive one batch into stock. Creates a GRN header, a stock event and the
  /// batch in a single transaction so an interrupted delivery cannot leave a
  /// half-recorded receipt.
  Future<StockBatch> receiveStock({
    required String formularyId,
    required String batchNumber,
    required String expiryDate,
    required int quantity,
    double unitCost = 0,
    String location = 'pharmacy',
    String supplier = 'Unknown supplier',
    String notes = '',
    required String actor,
  }) async {
    final drug = await formularyItem(formularyId);
    if (drug == null) throw StateError('Formulary item $formularyId does not exist');
    if (batchNumber.trim().isEmpty) throw StateError('A batch number is required');
    if (DateTime.tryParse(expiryDate) == null) {
      throw StateError('Expiry date must be valid');
    }
    if (quantity < 1) throw StateError('Received quantity must be positive');
    final db = await _database;
    final now = _now();
    final id = const Uuid().v4();
    final grn = await nextGrnNumber();
    await db.transaction((txn) async {
      await txn.insert('goods_receipts', {
        'id': const Uuid().v4(), 'org_id': 'org-1', 'grn_number': grn,
        'supplier': supplier.trim().isEmpty ? 'Unknown supplier' : supplier.trim(),
        'received_at': now, 'received_by': actor, 'notes': notes.trim(),
        'item_count': 1, 'version': 1,
        'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      });
      await txn.insert('stock_batches', {
        'id': id, 'org_id': 'org-1', 'formulary_id': formularyId,
        'batch_number': batchNumber.trim(), 'expiry_date': expiryDate,
        'quantity_on_hand': quantity, 'quantity_received': quantity,
        'unit_cost': unitCost,
        'location': location.trim().isEmpty ? 'pharmacy' : location.trim(),
        'status': 'available', 'received_at': now, 'received_by': actor,
        'grn_id': grn, 'version': 1,
        'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      });
      await txn.insert('stock_events', {
        'id': const Uuid().v4(), 'org_id': 'org-1',
        'formulary_id': formularyId, 'stock_batch_id': id,
        'event_type': 'received', 'quantity_before': 0, 'quantity_delta': quantity,
        'quantity_after': quantity, 'reference_id': grn, 'actor': actor,
        'reason': 'Goods received: $grn', 'occurred_at': now,
        'version': 1, 'created_at': now, 'updated_at': now,
        'origin_node': 'WS-04',
      });
    });
    await logClinicalAction(
      actor: actor, action: 'stock_received', patientId: '',
      reason: 'Received $quantity ${drug.label} batch ${batchNumber.trim()}',
      context: {'stock_batch_id': id, 'grn': grn, 'formulary_id': formularyId},
    );
    return (await db.query(
      'stock_batches', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(StockBatch.fromMap).first;
  }

  Future<List<StockView>> stockViews({String? formularyId, bool activeOnly = false}) async {
    final db = await _database;
    final where = <String>[];
    final args = <Object?>[];
    if (formularyId != null) {
      where.add('formulary_id = ?');
      args.add(formularyId);
    }
    if (activeOnly) {
      where.add("status = 'available' AND quantity_on_hand > 0");
    }
    final rows = await db.query(
      'stock_batches',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: where.isEmpty ? null : args,
      orderBy: "CASE status WHEN 'quarantined' THEN 1 ELSE 0 END, expiry_date, batch_number",
    );
    final drugRows = await db.query('formulary_items');
    return rows.map((row) {
      final batch = StockBatch.fromMap(row);
      final drug = drugRows.where((e) => e['id'] == batch.formularyId).toList();
      return StockView(
        batch: batch,
        drugName: drug.isEmpty ? 'Unknown drug' : drug.first['name'] as String,
        drugCode: drug.isEmpty ? '' : drug.first['code'] as String? ?? '',
        controlled: drug.isNotEmpty && (drug.first['controlled'] as int?) == 1,
      );
    }).toList();
  }

  Future<List<StockEvent>> stockEvents(String batchId) async {
    final db = await _database;
    final rows = await db.query(
      'stock_events', where: 'stock_batch_id = ?', whereArgs: [batchId],
      orderBy: 'occurred_at DESC, rowid DESC',
    );
    return rows.map(StockEvent.fromMap).toList();
  }

  Future<List<GoodsReceipt>> goodsReceipts() async {
    final db = await _database;
    final rows = await db.query('goods_receipts', orderBy: 'received_at DESC');
    return rows.map(GoodsReceipt.fromMap).toList();
  }

  /// FEFO selection: the earliest-expiry available batch with enough stock.
  /// Quarantined, exhausted and expired batches are never selected.
  Future<StockBatch?> _fefoBatch(String formularyId, int quantity) async {
    final db = await _database;
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final rows = await db.query(
      'stock_batches',
      where: "formulary_id = ? AND status = 'available' AND quantity_on_hand >= ? AND expiry_date >= ?",
      whereArgs: [formularyId, quantity, today],
      orderBy: 'expiry_date ASC, quantity_on_hand DESC',
      limit: 1,
    );
    return rows.isEmpty ? null : StockBatch.fromMap(rows.first);
  }

  Future<Dispensation> dispense({
    required String patientId,
    required String formularyId,
    required int quantity,
    String? stockBatchId,
    String? orderId,
    String route = 'oral',
    String frequency = '',
    int durationDays = 0,
    String prescriber = '',
    String witness = '',
    String notes = '',
    required String actor,
  }) async {
    if ((await patient(patientId)) == null) {
      throw StateError('Patient $patientId does not exist');
    }
    final drug = await formularyItem(formularyId);
    if (drug == null || !drug.isActive) {
      throw StateError('Formulary item $formularyId is not available');
    }
    if (quantity < 1) throw StateError('Dispensed quantity must be positive');
    if (orderId != null) {
      final rows = await dbQuery('orders', 'id = ?', [orderId]);
      if (rows.isEmpty) throw StateError('Order $orderId does not exist');
      if (rows.first['patient_id'] != patientId) {
        throw StateError('The order belongs to a different patient');
      }
    }
    if (drug.controlled && witness.trim().isEmpty) {
      throw StateError('A controlled drug dispense requires a witness');
    }

    final db = await _database;
    final now = _now();
    final id = const Uuid().v4();
    StockBatch? batch;
    if (stockBatchId != null) {
      final rows = await db.query(
        'stock_batches', where: 'id = ?', whereArgs: [stockBatchId], limit: 1,
      );
      if (rows.isEmpty) throw StateError('Stock batch $stockBatchId does not exist');
      final selected = StockBatch.fromMap(rows.first);
      if (selected.formularyId != formularyId) {
        throw StateError('The batch does not hold this drug');
      }
      batch = selected;
    } else {
      batch = await _fefoBatch(formularyId, quantity);
    }
    if (batch == null) {
      throw StateError('No available stock batch can supply $quantity units');
    }
    final chosen = batch;
    if (!chosen.isUsable) {
      throw StateError('The selected stock batch is not available');
    }
    if (chosen.quantityOnHand < quantity) {
      throw StateError('Insufficient stock in the selected batch');
    }
    final after = chosen.quantityOnHand - quantity;
    await db.transaction((txn) async {
      final latest = await txn.query(
        'stock_batches', where: 'id = ? and version = ?',
        whereArgs: [chosen.id, chosen.version], limit: 1,
      );
      if (latest.isEmpty) {
        throw StateError('Stock changed on another workstation; reload before retrying');
      }
      await txn.update('stock_batches', {
        'quantity_on_hand': after,
        'status': after == 0 ? 'exhausted' : 'available',
        'updated_at': now, 'version': ((latest.first['version'] as int?) ?? 1) + 1,
      }, where: 'id = ? and version = ?', whereArgs: [chosen.id, chosen.version]);
      await txn.insert('dispensations', {
        'id': id, 'org_id': 'org-1', 'patient_id': patientId,
        'formulary_id': formularyId, 'stock_batch_id': chosen.id,
        'order_id': orderId, 'quantity': quantity,
        'route': route.trim().isEmpty ? 'oral' : route.trim(),
        'frequency': frequency.trim(), 'duration_days': durationDays,
        'prescriber': prescriber.trim(), 'dispensed_by': actor,
        'dispensed_at': now, 'status': 'dispensed',
        'controlled': drug.controlled ? 1 : 0, 'notes': notes.trim(),
        'version': 1, 'created_at': now, 'updated_at': now,
        'origin_node': 'WS-04',
      });
      await txn.insert('stock_events', {
        'id': const Uuid().v4(), 'org_id': 'org-1',
        'formulary_id': formularyId, 'stock_batch_id': chosen.id,
        'event_type': 'dispensed', 'quantity_before': chosen.quantityOnHand,
        'quantity_delta': -quantity, 'quantity_after': after,
        'patient_id': patientId, 'reference_id': id, 'actor': actor,
        'reason': 'Dispensed to $patientId', 'occurred_at': now,
        'version': 1, 'created_at': now, 'updated_at': now,
        'origin_node': 'WS-04',
      });
      if (drug.controlled) {
        await txn.insert('controlled_drug_register', {
          'id': const Uuid().v4(), 'org_id': 'org-1',
          'dispensation_id': id, 'formulary_id': formularyId,
          'patient_id': patientId, 'quantity': quantity,
          'prescriber': prescriber.trim(), 'witness': witness.trim(),
          'dispensed_by': actor, 'recorded_at': now,
          'version': 1, 'created_at': now, 'updated_at': now,
          'origin_node': 'WS-04',
        });
      }
    });
    await logClinicalAction(
      actor: actor, action: 'drug_dispensed', patientId: patientId,
      reason: 'Dispensed $quantity ${drug.label}',
      context: {
        'dispensation_id': id, 'stock_batch_id': chosen.id,
        'controlled': drug.controlled, 'order_id': orderId,
      },
    );
    return (await db.query(
      'dispensations', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(Dispensation.fromMap).first;
  }

  Future<List<DispensationView>> dispensationViews({String? patientId}) async {
    final db = await _database;
    final rows = await db.query(
      'dispensations',
      where: patientId == null ? null : 'patient_id = ?',
      whereArgs: patientId == null ? null : [patientId],
      orderBy: 'dispensed_at DESC',
    );
    final drugRows = await db.query('formulary_items');
    final patientRows = await patients();
    return rows.map((row) {
      final d = Dispensation.fromMap(row);
      final drug = drugRows.where((e) => e['id'] == d.formularyId).toList();
      final p = patientRows.where((e) => e.id == d.patientId).toList();
      return DispensationView(
        dispensation: d,
        drugName: drug.isEmpty ? 'Unknown drug' : drug.first['name'] as String,
        patientName: p.isEmpty ? 'Unknown patient' : p.first.fullName,
        mrn: p.isEmpty ? '' : p.first.mrn,
      );
    }).toList();
  }

  Future<List<ControlledDrugEntry>> controlledDrugRegister() async {
    final db = await _database;
    final rows = await db.query('controlled_drug_register', orderBy: 'recorded_at DESC');
    return rows.map(ControlledDrugEntry.fromMap).toList();
  }

  Future<void> quarantineStock(
    String batchId, {
    required String reason,
    required String actor,
  }) async {
    if (reason.trim().isEmpty) {
      throw StateError('A quarantine needs a reason');
    }
    final db = await _database;
    final now = _now();
    final rows = await db.query(
      'stock_batches', where: 'id = ?', whereArgs: [batchId], limit: 1,
    );
    if (rows.isEmpty) throw StateError('Stock batch not found');
    final batch = StockBatch.fromMap(rows.first);
    if (batch.status == 'quarantined') {
      throw StateError('The stock batch is already quarantined');
    }
    await db.transaction((txn) async {
      await txn.update('stock_batches', {
        'status': 'quarantined', 'updated_at': now,
        'version': ((rows.first['version'] as int?) ?? 1) + 1,
      }, where: 'id = ? and version = ?', whereArgs: [batchId, rows.first['version']]);
      await txn.insert('stock_events', {
        'id': const Uuid().v4(), 'org_id': 'org-1',
        'formulary_id': batch.formularyId, 'stock_batch_id': batchId,
        'event_type': 'quarantined', 'quantity_before': batch.quantityOnHand,
        'quantity_delta': 0, 'quantity_after': batch.quantityOnHand,
        'actor': actor, 'reason': reason.trim(), 'occurred_at': now,
        'version': 1, 'created_at': now, 'updated_at': now,
        'origin_node': 'WS-04',
      });
    });
    await logClinicalAction(
      actor: actor, action: 'stock_quarantined', patientId: '',
      reason: reason.trim(),
      context: {'stock_batch_id': batchId, 'formulary_id': batch.formularyId},
    );
  }

  /// A signed correction. Never edits history — a new event records the delta.
  Future<void> adjustStock(
    String batchId, {
    required int delta,
    required String reason,
    required String actor,
  }) async {
    if (delta == 0) throw StateError('A stock adjustment needs a non-zero delta');
    if (reason.trim().isEmpty) throw StateError('A stock adjustment needs a reason');
    final db = await _database;
    final now = _now();
    final rows = await db.query(
      'stock_batches', where: 'id = ?', whereArgs: [batchId], limit: 1,
    );
    if (rows.isEmpty) throw StateError('Stock batch not found');
    final batch = StockBatch.fromMap(rows.first);
    final after = batch.quantityOnHand + delta;
    if (after < 0) throw StateError('A stock adjustment cannot make quantity negative');
    await db.transaction((txn) async {
      await txn.update('stock_batches', {
        'quantity_on_hand': after,
        'status': after == 0 ? 'exhausted' : batch.status,
        'updated_at': now, 'version': ((rows.first['version'] as int?) ?? 1) + 1,
      }, where: 'id = ? and version = ?', whereArgs: [batchId, rows.first['version']]);
      await txn.insert('stock_events', {
        'id': const Uuid().v4(), 'org_id': 'org-1',
        'formulary_id': batch.formularyId, 'stock_batch_id': batchId,
        'event_type': 'adjusted', 'quantity_before': batch.quantityOnHand,
        'quantity_delta': delta, 'quantity_after': after,
        'actor': actor, 'reason': reason.trim(), 'occurred_at': now,
        'version': 1, 'created_at': now, 'updated_at': now,
        'origin_node': 'WS-04',
      });
    });
    await logClinicalAction(
      actor: actor, action: 'stock_adjusted', patientId: '',
      reason: reason.trim(),
      context: {'stock_batch_id': batchId, 'delta': delta, 'after': after},
    );
  }

  // ---- LIMS specimen lifecycle -------------------------------------------
  //
  // A specimen moves only through documented transitions. Every movement is
  // appended to `specimen_events` and mirrored into the durable audit chain.
  static const Map<String, List<String>> specimenTransitions = {
    'requested': ['collected', 'rejected'],
    'collected': ['accessioned', 'rejected'],
    'accessioned': ['in_lab', 'rejected'],
    'in_lab': ['resulted', 'rejected'],
    'resulted': [],
    'rejected': [],
  };

  Future<LabSpecimen> createSpecimen({
    required String patientId,
    required String testCode,
    required String testName,
    required String specimenType,
    String? orderId,
    String container = '',
    String priority = 'routine',
    String notes = '',
    required String actor,
  }) async {
    if ((await patient(patientId)) == null) {
      throw StateError('Patient $patientId does not exist');
    }
    if (testCode.trim().isEmpty ||
        testName.trim().isEmpty ||
        specimenType.trim().isEmpty) {
      throw StateError('A specimen needs a test code, test name and type');
    }
    if (orderId != null) {
      final rows = await dbQuery('orders', 'id = ?', [orderId]);
      if (rows.isEmpty) throw StateError('Order $orderId does not exist');
      if (rows.first['patient_id'] != patientId) {
        throw StateError('The order belongs to a different patient');
      }
    }
    final db = await _database;
    final now = _now();
    final id = const Uuid().v4();
    await db.transaction((txn) async {
      await txn.insert('lab_specimens', {
        'id': id,
        'org_id': 'org-1',
        'patient_id': patientId,
        'order_id': orderId,
        'test_code': testCode.trim(),
        'test_name': testName.trim(),
        'specimen_type': specimenType.trim(),
        'container': container.trim(),
        'priority': priority.trim().isEmpty ? 'routine' : priority.trim(),
        'status': 'requested',
        'notes': notes.trim(),
        'version': 1,
        'created_at': now,
        'updated_at': now,
        'origin_node': 'WS-04',
      });
      await txn.insert('specimen_events', {
        'id': const Uuid().v4(),
        'org_id': 'org-1',
        'specimen_id': id,
        'patient_id': patientId,
        'from_status': '',
        'to_status': 'requested',
        'actor': actor,
        'reason': 'Specimen requested',
        'context': jsonEncode({'test_code': testCode.trim()}),
        'occurred_at': now,
        'version': 1,
        'created_at': now,
        'updated_at': now,
        'origin_node': 'WS-04',
      });
    });
    await logClinicalAction(
      actor: actor,
      action: 'specimen_requested',
      patientId: patientId,
      reason: 'Specimen requested: ${testName.trim()}',
      context: {'specimen_id': id, 'order_id': orderId},
    );
    return (await db.query(
      'lab_specimens', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(LabSpecimen.fromMap).first;
  }

  Future<List<Map<String, dynamic>>> dbQuery(
    String table,
    String where,
    List<Object?> args,
  ) async {
    final db = await _database;
    return db.query(table, where: where, whereArgs: args, limit: 1);
  }

  Future<LabSpecimen?> specimen(String id) async {
    final rows = await dbQuery('lab_specimens', 'id = ?', [id]);
    if (rows.isEmpty) return null;
    return LabSpecimen.fromMap(rows.first);
  }

  Future<List<LabSpecimen>> specimensFor(String patientId) async {
    final db = await _database;
    final rows = await db.query(
      'lab_specimens',
      where: 'patient_id = ?',
      whereArgs: [patientId],
      orderBy: "CASE status WHEN 'resulted' THEN 2 WHEN 'rejected' THEN 2 ELSE 0 END, collected_at DESC, created_at DESC",
    );
    return rows.map(LabSpecimen.fromMap).toList();
  }

  Future<List<LabSpecimen>> allSpecimens({
    String? patientId,
    String? status,
    bool activeOnly = false,
  }) async {
    final db = await _database;
    final where = <String>[];
    final args = <Object?>[];
    if (patientId != null) {
      where.add('patient_id = ?');
      args.add(patientId);
    }
    if (status != null) {
      where.add('status = ?');
      args.add(status);
    }
    if (activeOnly) {
      where.add("status NOT IN ('resulted', 'rejected')");
    }
    final rows = await db.query(
      'lab_specimens',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: where.isEmpty ? null : args,
      orderBy: "CASE priority WHEN 'urgent' THEN 0 WHEN 'stat' THEN 0 ELSE 1 END, "
          "CASE status WHEN 'resulted' THEN 2 WHEN 'rejected' THEN 2 ELSE 0 END, "
          "collected_at DESC, created_at DESC",
    );
    return rows.map(LabSpecimen.fromMap).toList();
  }

  Future<List<SpecimenView>> specimenViews({
    String? patientId,
    String? status,
    bool activeOnly = false,
  }) async {
    final specimens = await allSpecimens(
      patientId: patientId,
      status: status,
      activeOnly: activeOnly,
    );
    final patientRows = await patients();
    final orderRows = await dbOrders();
    return specimens.map((s) {
      final p = patientRows.where((e) => e.id == s.patientId).toList();
      final o = orderRows.where((e) => e['id'] == s.orderId).toList();
      return SpecimenView(
        specimen: s,
        patientName: p.isEmpty ? 'Unknown patient' : p.first.fullName,
        mrn: p.isEmpty ? '' : p.first.mrn,
        orderName: o.isEmpty ? null : o.first['name'] as String?,
      );
    }).toList();
  }

  Future<List<Map<String, dynamic>>> dbOrders() async {
    final db = await _database;
    return db.query('orders');
  }

  Future<List<SpecimenEvent>> specimenEvents(String specimenId) async {
    final db = await _database;
    final rows = await db.query(
      'specimen_events',
      where: 'specimen_id = ?',
      whereArgs: [specimenId],
      orderBy: 'occurred_at DESC, rowid DESC',
    );
    return rows.map(SpecimenEvent.fromMap).toList();
  }

  /// Durable, per-year accession sequence. Never derived from a clock alone,
  /// so two workstations cannot issue the same number when the LAN is down.
  Future<String> nextAccessionNumber() async {
    final db = await _database;
    final year = DateTime.now().year;
    final number = await db.transaction((txn) async {
      final rows = await txn.query(
        'accession_sequence', where: 'org_id = ?', whereArgs: ['org-1'], limit: 1,
      );
      final current = rows.isEmpty ? 0 : (rows.first['next_value'] as int?) ?? 0;
      final storedYear = rows.isEmpty ? 0 : (rows.first['year'] as int?) ?? 0;
      final next = storedYear == year ? current : 0;
      final value = next + 1;
      if (rows.isEmpty) {
        await txn.insert('accession_sequence', {
          'org_id': 'org-1', 'year': year, 'next_value': value,
          'version': 1, 'created_at': _now(), 'updated_at': _now(),
          'origin_node': 'WS-04',
        });
      } else {
        await txn.update('accession_sequence', {
          'year': year, 'next_value': value, 'updated_at': _now(),
          'version': ((rows.first['version'] as int?) ?? 1) + 1,
        }, where: 'org_id = ?', whereArgs: ['org-1']);
      }
      return value;
    });
    return 'ACC-$year-${number.toString().padLeft(6, '0')}';
  }

  Future<void> _transitionSpecimen(
    String id, {
    required String to,
    required String actor,
    required String reason,
    Map<String, Object?> changes = const {},
    Map<String, Object?> context = const {},
    required String auditAction,
  }) async {
    final db = await _database;
    final rows = await db.query(
      'lab_specimens', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) throw StateError('Specimen not found');
    final row = rows.first;
    final from = row['status'] as String;
    if (!(specimenTransitions[from] ?? const <String>[]).contains(to)) {
      throw StateError('Cannot move specimen from $from to $to');
    }
    if (reason.trim().isEmpty) {
      throw StateError('A specimen transition needs a reason');
    }
    final now = _now();
    await db.transaction((txn) async {
      final latest = await txn.query(
        'lab_specimens', where: 'id = ? and version = ?',
        whereArgs: [id, row['version']], limit: 1,
      );
      if (latest.isEmpty) {
        throw StateError('Specimen changed on another workstation; reload before retrying');
      }
      await txn.insert('specimen_events', {
        'id': const Uuid().v4(),
        'org_id': 'org-1',
        'specimen_id': id,
        'patient_id': row['patient_id'] as String,
        'from_status': from,
        'to_status': to,
        'actor': actor,
        'reason': reason.trim(),
        'context': jsonEncode(context),
        'occurred_at': now,
        'version': 1,
        'created_at': now,
        'updated_at': now,
        'origin_node': 'WS-04',
      });
      await txn.update('lab_specimens', {
        ...changes,
        'status': to,
        'updated_at': now,
        'version': ((row['version'] as int?) ?? 1) + 1,
      }, where: 'id = ? and version = ?', whereArgs: [id, row['version']]);
    });
    await logClinicalAction(
      actor: actor,
      action: auditAction,
      patientId: row['patient_id'] as String,
      reason: reason.trim(),
      context: {'specimen_id': id, 'from': from, 'to': to, ...context},
    );
  }

  Future<void> collectSpecimen(
    String id, {
    required String actor,
    String? collectedAt,
  }) async {
    final at = collectedAt ?? _now();
    if (DateTime.tryParse(at) == null) {
      throw StateError('Collection time must be valid');
    }
    await _transitionSpecimen(
      id,
      to: 'collected',
      actor: actor,
      reason: 'Specimen collected by $actor',
      changes: {'collected_at': at, 'collected_by': actor},
      context: {'collected_at': at},
      auditAction: 'specimen_collected',
    );
  }

  Future<String> accessionSpecimen(
    String id, {
    required String actor,
  }) async {
    final number = await nextAccessionNumber();
    await _transitionSpecimen(
      id,
      to: 'accessioned',
      actor: actor,
      reason: 'Accession $number assigned',
      changes: {'accession_number': number},
      context: {'accession_number': number},
      auditAction: 'specimen_accessioned',
    );
    return number;
  }

  Future<void> receiveSpecimen(
    String id, {
    required String actor,
    String note = '',
  }) async {
    await _transitionSpecimen(
      id,
      to: 'in_lab',
      actor: actor,
      reason: note.trim().isEmpty ? 'Specimen received in laboratory' : note.trim(),
      changes: {'received_at': _now()},
      auditAction: 'specimen_received',
    );
  }

  Future<void> rejectSpecimen(
    String id, {
    required String reason,
    required String actor,
  }) async {
    if (reason.trim().isEmpty) {
      throw StateError('A rejected specimen needs a reason');
    }
    await _transitionSpecimen(
      id,
      to: 'rejected',
      actor: actor,
      reason: reason,
      changes: {'rejected_at': _now(), 'rejection_reason': reason.trim()},
      context: {'rejection_reason': reason.trim()},
      auditAction: 'specimen_rejected',
    );
  }

  Future<void> markSpecimenResulted(
    String id, {
    required String resultId,
    required String actor,
  }) async {
    final current = await specimen(id);
    if (current == null) throw StateError('Specimen not found');
    final rows = await dbQuery('lab_results', 'id = ?', [resultId]);
    if (rows.isEmpty) throw StateError('Result $resultId does not exist');
    if (rows.first['patient_id'] != current.patientId) {
      throw StateError('The result belongs to a different patient');
    }
    await _transitionSpecimen(
      id,
      to: 'resulted',
      actor: actor,
      reason: 'Result $resultId released',
      changes: {'resulted_at': _now(), 'result_id': resultId},
      context: {'result_id': resultId},
      auditAction: 'specimen_resulted',
    );
    final db = await _database;
    await db.update(
      'lab_results',
      {'specimen_id': id, 'updated_at': _now()},
      where: 'id = ?',
      whereArgs: [resultId],
    );
  }

  Future<List<LabResult>> resultsForSpecimen(String specimenId) async {
    final db = await _database;
    final rows = await db.query(
      'lab_results',
      where: 'specimen_id = ?',
      whereArgs: [specimenId],
      orderBy: 'resulted_at DESC',
    );
    return rows.map(LabResult.fromMap).toList();
  }

  Future<List<Appointment>> appointmentsFor(String patientId) async {
    final db = await _database;
    final rows = await db.query(
      'appointments',
      where: 'patient_id = ?',
      whereArgs: [patientId],
      orderBy: 'scheduled_at DESC',
    );
    return rows.map(Appointment.fromMap).toList();
  }

  Future<List<Appointment>> upcomingAppointments({int limit = 10}) async {
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT a.*, p.first_name || ' ' || p.last_name AS patient_name
      FROM appointments a
      LEFT JOIN patients p ON p.id = a.patient_id
      WHERE a.status IN ('booked', 'checked_in')
      ORDER BY a.scheduled_at ASC
      LIMIT ?
    ''', [limit]);
    return rows.map(Appointment.fromMap).toList();
  }

  static const Map<String, List<String>> appointmentTransitions = {
    'booked': ['checked_in', 'completed', 'cancelled', 'no_show'],
    'checked_in': ['completed', 'cancelled'],
    'completed': [],
    'cancelled': [],
    'no_show': [],
  };

  Future<Appointment> createAppointment({
    required String patientId,
    required String department,
    required String scheduledAt,
    String appointmentType = 'consultation',
    int durationMinutes = 30,
    String? providerId,
    String reason = '',
  }) async {
    if ((await patient(patientId)) == null) {
      throw StateError('Patient $patientId does not exist');
    }
    if (DateTime.tryParse(scheduledAt) == null) {
      throw StateError('A valid appointment time is required');
    }
    if (appointmentType.trim().isEmpty) {
      throw StateError('An appointment type is required');
    }
    if (department.trim().isEmpty) {
      throw StateError('An appointment department is required');
    }
    if (durationMinutes < 5 || durationMinutes > 480) {
      throw StateError('Appointment duration must be between 5 and 480 minutes');
    }
    final db = await _database;
    final when = DateTime.parse(scheduledAt);
    final end = when.add(Duration(minutes: durationMinutes)).toIso8601String();
    final overlap = await db.rawQuery('''
      SELECT id FROM appointments
      WHERE provider_id = ? AND department = ?
        AND status IN ('booked', 'checked_in')
        AND scheduled_at < ?
        AND datetime(scheduled_at, '+' || duration_minutes || ' minutes') > datetime(?)
      LIMIT 1
    ''', [providerId?.trim(), department.trim(), end, scheduledAt]);
    if (overlap.isNotEmpty) {
      throw StateError('That provider is already booked in the clinic during this time');
    }
    final now = _now();
    final id = 'ap-${DateTime.now().microsecondsSinceEpoch}';
    await db.insert('appointments', {
      'id': id,
      'org_id': 'org-1',
      'patient_id': patientId,
      'appointment_type': appointmentType,
      'department': department,
      'scheduled_at': scheduledAt,
      'duration_minutes': durationMinutes,
      'provider_id': providerId,
      'reason': reason.trim(),
      'status': 'booked',
      'version': 1,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    return (await db.query('appointments', where: 'id = ?', whereArgs: [id], limit: 1))
        .map(Appointment.fromMap)
        .first;
  }

  Future<List<Appointment>> appointmentsOn(DateTime day) async {
    final db = await _database;
    final start = DateTime(day.year, day.month, day.day);
    final rows = await db.query(
      'appointments',
      where: 'scheduled_at >= ? AND scheduled_at < ?',
      whereArgs: [start.toIso8601String(), start.add(const Duration(days: 1)).toIso8601String()],
      orderBy: 'scheduled_at ASC',
    );
    return rows.map(Appointment.fromMap).toList();
  }

  Future<void> setAppointmentStatus(String id, String status) async {
    final db = await _database;
    final rows = await db.query(
      'appointments', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) return;
    final current = rows.first['status'] as String;
    if (!(appointmentTransitions[current] ?? const <String>[]).contains(status)) {
      throw StateError('Cannot move appointment from $current to $status');
    }
    final now = _now();
    final changes = <String, Object?>{'updated_at': now};
    if (status == 'checked_in') {
      changes['checked_in_at'] = now;
    } else if (status == 'cancelled') {
      // A cancelled booking can be rebooked, but must not stay on the clinic
      // worklist or be counted as an upcoming clinical commitment.
      changes['cancelled_at'] = now;
    } else if (status == 'no_show') {
      changes['no_show_at'] = now;
    } else if (status == 'completed') {
      changes['completed_at'] = now;
    }
    await db.transaction((txn) async {
      final currentRow = await txn.query('appointments', where: 'id = ? and version = ?',
          whereArgs: [id, rows.first['version']], limit: 1);
      if (currentRow.isEmpty) {
        throw StateError('The appointment changed on another workstation; reload before retrying');
      }
      await txn.update('appointments', {
        ...changes,
        'status': status,
        'version': ((rows.first['version'] as int?) ?? 1) + 1,
      }, where: 'id = ? and version = ?', whereArgs: [id, rows.first['version']]);
    });
  }

  Future<List<QueueEntry>> queueFor({
    String? patientId,
    String? department,
    bool activeOnly = false,
  }) async {
    final db = await _database;
    final where = <String>[];
    final args = <Object?>[];
    if (patientId != null) { where.add('patient_id = ?'); args.add(patientId); }
    if (department != null) { where.add('department = ?'); args.add(department); }
    if (activeOnly) {
      where.add("status IN ('waiting', 'called', 'in_progress')");
    }
    final rows = await db.query(
      'queue_entries',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: where.isEmpty ? null : args,
      orderBy: "CASE priority WHEN 'urgent' THEN 0 ELSE 1 END, position ASC",
    );
    return rows.map(QueueEntry.fromMap).toList();
  }

  Future<QueueEntry> checkInToQueue({
    required String patientId,
    required String department,
    String queueType = 'outpatient',
    String priority = 'routine',
    String? encounterId,
    String notes = '',
  }) async {
    if ((await patient(patientId)) == null) {
      throw StateError('Patient $patientId does not exist');
    }
    final db = await _database;
    final rows = await db.query(
      'queue_entries',
      where: "department = ? AND status IN ('waiting', 'called', 'in_progress')",
      whereArgs: [department],
    );
    // An already-checked-in patient with a still-active visit must not be
    // accidentally duplicated by a second click on Check in.
    final already = await db.query(
      'queue_entries',
      where: "patient_id = ? AND department = ? AND status IN ('waiting', 'called', 'in_progress')",
      whereArgs: [patientId, department],
      limit: 1,
    );
    if (already.isNotEmpty) {
      throw StateError('This patient is already active in the $department queue');
    }
    if (!const {'routine', 'urgent'}.contains(priority)) throw StateError('Unsupported queue priority');
    if (!const {'outpatient', 'walk_in', 'emergency', 'follow_up'}.contains(queueType)) {
      throw StateError('Unsupported queue type');
    }
    final position = rows.length + 1;
    final now = _now();
    final id = 'q-${DateTime.now().microsecondsSinceEpoch}';
    await db.insert('queue_entries', {
      'id': id,
      'org_id': 'org-1',
      'patient_id': patientId,
      'encounter_id': encounterId,
      'queue_type': queueType,
      'department': department,
      'priority': priority,
      'status': 'waiting',
      'position': position,
      'checked_in_at': now,
      'notes': notes.trim(),
      'version': 1,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    return (await db.query('queue_entries', where: 'id = ?', whereArgs: [id], limit: 1))
        .map(QueueEntry.fromMap)
        .first;
  }

  static const Map<String, List<String>> queueTransitions = {
    'waiting': ['called', 'cancelled'],
    'called': ['in_progress', 'cancelled'],
    'in_progress': ['completed', 'cancelled'],
    'completed': [],
    'cancelled': [],
  };

  Future<void> setQueueStatus(String id, String status) async {
    final db = await _database;
    final rows = await db.query(
      'queue_entries', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) return;
    final row = rows.first;
    final current = row['status'] as String;
    if (!(queueTransitions[current] ?? const <String>[]).contains(status)) {
      throw StateError('Cannot move queue entry from $current to $status');
    }
    final now = _now();
    final changes = <String, Object?>{'updated_at': now};
    if (status == 'completed' && row['started_at'] == null) changes['started_at'] = now;
    if (status == 'called' && row['called_at'] == null) changes['called_at'] = now;
    if (status == 'in_progress' && row['started_at'] == null) changes['started_at'] = now;
    if (status == 'completed') changes['completed_at'] = now;
    if (status == 'cancelled') changes['cancelled_at'] = now;
    await db.transaction((txn) async {
      final latest = await txn.query('queue_entries', where: 'id = ? and version = ?',
          whereArgs: [id, row['version']], limit: 1);
      if (latest.isEmpty) {
        throw StateError('The queue entry changed on another workstation; reload before retrying');
      }
      await txn.update('queue_entries', {
        ...changes,
        'status': status,
        'version': ((row['version'] as int?) ?? 1) + 1,
      }, where: 'id = ? and version = ?', whereArgs: [id, row['version']]);
    });
  }

  /// Call the next waiting patient by urgency, then arrival position. The
  /// transition is optimistic and transactional, so two workstations calling
  /// next cannot overwrite the same patient's claim: the loser may retry and
  /// pick the next eligible waiting row.
  Future<QueueEntry?> callNextInQueue(String department) async {
    final rows = await queueFor(department: department, activeOnly: true);
    final next = rows.where((q) => q.status == 'waiting').firstOrNull;
    if (next == null) return null;
    await setQueueStatus(next.id, 'called');
    return dbQueryQueueEntry(next.id);
  }

  Future<QueueEntry> dbQueryQueueEntry(String id) async {
    final db = await _database;
    final rows = await db.query(
      'queue_entries', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    return QueueEntry.fromMap(rows.first);
  }

  Future<List<Consent>> consentsFor(String patientId) async {
    final db = await _database;
    final rows = await db.query(
      'consents',
      where: 'patient_id = ?',
      whereArgs: [patientId],
      orderBy: 'granted_at DESC',
    );
    return rows.map(Consent.fromMap).toList();
  }

  Future<Consent?> consentInForce(String patientId, String type) async {
    final rows = await consentsFor(patientId);
    for (final c in rows) {
      if (c.consentType == type && c.inForce) return c;
    }
    return null;
  }

  Future<Consent> recordConsent({
    required String patientId,
    required String consentType,
    required String purpose,
    String? expiresAt,
    String? witnessName,
    String notes = '',
    String recordedBy = 'u-nurse-a',
  }) async {
    if ((await patient(patientId)) == null) {
      throw StateError('Patient $patientId does not exist');
    }
    if (purpose.trim().isEmpty) throw StateError('A consent needs a purpose');
    final db = await _database;
    final now = _now();
    final id = 'cs-${DateTime.now().microsecondsSinceEpoch}';
    await db.insert('consents', {
      'id': id,
      'org_id': 'org-1',
      'patient_id': patientId,
      'consent_type': consentType,
      'purpose': purpose.trim(),
      'granted': 1,
      'granted_at': now,
      'expires_at': expiresAt,
      'withdrawn_at': null,
      'witness_name': witnessName,
      'recorded_by': recordedBy,
      'notes': notes.trim(),
      'version': 1,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    return (await db.query('consents', where: 'id = ?', whereArgs: [id], limit: 1))
        .map(Consent.fromMap)
        .first;
  }

  /// Withdrawal is a new fact about an existing event: the original grant
  /// remains visible and the chain of consent decisions stays intact.
  Future<void> withdrawConsent(String id, {String note = ''}) async {
    final db = await _database;
    final rows = await db.query(
      'consents', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) return;
    final now = _now();
    await db.update('consents', {
      'withdrawn_at': now,
      'notes': note.trim().isEmpty
          ? (rows.first['notes'] as String? ?? '')
          : '${rows.first['notes'] ?? ''}\nWithdrawn: ${note.trim()}'.trim(),
      'updated_at': now,
      'version': ((rows.first['version'] as int?) ?? 1) + 1,
    }, where: 'id = ?', whereArgs: [id]);
  }

  Future<List<PatientIdentifier>> identifiersFor(String patientId) async {
    final db = await _database;
    final rows = await db.query(
      'patient_identifiers',
      where: 'patient_id = ?',
      whereArgs: [patientId],
      orderBy: 'identifier_type ASC',
    );
    return rows.map(PatientIdentifier.fromMap).toList();
  }

  Future<String?> findPatientByIdentifier(String type, String value) async {
    final db = await _database;
    final rows = await db.query(
      'patient_identifiers',
      where: 'identifier_type = ? AND value = ?',
      whereArgs: [type, value],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['patient_id'] as String;
  }

  Future<PatientIdentifier> addIdentifier({
    required String patientId,
    required String identifierType,
    required String value,
    bool verified = false,
  }) async {
    if (value.trim().isEmpty) throw StateError('Identifier value is required');
    final db = await _database;
    final now = _now();
    final id = 'pi-${DateTime.now().microsecondsSinceEpoch}';
    try {
      await db.insert('patient_identifiers', {
        'id': id,
        'org_id': 'org-1',
        'patient_id': patientId,
        'identifier_type': identifierType,
        'value': value.trim(),
        'verified': verified ? 1 : 0,
        'version': 1,
        'created_at': now,
        'updated_at': now,
        'origin_node': 'WS-04',
      });
    } on DatabaseException {
      throw StateError('That identifier is already assigned to another record');
    }
    return (await db.query(
      'patient_identifiers', where: 'id = ?', whereArgs: [id], limit: 1,
    )).map(PatientIdentifier.fromMap).first;
  }

  /// Flag possible duplicate registrations by exact phone or identical name
  /// and date of birth. This only proposes a review — no merge is automatic.
  Future<List<Patient>> duplicateCandidates() async {
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT p.* FROM patients p
      WHERE p.merged_into IS NULL
        AND p.is_emergency = 0
        AND EXISTS (
        SELECT 1 FROM patients q
        WHERE q.id <> p.id
          AND q.merged_into IS NULL
          AND q.is_emergency = 0
          AND (
            (TRIM(IFNULL(p.phone, '')) <> ''
             AND LOWER(TRIM(p.phone)) = LOWER(TRIM(q.phone)))
            OR (p.date_of_birth = q.date_of_birth
                AND LOWER(TRIM(p.first_name)) = LOWER(TRIM(q.first_name))
                AND LOWER(TRIM(p.last_name)) = LOWER(TRIM(q.last_name)))
          )
      )
      ORDER BY p.last_name ASC, p.first_name ASC
    ''');
    return rows.map(Patient.fromMap).toList();
  }

  /// One sorted view of the chart. Every entry keeps its source so the UI can
  /// show provenance and apply field-level authorization before rendering.
  Future<List<ClinicalEvent>> clinicalTimeline(String patientId) async {
    final events = <ClinicalEvent>[];
    final allergies = await allergiesFor(patientId);
    for (final a in allergies) {
      events.add(ClinicalEvent(
        id: 'allergy-${a.id}', patientId: patientId, kind: 'allergy',
        title: 'Allergy · ${a.substance}',
        detail: '${a.reaction} · ${a.severity} · ${a.status}',
        at: a.verifiedAt ?? '', status: a.status,
      ));
    }
    final vitals = await vitalsFor(patientId);
    for (final v in vitals) {
      events.add(ClinicalEvent(
        id: 'vitals-${v.id}', patientId: patientId, kind: 'vitals',
        title: 'Vital signs recorded', detail: v.summary,
        at: v.recordedAt, status: v.needsReview ? 'needs review' : 'recorded',
      ));
    }
    final notes = await notesFor(patientId);
    for (final n in notes) {
      events.add(ClinicalEvent(
        id: 'note-${n.id}', patientId: patientId, kind: 'note',
        title: n.title, detail: '${n.noteType} · ${n.authoredBy}',
        at: n.authoredAt, status: n.status,
        sensitive: n.sensitivity != 'normal',
      ));
    }
    final problems = await problemsFor(patientId);
    for (final p in problems) {
      events.add(ClinicalEvent(
        id: 'problem-${p.id}', patientId: patientId, kind: 'problem',
        title: p.title, detail: '${p.code ?? p.category} · ${p.severity}',
        at: p.onsetDate ?? '', status: p.status,
      ));
    }
    final documents = await documentsFor(patientId);
    for (final d in documents) {
      events.add(ClinicalEvent(
        id: 'document-${d.id}', patientId: patientId, kind: 'document',
        title: d.title, detail: '${d.documentType} · ${d.sizeLabel}',
        at: d.uploadedAt, status: d.status,
      ));
    }
    final plans = await carePlansFor(patientId);
    for (final p in plans) {
      events.add(ClinicalEvent(
        id: 'care-plan-${p.id}', patientId: patientId, kind: 'care_plan',
        title: p.title,
        detail: '${DiseaseProgrammeCatalog.label(p.programmeId)} · ${p.ownerId}',
        at: p.startedOn, status: p.status,
      ));
    }
    for (final p in plans) {
      for (final h in await carePlanHistory(p.id)) {
        events.add(ClinicalEvent(
          id: 'care-plan-event-${h.id}', patientId: patientId, kind: 'care_plan',
          title: '${p.title} · ${h.toStatus}',
          detail: h.reason.isEmpty ? h.changedBy : '${h.changedBy} · ${h.reason}',
          at: h.changedAt, status: h.toStatus,
        ));
      }
    }
    final enrolments = await programmeEnrolments().then(
      (rows) => rows.where((e) => e.patientId == patientId).toList(),
    );
    for (final e in enrolments) {
      events.add(ClinicalEvent(
        id: 'programme-${e.id}', patientId: patientId, kind: 'programme',
        title: '${DiseaseProgrammeCatalog.label(e.programmeId)} programme',
        detail: '${e.stage} · ${e.riskTier}${e.exitReason == null ? '' : ' · ${e.exitReason}'}',
        at: e.enrolledAt, status: e.status,
      ));
    }
    final appointments = await appointmentsFor(patientId);
    for (final a in appointments) {
      events.add(ClinicalEvent(
        id: 'appointment-${a.id}', patientId: patientId, kind: 'appointment',
        title: '${a.appointmentType} · ${a.department}',
        detail: a.reason, at: a.scheduledAt, status: a.status,
      ));
    }
    final queue = await queueFor(patientId: patientId);
    for (final q in queue) {
      events.add(ClinicalEvent(
        id: 'queue-${q.id}', patientId: patientId, kind: 'queue',
        title: '${q.department} queue', detail: '${q.queueType} · position ${q.position}',
        at: q.checkedInAt, status: q.status,
      ));
    }
    final consents = await consentsFor(patientId);
    for (final c in consents) {
      events.add(ClinicalEvent(
        id: 'consent-${c.id}', patientId: patientId, kind: 'consent',
        title: '${c.consentType} consent', detail: c.purpose,
        at: c.grantedAt, status: c.inForce ? 'in force' : 'withdrawn/expired',
        sensitive: c.consentType == 'behavioral_health',
      ));
    }
    final results = await resultsFor(patientId);
    for (final r in results) {
      events.add(ClinicalEvent(
        id: 'result-${r.id}', patientId: patientId, kind: 'result',
        title: r.testName, detail: '${r.value} ${r.unit} · ${r.flag}',
        at: r.resultedAt, status: r.status,
      ));
    }
    final specimens = await specimensFor(patientId);
    for (final s in specimens) {
      events.add(ClinicalEvent(
        id: 'specimen-${s.id}', patientId: patientId, kind: 'specimen',
        title: '${s.testName} specimen',
        detail: '${s.specimenType} · ${s.accessionNumber ?? 'no accession'}',
        at: s.collectedAt ?? '', status: s.status,
      ));
      for (final e in await specimenEvents(s.id)) {
        events.add(ClinicalEvent(
          id: 'specimen-event-${e.id}', patientId: patientId, kind: 'specimen',
          title: '${s.testName} · ${e.toStatus}',
          detail: '${e.actor}${e.reason.isEmpty ? '' : ' · ${e.reason}'}',
          at: e.occurredAt, status: e.toStatus,
        ));
      }
    }
    final orders = await ordersFor(patientId);
    for (final o in orders) {
      events.add(ClinicalEvent(
        id: 'order-${o.id}', patientId: patientId, kind: 'order',
        title: o.name, detail: '${o.type} · ${o.priority}',
        at: o.orderedAt, status: o.status,
      ));
    }
    final medOrders = await medicationOrdersFor(patientId);
    for (final o in medOrders) {
      events.add(ClinicalEvent(
        id: 'med-order-${o.id}', patientId: patientId, kind: 'order',
        title: '${o.drugName} · ${o.sig}',
        detail: '${o.departmentRoute} · ${o.orderedBy} · ${o.indication}',
        at: o.orderedAt, status: o.status,
      ));
      for (final e in await medicationOrderEvents(o.id)) {
        events.add(ClinicalEvent(
          id: 'med-order-event-${e.id}', patientId: patientId, kind: 'order',
          title: '${o.drugName} · ${e.toStatus}',
          detail: '${e.actor}${e.reason.isEmpty ? '' : ' · ${e.reason}'}',
          at: e.occurredAt, status: e.toStatus,
        ));
      }
    }
    final db = await _database;
    final encounters = await db.query(
      'encounters', where: 'patient_id = ?', whereArgs: [patientId],
    );
    for (final e in encounters) {
      events.add(ClinicalEvent(
        id: 'encounter-${e['id']}', patientId: patientId, kind: 'encounter',
        title: '${e['encounter_type']} encounter',
        detail: '${e['ward'] ?? '—'} · ${e['bed'] ?? '—'}',
        at: e['admitted_at'] as String? ?? '', status: e['status'] as String? ?? '',
      ));
    }
    events.sort((a, b) => b.at.compareTo(a.at));
    return events;
  }

  /// Counts that feed the clinical sections of the command center. All values
  /// come from durable rows, not from in-memory prototypes.
  Future<Map<String, int>> clinicalSummary() async {
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT
        (SELECT COUNT(*) FROM vitals) AS vitals,
        (SELECT COUNT(*) FROM clinical_notes WHERE status = 'signed') AS signed_notes,
        (SELECT COUNT(*) FROM clinical_notes WHERE status = 'draft') AS draft_notes,
        (SELECT COUNT(*) FROM problem_list WHERE status = 'active') AS active_problems,
        (SELECT COUNT(*) FROM documents) AS documents,
        (SELECT COUNT(*) FROM appointments WHERE status IN ('booked', 'checked_in')) AS upcoming_appointments,
        (SELECT COUNT(*) FROM queue_entries WHERE status IN ('waiting', 'called', 'in_progress')) AS active_queue,
        (SELECT COUNT(*) FROM consents WHERE granted = 1 AND withdrawn_at IS NULL) AS consents
    ''');
    final r = rows.first;
    return {
      for (final key in [
        'vitals', 'signed_notes', 'draft_notes', 'active_problems',
        'documents', 'upcoming_appointments', 'active_queue', 'consents',
      ])
        key: (r[key] as int?) ?? 0,
    };
  }

  Future<List<Patient>> patientsWithoutRecentNote({int hours = 24}) async {
    final db = await _database;
    final cutoff = DateTime.now().subtract(Duration(hours: hours)).toIso8601String();
    final rows = await db.rawQuery('''
      SELECT p.* FROM patients p
      WHERE p.merged_into IS NULL
        AND p.is_emergency = 0
        AND p.status = 'active'
        AND NOT EXISTS (
          SELECT 1 FROM clinical_notes n
          WHERE n.patient_id = p.id AND n.authored_at >= ?
        )
      ORDER BY p.last_name ASC, p.first_name ASC
    ''', [cutoff]);
    return rows.map(Patient.fromMap).toList();
  }

  Future<List<Patient>> patientsWithStaleVitals({int hours = 24}) async {
    final db = await _database;
    final cutoff = DateTime.now().subtract(Duration(hours: hours)).toIso8601String();
    final rows = await db.rawQuery('''
      SELECT p.* FROM patients p
      LEFT JOIN vitals v ON v.patient_id = p.id
        AND v.recorded_at = (SELECT MAX(recorded_at) FROM vitals WHERE patient_id = p.id)
      WHERE p.merged_into IS NULL
        AND p.is_emergency = 0
        AND p.status = 'active'
        AND (v.id IS NULL OR v.recorded_at < ?)
      ORDER BY p.last_name ASC, p.first_name ASC
    ''', [cutoff]);
    return rows.map(Patient.fromMap).toList();
  }

  /// Register an unidentified or emergency patient. No MRN is invented from
  /// guessed identity; the record is flagged for later conversion with a real
  /// name, date of birth and MRN once the patient can be identified.
  Future<Patient> registerEmergencyPatient({
    required String label,
    String? phone,
    String? notes,
    required String recordedBy,
  }) async {
    final cleanLabel = label.trim();
    if (cleanLabel.isEmpty) {
      throw StateError('An emergency label is required (e.g. "Unknown male, ED bay 2")');
    }
    final db = await _database;
    final now = _now();
    final id = 'p-em-${DateTime.now().microsecondsSinceEpoch}';
    final mrn = 'EM-${DateTime.now().millisecondsSinceEpoch.toRadixString(36).toUpperCase()}';
    final patient = Patient(
      id: id,
      mrn: mrn,
      firstName: cleanLabel,
      lastName: '(unidentified)',
      dateOfBirth: '1900-01-01',
      sex: 'U',
      phone: phone?.trim() ?? '',
      address: '',
      sensitivity: 'normal',
      status: 'active',
      isEmergency: true,
      version: 1,
      updatedAt: now,
    );
    await db.insert('patients', {
      ...patient.toMap(),
      'org_id': 'org-1',
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
    await appendAudit(
      actorId: recordedBy,
      actorName: recordedBy,
      action: 'patient.emergency.register',
      patientId: id,
      policyId: 'patient-identity',
      allowed: true,
      reason: cleanLabel,
      context: jsonEncode({'mrn': mrn, 'notes': notes ?? '', 'unidentified': true}),
    );
    return patient;
  }

  /// Convert an emergency/unidentified record into a fully identified patient
  /// once verification is possible. Identity fields are replaced by verified
  /// data, the emergency flag is cleared, and history is never discarded.
  /// A new MRN is assigned only when one was not already supplied.
  Future<Patient> convertEmergencyPatient({
    required String patientId,
    required String firstName,
    required String lastName,
    required String dateOfBirth,
    required String sex,
    String? phone,
    String? address,
    String? mrn,
    required String convertedBy,
  }) async {
    if (firstName.trim().isEmpty || lastName.trim().isEmpty) {
      throw StateError('Verified first and last name are required');
    }
    if (DateTime.tryParse(dateOfBirth) == null) {
      throw StateError('A valid date of birth is required');
    }
    final db = await _database;
    final existing = await patient(patientId);
    if (existing == null) throw StateError('Patient not found');
    if (!existing.isEmergency) {
      throw StateError('This record is not an emergency registration');
    }
    final finalMrn = (mrn == null || mrn.trim().isEmpty) ? await nextMrn() : mrn.trim();
    final now = _now();
    await db.update(
      'patients',
      {
        'first_name': firstName.trim(),
        'last_name': lastName.trim(),
        'date_of_birth': dateOfBirth,
        'sex': sex,
        'phone': phone?.trim() ?? existing.phone,
        'address': address?.trim() ?? existing.address,
        'mrn': finalMrn,
        'is_emergency': 0,
        'version': existing.version + 1,
        'updated_at': now,
      },
      where: 'id = ?',
      whereArgs: [patientId],
    );
    await appendAudit(
      actorId: convertedBy,
      actorName: convertedBy,
      action: 'patient.emergency.convert',
      patientId: patientId,
      policyId: 'patient-identity',
      allowed: true,
      reason: 'Emergency record converted to identified patient',
      context: jsonEncode({
        'previous_mrn': existing.mrn,
        'previous_label': existing.fullName,
        'new_mrn': finalMrn,
      }),
    );
    return (await patient(patientId))!;
  }

  /// Resolve a canonical patient for any id, following alias chains so a
  /// merged duplicate never dead-ends. Cycle-safe.
  Future<Patient?> resolvePatient(String idOrAlias) async {
    final db = await _database;
    var current = idOrAlias;
    final seen = <String>{};
    for (var i = 0; i < 16; i++) {
      if (!seen.add(current)) return null;
      final rows = await db.query('patients', where: 'id = ?', whereArgs: [current], limit: 1);
      if (rows.isEmpty) return null;
      final p = Patient.fromMap(rows.first);
      if (!p.isMerged) return p;
      final next = p.mergedInto!;
      current = next;
    }
    return null;
  }

  Future<List<PatientAlias>> aliasesFor(String canonicalPatientId) async {
    final db = await _database;
    final rows = await db.query(
      'patient_aliases',
      where: 'canonical_patient_id = ?',
      whereArgs: [canonicalPatientId],
      orderBy: 'merged_at DESC',
    );
    return rows.map(PatientAlias.fromMap).toList();
  }

  Future<List<MergeRecord>> mergeHistory({String? survivorId}) async {
    final db = await _database;
    final rows = await db.query(
      'merge_history',
      where: survivorId == null ? null : 'survivor_id = ?',
      whereArgs: survivorId == null ? null : [survivorId],
      orderBy: 'approved_at DESC',
    );
    return rows.map(MergeRecord.fromMap).toList();
  }

  /// Tables whose patient-owned rows follow the survivor after a merge.
  static const List<String> _mergeScopedTables = [
    'allergies',
    'vitals',
    'clinical_notes',
    'problem_list',
    'documents',
    'care_plans', 'care_plan_goals', 'care_plan_interventions',
    'care_plan_status_history', 'programme_enrolments',
    'lab_specimens', 'specimen_events',
    'vault_events',
    'appointments',
    'queue_entries',
    'consents',
    'patient_identifiers',
    'encounters',
    'orders',
    'medication_administrations',
    'lab_results',
    'claims',
    'charges',
  ];

  /// Justified, non-destructive duplicate merge. The survivor keeps its MRN
  /// and identity; the absorbed record remains in `patients` with
  /// `merged_into` pointing at the survivor, every patient-scoped row is
  /// re-parented inside one transaction, and the reviewer/reason/counts are
  /// written to merge_history plus the audit chain. No row is deleted.
  Future<MergeOutcome> mergePatients({
    required String survivorId,
    required String absorbedId,
    required String reason,
    required String reviewer,
  }) async {
    if (survivorId == absorbedId) {
      throw StateError('A record cannot be merged into itself');
    }
    if (reason.trim().length < 10) {
      throw StateError('A merge reason of at least 10 characters is required');
    }
    if (reviewer.trim().isEmpty) {
      throw StateError('A named reviewer is required');
    }
    final db = await _database;
    final survivor = await resolvePatient(survivorId);
    final absorbed = await patient(absorbedId);
    if (survivor == null) throw StateError('Survivor record not found');
    if (survivor.isMerged) {
      throw StateError('A merged record cannot be a merge survivor; resolve to its canonical record');
    }
    if (absorbed == null) throw StateError('Absorbed record not found');
    if (absorbed.isMerged) {
      throw StateError('That record has already been merged');
    }
    if (absorbed.isEmergency) {
      throw StateError('Convert the emergency record before merging it');
    }
    if (survivor.isEmergency) {
      throw StateError('An unidentified emergency record cannot be a merge survivor');
    }

    final now = _now();
    final mergeId = 'mh-${DateTime.now().microsecondsSinceEpoch}';
    final counts = <String, int>{};
    var totalMoved = 0;
    await db.transaction((txn) async {
      for (final table in _mergeScopedTables) {
        final updated = await txn.update(
          table,
          {'patient_id': survivor.id, 'updated_at': now},
          where: 'patient_id = ?',
          whereArgs: [absorbedId],
        );
        counts[table] = updated;
        totalMoved += updated;
      }
      await txn.update(
        'patients',
        {
          'merged_into': survivor.id,
          'status': 'merged',
          'phone': '',
          'address': '',
          'version': absorbed.version + 1,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [absorbedId],
      );
      // Any alias that pointed at the absorbed row now resolves to the survivor.
      await txn.update(
        'patient_aliases',
        {'canonical_patient_id': survivor.id, 'updated_at': now},
        where: 'canonical_patient_id = ?',
        whereArgs: [absorbedId],
      );
      await txn.insert('patient_aliases', {
        'id': 'pa-${DateTime.now().microsecondsSinceEpoch}',
        'org_id': 'org-1',
        'alias_patient_id': absorbedId,
        'canonical_patient_id': survivor.id,
        'alias_mrn': absorbed.mrn,
        'alias_name': absorbed.fullName,
        'reason': reason.trim(),
        'merged_by': reviewer.trim(),
        'merged_at': now,
        'version': 1,
        'created_at': now,
        'updated_at': now,
        'origin_node': 'WS-04',
      });
      await txn.insert('merge_history', {
        'id': mergeId,
        'org_id': 'org-1',
        'survivor_id': survivor.id,
        'absorbed_id': absorbedId,
        'survivor_mrn': survivor.mrn,
        'absorbed_mrn': absorbed.mrn,
        'reason': reason.trim(),
        'reviewer': reviewer.trim(),
        'approved_at': now,
        'moved_counts': jsonEncode({...counts, 'total': totalMoved}),
        'version': 1,
        'created_at': now,
        'updated_at': now,
        'origin_node': 'WS-04',
      });
      await txn.update(
        'patients',
        {'version': survivor.version + 1, 'updated_at': now},
        where: 'id = ?',
        whereArgs: [survivor.id],
      );
    });

    try {
      await appendAudit(
        actorId: reviewer.trim(),
        actorName: reviewer.trim(),
        action: 'patient.merge',
        patientId: survivor.id,
        policyId: 'patient-identity',
        allowed: true,
        reason: reason.trim(),
        context: jsonEncode({
          'merge_id': mergeId,
          'survivor_id': survivor.id,
          'absorbed_id': absorbedId,
          'absorbed_mrn': absorbed.mrn,
          'moved': counts,
        }),
      );
    } catch (_) {
      // The merge transaction already committed with its own reviewer record.
    }
    return MergeOutcome(
      mergeId: mergeId,
      survivorId: survivor.id,
      absorbedId: absorbedId,
      movedCounts: {...counts, 'total': totalMoved},
    );
  }

  // --------------------------------------------------------------- analytics
  Future<int> count(String table, {String? where, List<Object?>? args}) async {
    final db = await _database;
    final r = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM $table${where != null ? ' WHERE $where' : ''}',
      args,
    );
    return (r.first['c'] as int?) ?? 0;
  }

  // ------------------------------------------------------------------- ADT
  Future<List<Encounter>> activeEncounters() async {
    final db = await _database;
    final rows = await db.query('encounters', where: "status = 'active'", orderBy: 'admitted_at DESC');
    return rows.map(Encounter.fromMap).toList();
  }

  Future<List<EncounterView>> activeEncounterViews() async {
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT e.*, p.first_name || ' ' || p.last_name AS patient_name, p.mrn
      FROM encounters e
      LEFT JOIN patients p ON p.id = e.patient_id
      WHERE e.status = 'active'
      ORDER BY e.admitted_at DESC
    ''');
    return rows.map(EncounterView.fromMap).toList();
  }

  Future<List<Encounter>> allEncounters() async {
    final db = await _database;
    final rows = await db.query('encounters', orderBy: 'admitted_at DESC');
    return rows.map(Encounter.fromMap).toList();
  }

  Future<List<Bed>> beds() async {
    final db = await _database;
    final rows = await db.query('beds', orderBy: 'ward ASC, label ASC');
    return rows.map(Bed.fromMap).toList();
  }

  /// Beds joined with patient + encounter details for the bed board table.
  Future<List<BedView>> bedViews() async {
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT b.id, b.ward, b.label, b.status, b.patient_id, b.encounter_id,
             p.first_name || ' ' || p.last_name AS patient_name,
             p.mrn, e.encounter_type, e.admitted_at
      FROM beds b
      LEFT JOIN patients p ON p.id = b.patient_id
      LEFT JOIN encounters e ON e.id = b.encounter_id
      ORDER BY b.ward ASC, b.label ASC
    ''');
    return rows.map(BedView.fromMap).toList();
  }

  /// Beds belonging to a configured ward/unit, with their current occupant.
  /// The unit is the authoritative key; the legacy ward label is display only.
  Future<List<BedView>> bedsForUnit(String unitId) async {
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT b.id, b.ward, b.label, b.status, b.patient_id, b.encounter_id,
             p.first_name || ' ' || p.last_name AS patient_name,
             p.mrn, e.encounter_type, e.admitted_at
      FROM beds b
      LEFT JOIN patients p ON p.id = b.patient_id
      LEFT JOIN encounters e ON e.id = b.encounter_id
      WHERE b.unit_id = ?
      ORDER BY b.label ASC
    ''', [unitId]);
    return rows.map(BedView.fromMap).toList();
  }

  /// Seed beds (24 across Medical/Surgical) if none exist.
  Future<void> seedBeds() async {
    final db = await _database;
    if ((await db.query('beds', limit: 1)).isNotEmpty) return;
    final now = _now();
    final batch = db.batch();
    final occupied = {
      'M-04': ['p-102', 'e-1'], 'M-11': ['p-118', 'e-2'], 'M-09': ['p-204', 'e-3'],
      'M-07': ['p-256', 'e-5'], 'S-02': ['p-278', 'e-6'], 'M-12': ['p-322', 'e-8'],
    };
    for (final ward in ['Medical', 'Surgical']) {
      final prefix = ward == 'Medical' ? 'M' : 'S';
      for (var i = 1; i <= 12; i++) {
        final label = '$prefix-${i.toString().padLeft(2, '0')}';
        final occ = occupied[label];
        batch.insert('beds', {
          'id': 'bed-$label',
          'org_id': 'org-1',
          'facility_id': 'fac-a',
          'ward': ward,
          'label': label,
          'status': occ == null ? 'free' : 'occupied',
          'patient_id': occ?[0],
          'encounter_id': occ?[1],
          'created_at': now,
          'updated_at': now,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    }
    await batch.commit(noResult: true);
  }

  /// Admit a patient to a bed: create encounter + mark bed occupied.
  Future<void> admit({
    required String patientId,
    required String ward,
    required String bedLabel,
    String encounterType = 'inpatient',
  }) async {
    final db = await _database;
    final now = _now();
    final bedRows = await db.query('beds', where: 'label = ?', whereArgs: [bedLabel], limit: 1);
    if (bedRows.isEmpty) throw Exception('Bed $bedLabel does not exist');
    final bed = bedRows.first;
    if (bed['status'] == 'occupied') throw Exception('Bed $bedLabel is already occupied');
    final eid = 'e-${DateTime.now().millisecondsSinceEpoch}';
    await db.transaction((txn) async {
      await txn.insert('encounters', {
        'id': eid, 'org_id': 'org-1', 'facility_id': 'fac-a', 'patient_id': patientId,
        'encounter_type': encounterType, 'status': 'active', 'ward': ward, 'bed': bedLabel,
        'admitted_at': now, 'attending_id': 'u-doc-a', 'version': 1,
        'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      });
      await txn.update('beds', {
        'status': 'occupied', 'patient_id': patientId, 'encounter_id': eid, 'updated_at': now,
      }, where: 'id = ?', whereArgs: [bed['id']]);
    });
  }

  /// Discharge an encounter and free its bed.
  Future<void> discharge(String encounterId) async {
    final db = await _database;
    final now = _now();
    final rows = await db.query('encounters', where: 'id = ?', whereArgs: [encounterId], limit: 1);
    if (rows.isEmpty) return;
    final enc = rows.first;
    await db.transaction((txn) async {
      await txn.update('encounters', {
        'status': 'discharged', 'discharged_at': now, 'updated_at': now,
        'version': ((enc['version'] as int?) ?? 1) + 1,
      }, where: 'id = ?', whereArgs: [encounterId]);
      if (enc['bed'] != null) {
        final bedRows = await txn.query('beds', where: 'label = ?', whereArgs: [enc['bed']], limit: 1);
        if (bedRows.isNotEmpty) {
          await txn.update('beds', {
            'status': 'cleaning', 'patient_id': null, 'encounter_id': null, 'updated_at': now,
          }, where: 'id = ?', whereArgs: [bedRows.first['id']]);
        }
      }
    });
  }

  /// Transfer an encounter to another bed.
  Future<void> transfer(String encounterId, String newBedLabel) async {
    final db = await _database;
    final now = _now();
    final encRows = await db.query('encounters', where: 'id = ?', whereArgs: [encounterId], limit: 1);
    if (encRows.isEmpty) return;
    final enc = encRows.first;
    final newBed = await db.query('beds', where: 'label = ?', whereArgs: [newBedLabel], limit: 1);
    if (newBed.isEmpty || newBed.first['status'] == 'occupied') {
      throw Exception('Bed $newBedLabel is unavailable');
    }
    await db.transaction((txn) async {
      if (enc['bed'] != null) {
        final oldBed = await txn.query('beds', where: 'label = ?', whereArgs: [enc['bed']], limit: 1);
        if (oldBed.isNotEmpty) {
          await txn.update('beds', {
            'status': 'cleaning', 'patient_id': null, 'encounter_id': null, 'updated_at': now,
          }, where: 'id = ?', whereArgs: [oldBed.first['id']]);
        }
      }
      await txn.update('encounters', {
        'ward': newBed.first['ward'], 'bed': newBedLabel, 'updated_at': now,
        'version': ((enc['version'] as int?) ?? 1) + 1,
      }, where: 'id = ?', whereArgs: [encounterId]);
      await txn.update('beds', {
        'status': 'occupied', 'patient_id': enc['patient_id'], 'encounter_id': encounterId, 'updated_at': now,
      }, where: 'id = ?', whereArgs: [newBed.first['id']]);
    });
  }

  /// Mark a bed as available again after cleaning.
  Future<void> releaseBed(String bedId) async {
    final db = await _database;
    await db.update('beds', {
      'status': 'free', 'patient_id': null, 'encounter_id': null, 'updated_at': _now(),
    }, where: 'id = ?', whereArgs: [bedId]);
  }

  Future<List<LabResult>> criticalResults() async {
    final db = await _database;
    final rows = await db.query('lab_results', where: "flag = 'critical'", orderBy: 'resulted_at DESC');
    return rows.map(LabResult.fromMap).toList();
  }

  Future<List<LabResult>> resultsFor(String patientId) async {
    final db = await _database;
    final rows = await db.query('lab_results', where: 'patient_id = ?', whereArgs: [patientId]);
    return rows.map(LabResult.fromMap).toList();
  }

  /// Results joined with patient identity for the worklist.
  Future<List<LabResultView>> labResultViews() async {
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT r.id, r.patient_id, r.test_code, r.test_name, r.value, r.unit,
             r.reference_range, r.flag, r.status, r.amended_from,
             r.amendment_reason, r.resulted_at,
             p.first_name || ' ' || p.last_name AS patient_name, p.mrn
      FROM lab_results r
      LEFT JOIN patients p ON p.id = r.patient_id
      ORDER BY
        CASE r.flag WHEN 'critical' THEN 0 WHEN 'high' THEN 1 WHEN 'low' THEN 2 ELSE 3 END,
        r.resulted_at DESC
    ''');
    return rows.map(LabResultView.fromMap).toList();
  }

  /// File a new result.
  Future<void> createResult({
    required String patientId,
    required String testCode,
    required String testName,
    required String value,
    required String unit,
    String referenceRange = '',
    required String flag,
  }) async {
    final db = await _database;
    final now = _now();
    await db.insert('lab_results', {
      'id': 'r-${DateTime.now().microsecondsSinceEpoch}',
      'org_id': 'org-1',
      'patient_id': patientId,
      'test_code': testCode,
      'test_name': testName,
      'value': value,
      'unit': unit,
      'reference_range': referenceRange,
      'flag': flag,
      'status': 'final',
      'resulted_by': 'u-lab-a',
      'resulted_at': now,
      'version': 1,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
  }

  /// Amend a result. This never overwrites the original: it inserts a new row
  /// that references the original (`amended_from`) and marks the original with
  /// status `amended`, preserving the full audit trail.
  Future<void> amendResult({
    required String originalId,
    required String newValue,
    required String reason,
  }) async {
    final db = await _database;
    final rows = await db.query('lab_results',
        where: 'id = ?', whereArgs: [originalId], limit: 1);
    if (rows.isEmpty) return;
    final original = rows.first;
    final now = _now();
    await db.transaction((txn) async {
      // Mark the original as amended — keep its value intact.
      await txn.update('lab_results', {
        'status': 'amended',
        'updated_at': now,
        'version': ((original['version'] as int?) ?? 1) + 1,
      }, where: 'id = ?', whereArgs: [originalId]);
      // Insert a correction row linked to the original.
      await txn.insert('lab_results', {
        'id': 'r-${DateTime.now().microsecondsSinceEpoch}',
        'org_id': 'org-1',
        'patient_id': original['patient_id'],
        'test_code': original['test_code'],
        'test_name': original['test_name'],
        'value': newValue,
        'unit': original['unit'],
        'reference_range': original['reference_range'],
        'flag': original['flag'],
        'status': 'corrected',
        'amended_from': originalId,
        'amendment_reason': reason,
        'resulted_by': 'u-lab-a',
        'resulted_at': now,
        'version': 1,
        'created_at': now,
        'updated_at': now,
        'origin_node': 'WS-04',
      });
    });
  }

  /// Acknowledge a critical result (records who cleared the callback).
  Future<void> acknowledgeResult(String resultId) async {
    final db = await _database;
    final rows = await db.query('lab_results',
        where: 'id = ?', whereArgs: [resultId], limit: 1);
    if (rows.isEmpty) return;
    await db.update('lab_results', {
      'status': 'acknowledged',
      'updated_at': _now(),
      'version': ((rows.first['version'] as int?) ?? 1) + 1,
    }, where: 'id = ?', whereArgs: [resultId]);
  }

  Future<List<Order>> ordersFor(String patientId) async {
    final db = await _database;
    final rows = await db.query('orders', where: 'patient_id = ?', whereArgs: [patientId]);
    return rows.map(Order.fromMap).toList();
  }

  Future<List<Order>> pendingOrders() async {
    final db = await _database;
    final rows = await db.query('orders', where: "status = 'pending'", orderBy: 'ordered_at DESC');
    return rows.map(Order.fromMap).toList();
  }

  /// Orders joined with patient identity for the CPOE worklist.
  Future<List<OrderView>> orderViews() async {
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT o.id, o.patient_id, o.name, o.order_type, o.priority, o.status,
             o.ordered_at, o.details,
             p.first_name || ' ' || p.last_name AS patient_name, p.mrn
      FROM orders o
      LEFT JOIN patients p ON p.id = o.patient_id
      ORDER BY
        CASE o.status WHEN 'pending' THEN 0 WHEN 'in_progress' THEN 1 ELSE 2 END,
        CASE o.priority WHEN 'urgent' THEN 0 WHEN 'routine' THEN 1 ELSE 2 END,
        o.ordered_at DESC
    ''');
    return rows.map(OrderView.fromMap).toList();
  }

  /// Create an order. `orders` is append-only in intent; status changes are
  /// updates with a version bump, never deletes.
  Future<void> createOrder({
    required String patientId,
    required String name,
    required String type,
    required String priority,
    String? details,
    String? encounterId,
  }) async {
    final db = await _database;
    final now = _now();
    await db.insert('orders', {
      'id': 'o-${DateTime.now().microsecondsSinceEpoch}',
      'org_id': 'org-1',
      'patient_id': patientId,
      'encounter_id': encounterId,
      'order_type': type,
      'name': name,
      'details': details,
      'priority': priority,
      'status': 'pending',
      'ordered_by': 'u-doc-a',
      'ordered_at': now,
      'version': 1,
      'created_at': now,
      'updated_at': now,
      'origin_node': 'WS-04',
    });
  }

  /// Advance an order through: pending -> in_progress -> completed, or cancel.
  Future<void> setOrderStatus(String orderId, String status) async {
    final db = await _database;
    final rows = await db.query('orders', where: 'id = ?', whereArgs: [orderId], limit: 1);
    if (rows.isEmpty) return;
    final order = rows.first;
    final now = _now();
    await db.update('orders', {
      'status': status,
      'completed_at': (status == 'completed' || status == 'cancelled') ? now : null,
      'updated_at': now,
      'version': ((order['version'] as int?) ?? 1) + 1,
    }, where: 'id = ?', whereArgs: [orderId]);
  }

  // -------------------------------------------------- medication administration
  Future<List<MedView>> medViews() async {
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT m.id, m.patient_id, m.medication, m.dose, m.route,
             m.scheduled_at, m.given_at, m.given_by, m.status,
             p.first_name || ' ' || p.last_name AS patient_name, p.mrn
      FROM medication_administrations m
      LEFT JOIN patients p ON p.id = m.patient_id
      ORDER BY
        CASE m.status WHEN 'due' THEN 0 WHEN 'in_progress' THEN 1 ELSE 2 END,
        m.scheduled_at ASC
    ''');
    return rows.map(MedView.fromMap).toList();
  }

  /// Record administration with the five rights verified.
  /// `rights` is an audit record of the checks the nurse confirmed.
  Future<void> recordAdministration(String medId, Map<String, bool> rights) async {
    final db = await _database;
    final rows = await db.query('medication_administrations',
        where: 'id = ?', whereArgs: [medId], limit: 1);
    if (rows.isEmpty) return;
    final med = rows.first;
    final now = _now();
    final allVerified = rights.values.every((v) => v);
    if (!allVerified) {
      throw Exception('All five rights must be verified before administration');
    }
    await db.update('medication_administrations', {
      'status': 'given',
      'given_at': now,
      'given_by': 'u-nurse-a',
      'updated_at': now,
      'version': ((med['version'] as int?) ?? 1) + 1,
    }, where: 'id = ?', whereArgs: [medId]);
  }

  Future<void> setMedStatus(String medId, String status) async {
    final db = await _database;
    final rows = await db.query('medication_administrations',
        where: 'id = ?', whereArgs: [medId], limit: 1);
    if (rows.isEmpty) return;
    final med = rows.first;
    await db.update('medication_administrations', {
      'status': status,
      'updated_at': _now(),
      'version': ((med['version'] as int?) ?? 1) + 1,
    }, where: 'id = ?', whereArgs: [medId]);
  }

  // --------------------------------------------------------- billing & claims
  Future<List<Claim>> claims() async {
    final db = await _database;
    final rows = await db.query('claims', orderBy: 'claim_number DESC');
    return rows.map(Claim.fromMap).toList();
  }

  Future<Claim?> claim(String id) async {
    final db = await _database;
    final rows = await db.query('claims', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : Claim.fromMap(rows.first);
  }

  /// Claims joined with patient identity and line-item counts for the worklist.
  /// `pending` is a legacy seed state that feeds into `submitted`.
  Future<List<ClaimView>> claimViews() async {
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT c.id, c.patient_id, c.claim_number, c.scheme, c.bill_type,
             c.payer_member_id, c.amount, c.currency, c.status, c.submitted_at,
             c.approved_amount, c.rejection_reason,
             p.first_name || ' ' || p.last_name AS patient_name, p.mrn,
             (SELECT COUNT(*) FROM charges ch WHERE ch.claim_id = c.id) AS item_count
      FROM claims c
      LEFT JOIN patients p ON p.id = c.patient_id
      ORDER BY
        CASE c.status WHEN 'draft' THEN 0 WHEN 'pending' THEN 1
             WHEN 'submitted' THEN 2 WHEN 'approved' THEN 3
             WHEN 'rejected' THEN 4 ELSE 5 END,
        c.claim_number DESC
    ''');
    return rows.map(ClaimView.fromMap).toList();
  }

  /// Charge lines. Omit `status` for all lines; pass 'captured' for unbilled.
  Future<List<Charge>> charges({String? patientId, String? claimId, String? status}) async {
    final db = await _database;
    final where = <String>[];
    final args = <Object?>[];
    if (patientId != null) { where.add('patient_id = ?'); args.add(patientId); }
    if (claimId != null) { where.add('claim_id = ?'); args.add(claimId); }
    if (status != null) { where.add('status = ?'); args.add(status); }
    final rows = await db.query(
      'charges',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: where.isEmpty ? null : args,
      orderBy: 'created_at DESC',
    );
    return rows.map(Charge.fromMap).toList();
  }

  /// Capture a charge. Amount is computed here, not trusted from the form.
  Future<Charge> createCharge({
    required String patientId,
    required String serviceCode,
    required String serviceName,
    required String category,
    required double quantity,
    required double unitPrice,
    String? encounterId,
  }) async {
    if (quantity <= 0 || unitPrice < 0) {
      throw Exception('Quantity must be positive and unit price non-negative');
    }
    final db = await _database;
    final now = _now();
    final id = 'ch-${DateTime.now().microsecondsSinceEpoch}';
    final amount = (quantity * unitPrice * 100).roundToDouble() / 100;
    await db.insert('charges', {
      'id': id, 'org_id': 'org-1', 'patient_id': patientId,
      'encounter_id': encounterId, 'claim_id': null,
      'service_code': serviceCode.trim(), 'service_name': serviceName.trim(),
      'category': category, 'quantity': quantity, 'unit_price': unitPrice,
      'amount': amount, 'status': 'captured', 'captured_by': 'u-billing',
      'version': 1, 'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
    });
    final rows = await db.query('charges', where: 'id = ?', whereArgs: [id], limit: 1);
    return Charge.fromMap(rows.first);
  }

  /// Group unbilled charges into a draft claim. This is the only way a claim
  /// acquires line items — amounts are summed from the captured charges, never
  /// entered by hand.
  Future<String> createClaimFromCharges({
    required String patientId,
    required String scheme,
    required List<String> chargeIds,
    String? payerMemberId,
    String? diagnosisCodes,
    String? serviceCodes,
    String? encounterId,
  }) async {
    if (chargeIds.isEmpty) throw Exception('Select at least one charge');
    final db = await _database;
    final placeholders = List.filled(chargeIds.length, '?').join(',');
    final rows = await db.rawQuery(
      'SELECT * FROM charges WHERE id IN ($placeholders)', chargeIds,
    );
    if (rows.length != chargeIds.length) {
      throw Exception('One or more charges were not found');
    }
    for (final r in rows) {
      if (r['patient_id'] != patientId) {
        throw Exception('Charge ${r['id']} belongs to a different patient');
      }
      if (r['status'] != 'captured') {
        throw Exception('Charge ${r['id']} is already billed or void');
      }
    }
    final total = rows.fold<double>(
      0, (sum, r) => sum + (r['amount'] as num).toDouble(),
    );
    final now = _now();
    final micros = DateTime.now().microsecondsSinceEpoch;
    final id = 'c-$micros';
    final number = 'CLM-${DateTime.now().year}-${(micros % 1000000).toString().padLeft(6, '0')}';
    final billType = scheme == 'NHIA' ? 'insurance' : (scheme == 'Cash' ? 'cash' : 'private');
    await db.transaction((txn) async {
      await txn.insert('claims', {
        'id': id, 'org_id': 'org-1', 'facility_id': 'fac-a', 'patient_id': patientId,
        'encounter_id': encounterId, 'claim_number': number, 'scheme': scheme,
        'bill_type': billType,
        'payer_member_id': payerMemberId?.trim().isEmpty == true ? null : payerMemberId?.trim(),
        'provider_code': 'GHS-NHIA-0421',
        'diagnosis_codes': diagnosisCodes?.trim().isEmpty == true ? null : diagnosisCodes?.trim(),
        'service_codes': serviceCodes?.trim().isEmpty == true ? null : serviceCodes?.trim(),
        'amount': (total * 100).roundToDouble() / 100, 'currency': 'GHS',
        'status': 'draft',
        'version': 1, 'created_at': now, 'updated_at': now, 'origin_node': 'WS-04',
      });
      for (final r in rows) {
        await txn.update('charges', {
          'claim_id': id, 'status': 'billed', 'updated_at': now,
          'version': ((r['version'] as int?) ?? 1) + 1,
        }, where: 'id = ?', whereArgs: [r['id']]);
      }
    });
    return id;
  }

  /// Claim state machine. Every step is versioned and timestamped; rejecting a
  /// claim requires a reason, and a paid claim is terminal.
  static const Map<String, List<String>> claimTransitions = {
    'draft': ['submitted'],
    'pending': ['submitted'], // legacy seed state
    'submitted': ['approved', 'rejected'],
    'rejected': ['draft'],
    'approved': ['paid'],
    'paid': [],
  };

  Future<void> setClaimStatus(
    String claimId,
    String status, {
    String? reason,
    double? approvedAmount,
  }) async {
    final db = await _database;
    final rows = await db.query('claims', where: 'id = ?', whereArgs: [claimId], limit: 1);
    if (rows.isEmpty) return;
    final claim = rows.first;
    final current = claim['status'] as String;
    if (!(claimTransitions[current] ?? const <String>[]).contains(status)) {
      throw Exception('Cannot move claim from $current to $status');
    }
    if (status == 'rejected' && (reason == null || reason.trim().isEmpty)) {
      throw Exception('A rejection reason is required');
    }
    final now = _now();
    await db.update('claims', {
      'status': status,
      'submitted_at': status == 'submitted' ? now : claim['submitted_at'],
      'approved_amount': status == 'approved'
          ? (approvedAmount ?? (claim['amount'] as num).toDouble())
          : claim['approved_amount'],
      'rejection_reason': status == 'rejected' ? reason!.trim() : claim['rejection_reason'],
      'paid_at': status == 'paid' ? now : claim['paid_at'],
      'updated_at': now,
      'version': ((claim['version'] as int?) ?? 1) + 1,
    }, where: 'id = ?', whereArgs: [claimId]);
  }

  /// Billed total and the still-unpaid portion. Cash/private claims are billed
  /// the same way as insurance claims but reported separately in the UI.
  Future<Map<String, double>> claimsTotals() async {
    final db = await _database;
    final rows = await db.rawQuery(
      'SELECT status, SUM(amount) AS total FROM claims GROUP BY status',
    );
    var billed = 0.0;
    var outstanding = 0.0;
    for (final r in rows) {
      final amount = (r['total'] as num?)?.toDouble() ?? 0;
      billed += amount;
      if (r['status'] != 'paid') outstanding += amount;
    }
    return {
      'billed': (billed * 100).roundToDouble() / 100,
      'outstanding': (outstanding * 100).roundToDouble() / 100,
    };
  }

  Future<Map<String, double>> claimsByScheme() async {
    final db = await _database;
    final rows = await db.rawQuery(
      'SELECT scheme, SUM(amount) AS total FROM claims GROUP BY scheme',
    );
    return {
      for (final r in rows)
        r['scheme'] as String: ((r['total'] as num?)?.toDouble() ?? 0)
    };
  }

  /// Build the NHIA/NHIS batch payload. No network call happens here — export
  /// is a local, inspectable artifact that sync can later hand to the portal.
  Future<Map<String, dynamic>> exportClaims({String? status, String? claimId}) async {
    final db = await _database;
    final conditions = <String>[];
    final args = <Object?>[];
    if (status != null) {
      conditions.add('c.status = ?');
      args.add(status);
    }
    if (claimId != null) {
      conditions.add('c.id = ?');
      args.add(claimId);
    }
    final where = conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}';
    final rows = await db.rawQuery('''
      SELECT c.*, p.mrn, p.first_name || ' ' || p.last_name AS patient_name
      FROM claims c
      LEFT JOIN patients p ON p.id = c.patient_id
      $where
      ORDER BY c.claim_number ASC
    ''', args);
    final exported = <Map<String, dynamic>>[];
    for (final r in rows) {
      final lines = await db.query(
        'charges', where: 'claim_id = ?', whereArgs: [r['id']],
        orderBy: 'service_code ASC',
      );
      exported.add({
        'claim_number': r['claim_number'],
        'member_id': r['payer_member_id'],
        'provider_code': r['provider_code'],
        'patient_mrn': r['mrn'],
        'patient_name': r['patient_name'],
        'scheme': r['scheme'],
        'bill_type': r['bill_type'],
        'diagnosis_codes': r['diagnosis_codes'],
        'claim_amount': r['amount'],
        'currency': r['currency'],
        'status': r['status'],
        'submitted_at': r['submitted_at'],
        'line_items': [
          for (final l in lines)
            {
              'code': l['service_code'],
              'description': l['service_name'],
              'quantity': l['quantity'],
              'unit_price': l['unit_price'],
              'amount': l['amount'],
            },
        ],
      });
    }
    return {
      'format': 'klonn-nhia-claim-batch/1',
      'generated_at': _now(),
      'facility_code': 'GHS-NHIA-0421',
      'currency': 'GHS',
      'claim_count': exported.length,
      'total_amount': exported.fold<double>(
        0, (sum, c) => sum + (c['claim_amount'] as num).toDouble(),
      ),
      'claims': exported,
    };
  }

  Future<double> totalClaimsAmount() async {
    final totals = await claimsTotals();
    return totals['billed'] ?? 0;
  }

  Future<Map<String, int>> claimsByStatus() async {
    final db = await _database;
    final rows = await db.rawQuery('SELECT status, COUNT(*) AS c FROM claims GROUP BY status');
    return {for (final r in rows) r['status'] as String: (r['c'] as int?) ?? 0};
  }

  Future<Map<String, int>> resultsByFlag() async {
    final db = await _database;
    final rows = await db.rawQuery('SELECT flag, COUNT(*) AS c FROM lab_results GROUP BY flag');
    return {for (final r in rows) r['flag'] as String: (r['c'] as int?) ?? 0};
  }

  Future<Map<String, int>> ordersByType() async {
    final db = await _database;
    final rows = await db.rawQuery('SELECT order_type, COUNT(*) AS c FROM orders GROUP BY order_type');
    return {for (final r in rows) r['order_type'] as String: (r['c'] as int?) ?? 0};
  }

  // --------------------------------------------------- facility rules (authz)
  Future<List<FacilityRule>> facilityRules() async {
    final db = await _database;
    final rows = await db.query(
      'facility_rules',
      orderBy: "critical DESC, CASE effect WHEN 'forbid' THEN 0 ELSE 1 END, id ASC",
    );
    return rows.map(FacilityRule.fromMap).toList();
  }

  /// Only non-critical permits may be disabled. Filtering here as well as in
  /// the engine is defence in depth: a direct database write cannot relax a
  /// safety forbid by flipping `enabled`.
  Future<Set<String>> disabledPolicyIds() async {
    final rules = await facilityRules();
    return <String>{
      for (final r in rules)
        if (!r.enabled && !r.critical) r.policyId,
    };
  }

  Future<void> setFacilityRuleEnabled(String id, bool enabled) async {
    final db = await _database;
    final rows = await db.query(
      'facility_rules',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) throw StateError('Rule not found: $id');
    final row = rows.first;
    if ((row['critical'] as int) == 1) {
      throw StateError('Critical safety rules cannot be disabled');
    }
    await db.update(
      'facility_rules',
      {
        'enabled': enabled ? 1 : 0,
        'version': ((row['version'] as int?) ?? 1) + 1,
        'updated_at': _now(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // -------------------------------------------------------- backup and restore
  static const String backupFormat = 'klonn-backup/1';
  static const List<String> _backupTables = [
    'organizations', 'facilities', 'staff', 'users', 'entitlement',
    'patients', 'allergies', 'vitals', 'clinical_notes', 'problem_list',
    'documents', 'care_plans', 'care_plan_goals', 'care_plan_interventions',
    'care_plan_status_history', 'programme_enrolments',
    'lab_specimens', 'specimen_events', 'accession_sequence',
    'vault_config', 'vault_events',
    'formulary_items', 'grn_sequence', 'stock_batches', 'goods_receipts',
    'dispensations', 'stock_events', 'controlled_drug_register',
    'nursing_dose_events', 'iv_records', 'nursing_notes', 'shift_handovers',
    'risk_assessments', 'fluid_balance',
    'medication_orders', 'medication_order_events', 'order_sets',
    'order_set_items', 'interaction_rules',
    'appointments', 'queue_entries', 'consents',
    'patient_identifiers', 'patient_aliases', 'merge_history',
    'beds', 'encounters', 'orders',
    'medication_administrations', 'lab_results', 'claims', 'charges',
    'conflict_cases', 'facility_rules', 'outbox', 'nodes', 'audit_log',
    'preferences',
  ];

  String _backupBody(Map<String, dynamic> payload) => jsonEncode({
        'schema_version': payload['schema_version'],
        'tables': payload['tables'],
      });

  Future<Map<String, dynamic>> createBackup({
    String label = 'manual',
  }) async {
    final db = await _database;
    final tables = <String, List<Map<String, dynamic>>>{};
    for (final table in _backupTables) {
      tables[table] = (await db.query(table))
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    }
    final payload = <String, dynamic>{
      'format': backupFormat,
      'created_at': _now(),
      'origin_node': 'WS-04',
      'label': label,
      'schema_version': AppDatabase.schemaVersion,
      'tables': tables,
    };
    payload['hash'] = sha256
        .convert(utf8.encode(_backupBody(payload)))
        .toString();
    return payload;
  }

  BackupReport verifyBackup(Map<String, dynamic> payload) {
    if (payload['format'] != backupFormat) {
      return const BackupReport(
          valid: false, detail: 'Unrecognised backup format');
    }
    final version = (payload['schema_version'] as int?) ?? 0;
    if (version > AppDatabase.schemaVersion) {
      return BackupReport(
        valid: false,
        detail: 'Backup schema $version is newer than this app',
        schemaVersion: version,
      );
    }
    final expected = sha256.convert(utf8.encode(_backupBody(payload))).toString();
    final matches = expected == payload['hash'];
    final tables = payload['tables'];
    if (tables is! Map<String, dynamic>) {
      return const BackupReport(valid: false, detail: 'Missing table payload');
    }
    var rows = 0;
    for (final value in tables.values) {
      if (value is List) rows += value.length;
    }
    return BackupReport(
      valid: matches,
      detail: matches
          ? 'Integrity verified — $rows rows across ${tables.length} tables'
          : 'Hash mismatch — the snapshot may have been altered',
      tableCount: tables.length,
      rowCount: rows,
      hashMatches: matches,
      schemaVersion: version,
    );
  }

  /// A real restore is destructive, so it requires an explicit opt-in. The
  /// default is a dry run that verifies and reports without changing a row.
  Future<BackupReport> restoreBackup(
    Map<String, dynamic> payload, {
    bool dryRun = true,
    bool allowOverwrite = false,
    bool preBackup = true,
  }) async {
    final report = verifyBackup(payload);
    if (!report.valid) return report;
    if (dryRun) {
      return BackupReport(
        valid: true,
        detail: 'Restore drill passed — ${report.rowCount} rows would be '
            'restored across ${report.tableCount} tables. No changes made.',
        tableCount: report.tableCount,
        rowCount: report.rowCount,
        hashMatches: true,
        schemaVersion: report.schemaVersion,
      );
    }
    if (!allowOverwrite) {
      throw StateError('Restore requires explicit overwrite consent');
    }
    // Always take a pre-restore snapshot before any destructive operation.
    // `preBackup: false` exists only for hermetic tests.
    if (preBackup) {
      await saveBackupToDisk(await createBackup(label: 'pre-restore'));
    }
    final db = await _database;
    final tables = payload['tables'] as Map<String, dynamic>;
    await db.transaction((txn) async {
      for (final table in _backupTables) {
        final rows = tables[table] as List<dynamic>? ?? const [];
        await txn.delete(table);
        for (final raw in rows) {
          await txn.insert(
            table,
            Map<String, dynamic>.from(raw as Map),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
    });
    return BackupReport(
      valid: true,
      detail: 'Restored ${report.rowCount} rows across ${report.tableCount} tables',
      tableCount: report.tableCount,
      rowCount: report.rowCount,
      hashMatches: true,
      schemaVersion: report.schemaVersion,
    );
  }

  Future<String> saveBackupToDisk(Map<String, dynamic> payload) async {
    final dir = await getApplicationDocumentsDirectory();
    final encoded = jsonEncode(payload);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final file = File(p.join(dir.path, 'klonn-backup-$stamp.json'));
    await file.writeAsString(encoded);
    await File(p.join(dir.path, 'klonn-backup-latest.json'))
        .writeAsString(encoded);
    return file.path;
  }

  Future<Map<String, dynamic>> loadBackupFromDisk({String? path}) async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File(path ?? p.join(dir.path, 'klonn-backup-latest.json'));
    if (!await file.exists()) throw StateError('No backup file found');
    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Backup file is not a valid snapshot');
    }
    return decoded;
  }

  // -------------------------------------------------------------- user accounts
  Future<List<UserAccount>> users({
    String? search,
    bool? activeOnly,
    String? roleId,
  }) async {
    final db = await _database;
    final where = <String>[];
    final args = <Object?>[];
    if (activeOnly != null) {
      where.add('active = ?');
      args.add(activeOnly ? 1 : 0);
    }
    if (roleId != null) {
      where.add('role_id = ?');
      args.add(roleId);
    }
    if (search != null && search.trim().isNotEmpty) {
      where.add('(username LIKE ? OR full_name LIKE ? OR email LIKE ?)');
      final q = '%${search.trim()}%';
      args.addAll([q, q, q]);
    }
    final rows = await db.query(
      'users',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: where.isEmpty ? null : args,
      orderBy: 'full_name ASC',
    );
    return rows.map(UserAccount.fromMap).toList();
  }

  Future<UserAccount?> user(String id) async {
    final db = await _database;
    final rows = await db.query('users', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : UserAccount.fromMap(rows.first);
  }

  Future<UserAccount> createUser({
    required String username,
    required String fullName,
    required String roleId,
    required String authzUserId,
    String facilityId = 'fac-a',
    String? email,
    String? phone,
    bool mfaEnabled = true,
  }) async {
    final db = await _database;
    final clean = username.trim().toLowerCase();
    if (clean.isEmpty) throw StateError('Username is required');
    final existing = await db.query(
      'users',
      where: 'username = ?',
      whereArgs: [clean],
    );
    if (existing.isNotEmpty) throw StateError('Username already exists');
    final id = const Uuid().v4();
    final now = _now();
    await db.insert('users', {
      'id': id, 'org_id': 'org-1', 'facility_id': facilityId,
      'username': clean, 'full_name': fullName.trim(),
      'role_id': roleId, 'authz_user_id': authzUserId,
      'email': email, 'phone': phone,
      'active': 1, 'mfa_enabled': mfaEnabled ? 1 : 0,
      'permissions_json': '{}',
      'version': 1, 'created_at': now, 'updated_at': now,
      'origin_node': 'WS-04',
    });
    return (await user(id))!;
  }

  Future<void> updateUser(UserAccount u) async {
    final db = await _database;
    await db.update(
      'users',
      {
        'full_name': u.fullName,
        'role_id': u.roleId,
        'authz_user_id': u.authzUserId,
        'facility_id': u.facilityId,
        'email': u.email,
        'phone': u.phone,
        'mfa_enabled': u.mfaEnabled ? 1 : 0,
        'permissions_json': jsonEncode(u.permissions),
        'version': u.version + 1,
        'updated_at': _now(),
      },
      where: 'id = ?',
      whereArgs: [u.id],
    );
  }

  Future<void> setUserActive(String id, bool active) async {
    final db = await _database;
    final current = await user(id);
    if (current == null) throw StateError('User not found');
    await db.update(
      'users',
      {
        'active': active ? 1 : 0,
        'version': current.version + 1,
        'updated_at': _now(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> setUserPermissions(String id, Map<String, bool> permissions) async {
    final db = await _database;
    final current = await user(id);
    if (current == null) throw StateError('User not found');
    await db.update(
      'users',
      {
        'permissions_json': jsonEncode(permissions),
        'version': current.version + 1,
        'updated_at': _now(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<Map<String, int>> userStats() async {
    final db = await _database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS total, '
      'SUM(CASE WHEN active = 1 THEN 1 ELSE 0 END) AS active, '
      'SUM(CASE WHEN mfa_enabled = 1 THEN 1 ELSE 0 END) AS mfa '
      'FROM users',
    );
    final r = rows.first;
    return {
      'total': (r['total'] as int?) ?? 0,
      'active': (r['active'] as int?) ?? 0,
      'mfa': (r['mfa'] as int?) ?? 0,
    };
  }

  // -------------------------------------------------------------- entitlement
  Future<EntitlementState> entitlement() async {
    final db = await _database;
    final rows = await db.query('entitlement', where: "id = 'ent-1'");
    if (rows.isEmpty) {
      // Fail safe: no entitlement row means ACTIVE continuity, never a lockout.
      return const EntitlementState(id: 'ent-1', state: EntitlementEngine.active);
    }
    return EntitlementState.fromMap(rows.first);
  }

  Future<EntitlementState> setEntitlement(
    String state, {
    String? reason,
    String? changedBy,
    String? expiresAt,
    String? graceUntil,
  }) async {
    if (!EntitlementEngine.isValidState(state)) {
      throw StateError('Unknown entitlement state: $state');
    }
    final db = await _database;
    final current = await entitlement();
    if (current.state != state && !EntitlementEngine.canTransition(current.state, state)) {
      throw StateError(
        'Invalid transition ${current.state} → $state',
      );
    }
    final now = _now();
    await db.update(
      'entitlement',
      {
        'state': state,
        'reason': reason ?? 'Changed by ${changedBy ?? 'system'}',
        'changed_by': changedBy ?? 'system',
        'expires_at': expiresAt,
        'grace_until': graceUntil,
        'banner_dismissed_until': null,
        'version': current.version + 1,
        'updated_at': now,
      },
      where: "id = 'ent-1'",
    );
    await appendAudit(
      actorId: changedBy ?? 'system',
      actorName: changedBy ?? 'System',
      action: 'entitlement_changed',
      policyId: 'entitlement-non-clinical',
      allowed: true,
      reason: '${current.state} → $state · ${reason ?? 'no reason given'}',
      context: jsonEncode({'from': current.state, 'to': state}),
    );
    return (await entitlement());
  }

  Future<void> dismissEntitlementBanner(int hours) async {
    final db = await _database;
    await db.update(
      'entitlement',
      {
        'banner_dismissed_until':
            DateTime.now().add(Duration(hours: hours)).toIso8601String(),
        'updated_at': _now(),
      },
      where: "id = 'ent-1'",
    );
  }

  // ----------------------------------------------------------- durable audit
  Future<List<AuditRecord>> auditEntries({
    String? search,
    bool? allowed,
    String? actorId,
    String? patientId,
    int limit = 250,
  }) async {
    final db = await _database;
    final where = <String>[];
    final args = <Object?>[];
    if (allowed != null) {
      where.add('decision = ?');
      args.add(allowed ? 1 : 0);
    }
    if (actorId != null) {
      where.add('actor_id = ?');
      args.add(actorId);
    }
    if (patientId != null) {
      where.add('patient_id = ?');
      args.add(patientId);
    }
    if (search != null && search.trim().isNotEmpty) {
      where.add('(actor_name LIKE ? OR action LIKE ? OR policy_id LIKE ? '
          'OR patient_id LIKE ? OR reason LIKE ?)');
      final q = '%${search.trim()}%';
      args.addAll([q, q, q, q, q]);
    }
    final rows = await db.query(
      'audit_log',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: where.isEmpty ? null : args,
      orderBy: 'sequence DESC',
      limit: limit,
    );
    return rows.map(AuditRecord.fromMap).toList();
  }

  /// Append one event. The sequence and previous hash are derived inside a
  /// transaction, so concurrent decisions cannot fork the chain.
  Future<AuditRecord> appendAudit({
    required String actorId,
    required String actorName,
    required String action,
    String patientId = '',
    String policyId = '',
    required bool allowed,
    String reason = '',
    String context = '{}',
  }) async {
    final db = await _database;
    return db.transaction((txn) async {
      final last = await txn.rawQuery(
        'SELECT sequence, hash FROM audit_log ORDER BY sequence DESC LIMIT 1',
      );
      final sequence = last.isEmpty
          ? 1
          : ((last.first['sequence'] as int?) ?? 0) + 1;
      final previous = last.isEmpty ? null : last.first['hash'] as String?;
      final at = _now();
      final hash = AuditChain.compute(
        sequence: sequence,
        occurredAt: at,
        actorId: actorId,
        actorName: actorName,
        action: action,
        patientId: patientId,
        policyId: policyId,
        allowed: allowed,
        reason: reason,
        context: context,
        previousHash: previous,
      );
      final id = const Uuid().v4();
      await txn.insert('audit_log', {
        'id': id,
        'org_id': 'org-1',
        'actor_id': actorId,
        'actor_name': actorName,
        'action': action,
        'patient_id': patientId,
        'resource': patientId,
        'policy_id': policyId,
        'decision': allowed ? 1 : 0,
        'reason': reason,
        'context': context,
        'occurred_at': at,
        'sequence': sequence,
        'prev_hash': previous,
        'hash': hash,
      });
      return AuditRecord(
        id: id,
        actorId: actorId,
        actorName: actorName,
        action: action,
        patientId: patientId,
        policyId: policyId,
        allowed: allowed,
        reason: reason,
        context: context,
        occurredAt: at,
        sequence: sequence,
        prevHash: previous,
        hash: hash,
      );
    });
  }

  Future<AuditVerification> verifyAuditChain() async {
    final db = await _database;
    final rows = await db.query('audit_log', orderBy: 'sequence ASC');
    return AuditChain.verify(rows.map(AuditRecord.fromMap).toList());
  }

  Future<Map<String, dynamic>> auditStats() async {
    final db = await _database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS total, '
      'SUM(CASE WHEN decision = 1 THEN 1 ELSE 0 END) AS allowed, '
      'SUM(CASE WHEN decision = 0 THEN 1 ELSE 0 END) AS denied, '
      'COUNT(DISTINCT actor_id) AS actors, '
      'MAX(occurred_at) AS last_at FROM audit_log',
    );
    final r = rows.first;
    return {
      'total': (r['total'] as int?) ?? 0,
      'allowed': (r['allowed'] as int?) ?? 0,
      'denied': (r['denied'] as int?) ?? 0,
      'actors': (r['actors'] as int?) ?? 0,
      'lastAt': r['last_at'] as String?,
    };
  }

  Future<Map<String, dynamic>> exportAudit({
    String? search,
    bool? allowed,
    String? actorId,
  }) async {
    final records = await auditEntries(
      search: search,
      allowed: allowed,
      actorId: actorId,
      limit: 10000,
    );
    // Verify the complete chain, not just the exported subset — a filtered
    // export still has gaps in its predecessor links by design.
    final all = await auditEntries(limit: 10000);
    final verification =
        AuditChain.verify(all..sort((a, b) => a.sequence.compareTo(b.sequence)));
    return {
      'format': 'klonn-audit-export/1',
      'generated_at': _now(),
      'currency': 'GHS',
      'chain_valid': verification.valid,
      'chain_detail': verification.detail,
      'count': records.length,
      'records': records.map((r) => r.toPayload()).toList(),
    };
  }

  // ------------------------------------------------------------- sync & nodes
  Future<List<SyncNode>> nodes() async {
    final db = await _database;
    final rows = await db.query(
      'nodes',
      orderBy: 'is_local DESC, name ASC',
    );
    return rows.map(SyncNode.fromMap).toList();
  }

  Future<List<OutboxEntry>> outbox({bool pendingOnly = false}) async {
    final db = await _database;
    final rows = await db.query(
      'outbox',
      where: pendingOnly ? 'synced_at IS NULL' : null,
      orderBy: 'created_at DESC',
    );
    return rows.map(OutboxEntry.fromMap).toList();
  }

  /// Append a durable delta. Nothing is sent here — transport is a separate
  /// step, so a network failure can never interrupt a clinical interaction.
  Future<OutboxEntry> enqueue({
    required String entity,
    required String entityId,
    required String operation,
    required String payload,
  }) async {
    final db = await _database;
    final id = 'ob-${DateTime.now().microsecondsSinceEpoch}';
    await db.insert('outbox', {
      'id': id, 'entity': entity, 'entity_id': entityId,
      'operation': operation, 'payload': payload,
      'attempts': 0, 'created_at': _now(), 'synced_at': null,
    });
    return (await db.query('outbox', where: 'id = ?', whereArgs: [id], limit: 1))
        .map(OutboxEntry.fromMap)
        .first;
  }

  /// Local transport simulation: acknowledge pending deltas and refresh
  /// reachable nodes. No clinical row is modified — this is the sync boundary,
  /// never the interaction path. A real LAN/cloud channel replaces the body.
  Future<int> drainOutbox({int limit = 50}) async {
    final db = await _database;
    final pending = await db.query(
      'outbox',
      where: 'synced_at IS NULL',
      orderBy: 'created_at ASC',
      limit: limit,
    );
    if (pending.isEmpty) return 0;
    final now = _now();
    await db.transaction((txn) async {
      for (final r in pending) {
        await txn.update('outbox', {
          'synced_at': now,
          'attempts': ((r['attempts'] as int?) ?? 0) + 1,
        }, where: 'id = ?', whereArgs: [r['id']]);
      }
      await txn.update('nodes', {
        'pending_count': 0,
        'last_synced_at': now,
        'updated_at': now,
      }, where: "status != 'offline'");
    });
    return pending.length;
  }

  /// Acknowledge a single delta (used after a per-entry retry).
  Future<void> retryOutboxEntry(String id) async {
    final db = await _database;
    final rows = await db.query(
      'outbox', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) return;
    await db.update('outbox', {
      'synced_at': _now(),
      'attempts': ((rows.first['attempts'] as int?) ?? 0) + 1,
    }, where: 'id = ?', whereArgs: [id]);
  }

  /// Change a node's reachability. Quarantine is a deliberate safety state —
  /// a node must be re-verified before it can replicate again.
  Future<void> setNodeStatus(String id, String status) async {
    if (!const {'online', 'offline', 'quarantined'}.contains(status)) {
      throw Exception('Unknown node status $status');
    }
    final db = await _database;
    await db.update('nodes', {
      'status': status,
      'updated_at': _now(),
    }, where: 'id = ?', whereArgs: [id]);
  }

  Future<Map<String, int>> syncSummary() async {
    final db = await _database;
    final pending = await count('outbox', where: 'synced_at IS NULL');
    final synced = await count('outbox', where: 'synced_at IS NOT NULL');
    final rows = await db.query('nodes');
    int online = 0, offline = 0, quarantined = 0;
    for (final r in rows) {
      switch (r['status'] as String) {
        case 'online':
          online++;
        case 'offline':
          offline++;
        case 'quarantined':
          quarantined++;
      }
    }
    return {
      'pending': pending,
      'synced': synced,
      'online': online,
      'offline': offline,
      'quarantined': quarantined,
      'nodes': rows.length,
    };
  }

  // ------------------------------------------------------------ conflict queue
  Future<List<ConflictCase>> conflictCases() async {
    final db = await _database;
    final rows = await db.rawQuery('''
      SELECT cf.*, p.first_name || ' ' || p.last_name AS patient_name
      FROM conflict_cases cf
      LEFT JOIN patients p ON p.id = cf.patient_id
      ORDER BY
        CASE cf.status WHEN 'open' THEN 0 WHEN 'in_review' THEN 1 ELSE 2 END,
        cf.created_at DESC
    ''');
    return rows.map(ConflictCase.fromMap).toList();
  }

  Future<ConflictCase?> conflictCase(String id) async {
    final db = await _database;
    final rows = await db.query(
      'conflict_cases', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    return rows.isEmpty ? null : ConflictCase.fromMap(rows.first);
  }

  /// Re-run the registry arbiter on a stored case. This is a dry run: it never
  /// writes a resolution, so it is safe to use while triaging.
  Future<Arbitration> dryRunConflict(String id) async {
    final conflict = await conflictCase(id);
    if (conflict == null) {
      return const Arbitration(null, 'case not found');
    }
    return ConflictArbiter.arbitrate(
      conflict.ruleId ?? '', conflict.candidates,
    );
  }

  /// Assign a named reviewer. A resolved case is immutable.
  Future<void> assignConflict(String id, String reviewer) async {
    if (reviewer.trim().isEmpty) {
      throw Exception('A named reviewer is required');
    }
    final db = await _database;
    final rows = await db.query(
      'conflict_cases', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) return;
    if (rows.first['status'] == 'resolved') {
      throw Exception('A resolved case cannot be reassigned');
    }
    await db.update('conflict_cases', {
      'assigned_to': reviewer.trim(),
      'status': 'in_review',
      'updated_at': _now(),
      'version': ((rows.first['version'] as int?) ?? 1) + 1,
    }, where: 'id = ?', whereArgs: [id]);
  }

  /// Apply a human decision. The arbiter never calls this — only an
  /// accountable reviewer does, and a note is mandatory.
  Future<void> resolveConflictWithReview(
    String id, {
    required String reviewer,
    required String decision,
    required String note,
  }) async {
    if (reviewer.trim().isEmpty) {
      throw Exception('A named reviewer is required');
    }
    if (decision.trim().isEmpty) {
      throw Exception('A decision is required');
    }
    if (note.trim().isEmpty) {
      throw Exception('A resolution note is required');
    }
    final db = await _database;
    final rows = await db.query(
      'conflict_cases', where: 'id = ?', whereArgs: [id], limit: 1,
    );
    if (rows.isEmpty) return;
    if (rows.first['status'] == 'resolved') {
      throw Exception('Case is already resolved');
    }
    final now = _now();
    await db.update('conflict_cases', {
      'status': 'resolved',
      'assigned_to': reviewer.trim(),
      'resolution': decision.trim(),
      'resolution_note': note.trim(),
      'resolved_by': reviewer.trim(),
      'resolved_at': now,
      'updated_at': now,
      'version': ((rows.first['version'] as int?) ?? 1) + 1,
    }, where: 'id = ?', whereArgs: [id]);
  }

  /// Legacy wrapper retained for callers that only have a resolution string.
  Future<void> resolveConflict(String id, String resolution) async {
    await resolveConflictWithReview(
      id, reviewer: 'u-director', decision: resolution, note: 'Legacy resolution',
    );
  }
}

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Local-first SQLite database.
/// Every table carries versioning and sync metadata so the later online SQL
/// target can replicate without a schema rewrite.
class AppDatabase {
  static final AppDatabase _instance = AppDatabase._();
  factory AppDatabase() => _instance;
  AppDatabase._();

  Database? _db;

  /// Optional DB path override, used by tests to isolate each file.
  String? testPath;

  static const int schemaVersion = 25;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _open();
    return _db!;
  }

  Future<Database> _open() async {
    if (kIsWeb) {
      throw UnsupportedError('Web is not a target for the local database.');
    }
    // Windows/macOS/Linux use the FFI implementation.
    if (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
    final path = testPath ?? p.join(await getDatabasesPath(), 'klonn.db');
    return openDatabase(
      path,
      version: schemaVersion,
      onCreate: _create,
      onUpgrade: _upgrade,
    );
  }

  Future<void> _create(Database db, int version) async {
    final batch = db.batch();
    for (final stmt in _schema) {
      batch.execute(stmt);
    }
    await batch.commit(noResult: true);
    await _addOrgScopeColumns(db);
  }

  Future<void> _upgrade(Database db, int oldV, int newV) async {
    // Never drop patient data. Add tables/columns idempotently.
    if (oldV < 2) {
      await db.execute('''CREATE TABLE IF NOT EXISTS beds (
        id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
        ward TEXT NOT NULL, label TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'free',
        patient_id TEXT, encounter_id TEXT,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL
      )''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_beds_ward ON beds(ward)');
    }
    if (oldV < 3) {
      // Billing & claims: NHIA/NHIS fields on claims + charge-capture lines.
      // Additive only — no existing value is dropped or rewritten.
      const claimColumns = <String>[
        'payer_member_id TEXT',
        'provider_code TEXT',
        'diagnosis_codes TEXT',
        'service_codes TEXT',
        "currency TEXT NOT NULL DEFAULT 'GHS'",
        'approved_amount REAL',
        'rejection_reason TEXT',
        'paid_at TEXT',
        "bill_type TEXT NOT NULL DEFAULT 'insurance'",
      ];
      for (final col in claimColumns) {
        try {
          await db.execute('ALTER TABLE claims ADD COLUMN $col');
        } catch (_) {
          // Column already present (partial upgrade) — safe to continue.
        }
      }
      await db.execute('''CREATE TABLE IF NOT EXISTS charges (
        id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
        encounter_id TEXT, claim_id TEXT,
        service_code TEXT NOT NULL, service_name TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'service',
        quantity REAL NOT NULL DEFAULT 1, unit_price REAL NOT NULL, amount REAL NOT NULL,
        status TEXT NOT NULL DEFAULT 'captured', captured_by TEXT,
        version INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
      )''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_charges_patient ON charges(patient_id)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_charges_claim ON charges(claim_id)');
    }
    if (oldV < 4) {
      // Conflict review queue: rule provenance, arbiter suggestion and the
      // accountable human decision. Additive only — no existing value changes.
      const conflictColumns = <String>[
        'rule_id TEXT',
        'mechanism TEXT',
        'review_role TEXT',
        'arbiter_result TEXT',
        'arbiter_detail TEXT',
        'resolved_by TEXT',
        'resolved_at TEXT',
        'resolution_note TEXT',
        'version INTEGER NOT NULL DEFAULT 1',
        'synced_at TEXT',
        'origin_node TEXT',
      ];
      for (final col in conflictColumns) {
        try {
          await db.execute('ALTER TABLE conflict_cases ADD COLUMN $col');
        } catch (_) {
          // Column already present (partial upgrade) — safe to continue.
        }
      }
    }
    if (oldV < 5) {
      // Node registry for LAN replication + cloud bridge status.
      await db.execute('''CREATE TABLE IF NOT EXISTS nodes (
        id TEXT PRIMARY KEY, name TEXT NOT NULL, role TEXT NOT NULL,
        address TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'online',
        last_synced_at TEXT, pending_count INTEGER NOT NULL DEFAULT 0,
        replicated_count INTEGER NOT NULL DEFAULT 0,
        schema_version TEXT NOT NULL, policy_version TEXT NOT NULL,
        protocol_version TEXT NOT NULL, is_local INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL
      )''');
    }
    if (oldV < 6) {
      // Facility-configurable rule registry. Critical safety rules are
      // readable but cannot be disabled by a facility administrator.
      await db.execute('''CREATE TABLE IF NOT EXISTS facility_rules (
        id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
        policy_id TEXT NOT NULL, name TEXT NOT NULL, description TEXT NOT NULL,
        effect TEXT NOT NULL, scope TEXT NOT NULL,
        critical INTEGER NOT NULL DEFAULT 0, enabled INTEGER NOT NULL DEFAULT 1,
        test_user TEXT, test_action TEXT NOT NULL,
        test_patient TEXT, test_facility TEXT,
        test_context TEXT NOT NULL DEFAULT '{}',
        version INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL
      )''');
    }
    if (oldV < 7) {
      // Durable, tamper-evident audit trail. Additive only — existing events
      // are preserved; their chain is rebuilt on the next verification.
      const auditColumns = <String>[
        'sequence INTEGER NOT NULL DEFAULT 0',
        'prev_hash TEXT',
        'actor_name TEXT',
        'patient_id TEXT',
        'context TEXT',
      ];
      for (final col in auditColumns) {
        try {
          await db.execute('ALTER TABLE audit_log ADD COLUMN $col');
        } catch (_) {
          // Column already present — safe to continue.
        }
      }
      await db.execute('CREATE INDEX IF NOT EXISTS idx_audit_occurred ON audit_log(occurred_at)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_audit_decision ON audit_log(decision)');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_audit_sequence ON audit_log(sequence)');
    }
    if (oldV < 8) {
      // Real user accounts and the commercial entitlement state. Additive only.
      await db.execute('''CREATE TABLE IF NOT EXISTS users (
        id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
        username TEXT NOT NULL UNIQUE, full_name TEXT NOT NULL,
        role_id TEXT NOT NULL, authz_user_id TEXT NOT NULL,
        email TEXT, phone TEXT, active INTEGER NOT NULL DEFAULT 1,
        mfa_enabled INTEGER NOT NULL DEFAULT 1,
        permissions_json TEXT NOT NULL DEFAULT '{}',
        last_login_at TEXT,
        version INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        synced_at TEXT, origin_node TEXT
      )''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_users_role ON users(role_id)');
      await db.execute('''CREATE TABLE IF NOT EXISTS entitlement (
        id TEXT PRIMARY KEY, org_id TEXT NOT NULL, state TEXT NOT NULL,
        expires_at TEXT, grace_until TEXT, reason TEXT, changed_by TEXT,
        banner_dismissed_until TEXT,
        version INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL
      )''');
    }
    if (oldV < 9) {
      // Phase 1 clinical record. Append-only in intent: corrections and
      // amendments are separate linked rows, never destructive rewrites.
      await db.execute('''CREATE TABLE IF NOT EXISTS vitals (
        id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
        encounter_id TEXT, recorded_at TEXT NOT NULL, recorded_by TEXT NOT NULL,
        systolic INTEGER, diastolic INTEGER, heart_rate INTEGER,
        respiratory_rate INTEGER, temperature_c REAL, spo2 INTEGER,
        weight_kg REAL, height_cm REAL, pain_score INTEGER,
        notes TEXT, source TEXT NOT NULL DEFAULT 'manual',
        version INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        synced_at TEXT, origin_node TEXT
      )''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_vitals_patient_time ON vitals(patient_id, recorded_at DESC)');
      await db.execute('''CREATE TABLE IF NOT EXISTS clinical_notes (
        id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
        encounter_id TEXT, note_type TEXT NOT NULL, title TEXT NOT NULL,
        body TEXT NOT NULL, authored_by TEXT NOT NULL, authored_at TEXT NOT NULL,
        signed_by TEXT, signed_at TEXT, status TEXT NOT NULL DEFAULT 'draft',
        sensitivity TEXT NOT NULL DEFAULT 'normal', amended_from TEXT,
        version INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        synced_at TEXT, origin_node TEXT
      )''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_notes_patient_time ON clinical_notes(patient_id, authored_at DESC)');
      await db.execute('''CREATE TABLE IF NOT EXISTS problem_list (
        id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
        code TEXT, title TEXT NOT NULL, category TEXT NOT NULL DEFAULT 'diagnosis',
        onset_date TEXT, status TEXT NOT NULL DEFAULT 'active',
        severity TEXT NOT NULL DEFAULT 'moderate', notes TEXT,
        recorded_by TEXT NOT NULL,
        version INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        synced_at TEXT, origin_node TEXT
      )''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_problems_patient ON problem_list(patient_id, status)');
      await db.execute('''CREATE TABLE IF NOT EXISTS documents (
        id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
        encounter_id TEXT, title TEXT NOT NULL, document_type TEXT NOT NULL,
        file_name TEXT NOT NULL, mime_type TEXT NOT NULL, size_bytes INTEGER NOT NULL DEFAULT 0,
        sha256 TEXT NOT NULL, uri TEXT, status TEXT NOT NULL DEFAULT 'available',
        uploaded_by TEXT NOT NULL, uploaded_at TEXT NOT NULL,
        version INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        synced_at TEXT, origin_node TEXT
      )''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_documents_patient ON documents(patient_id, uploaded_at DESC)');
      await db.execute('''CREATE TABLE IF NOT EXISTS appointments (
        id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
        appointment_type TEXT NOT NULL, department TEXT NOT NULL,
        scheduled_at TEXT NOT NULL, duration_minutes INTEGER NOT NULL DEFAULT 30,
        provider_id TEXT, reason TEXT, status TEXT NOT NULL DEFAULT 'booked',
        checked_in_at TEXT,
        version INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        synced_at TEXT, origin_node TEXT
      )''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_appointments_time ON appointments(scheduled_at)');
      await db.execute('''CREATE TABLE IF NOT EXISTS queue_entries (
        id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
        encounter_id TEXT, queue_type TEXT NOT NULL, department TEXT NOT NULL,
        priority TEXT NOT NULL DEFAULT 'routine', status TEXT NOT NULL DEFAULT 'waiting',
        position INTEGER NOT NULL DEFAULT 0, checked_in_at TEXT NOT NULL,
        called_at TEXT, started_at TEXT, completed_at TEXT, notes TEXT,
        version INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        synced_at TEXT, origin_node TEXT
      )''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_queue_active ON queue_entries(department, status, position)');
      await db.execute('''CREATE TABLE IF NOT EXISTS consents (
        id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
        consent_type TEXT NOT NULL, purpose TEXT NOT NULL,
        granted INTEGER NOT NULL DEFAULT 1, granted_at TEXT NOT NULL,
        expires_at TEXT, withdrawn_at TEXT, witness_name TEXT,
        recorded_by TEXT NOT NULL, notes TEXT,
        version INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        synced_at TEXT, origin_node TEXT
      )''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_consents_patient ON consents(patient_id, consent_type)');
      await db.execute('''CREATE TABLE IF NOT EXISTS patient_identifiers (
        id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
        identifier_type TEXT NOT NULL, value TEXT NOT NULL,
        verified INTEGER NOT NULL DEFAULT 0,
        version INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        synced_at TEXT, origin_node TEXT,
        UNIQUE(identifier_type, value)
      )''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_identifiers_patient ON patient_identifiers(patient_id)');
    }
    if (oldV < 10) {
      // Patient identity integrity. Duplicate merges are non-destructive:
      // the surviving record keeps the canonical identifiers, every absorbed
      // record is retained as an alias pointing at the survivor, and a
      // merge_history row records the reviewer, reason and moved-row counts.
      // Emergency ("unknown" / "identify later") registrations get an explicit
      // placeholder flag and are converted — never merged — under verification.
      try {
        await db.execute("ALTER TABLE patients ADD COLUMN is_emergency INTEGER NOT NULL DEFAULT 0");
      } catch (_) {}
      try {
        await db.execute("ALTER TABLE patients ADD COLUMN merged_into TEXT");
      } catch (_) {}
      await db.execute('''CREATE TABLE IF NOT EXISTS patient_aliases (
        id TEXT PRIMARY KEY, org_id TEXT NOT NULL, alias_patient_id TEXT NOT NULL,
        canonical_patient_id TEXT NOT NULL, alias_mrn TEXT, alias_name TEXT,
        reason TEXT NOT NULL DEFAULT '', merged_by TEXT NOT NULL, merged_at TEXT NOT NULL,
        version INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        synced_at TEXT, origin_node TEXT,
        UNIQUE(alias_patient_id)
      )''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_aliases_canonical ON patient_aliases(canonical_patient_id)');
      await db.execute('''CREATE TABLE IF NOT EXISTS merge_history (
        id TEXT PRIMARY KEY, org_id TEXT NOT NULL,
        survivor_id TEXT NOT NULL, absorbed_id TEXT NOT NULL,
        survivor_mrn TEXT, absorbed_mrn TEXT,
        reason TEXT NOT NULL, reviewer TEXT NOT NULL, approved_at TEXT NOT NULL,
        moved_counts TEXT NOT NULL DEFAULT '{}',
        version INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        synced_at TEXT, origin_node TEXT
      )''');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_merge_history_survivor ON merge_history(survivor_id)');
    }
    if (oldV < 11) {
      // Completion timestamps for appointment and queue analytics. These are
      // additive: existing state remains unchanged and terminal rows retain
      // "no timestamp captured" rather than inventing a time.
      await _addColumnIfMissing(db, 'queue_entries', 'cancelled_at TEXT');
      await _addColumnIfMissing(db, 'appointments', 'cancelled_at TEXT');
      await _addColumnIfMissing(db, 'appointments', 'no_show_at TEXT');
      await _addColumnIfMissing(db, 'appointments', 'completed_at TEXT');
      await db.execute('CREATE INDEX IF NOT EXISTS idx_queue_department ON queue_entries(department, status, checked_in_at)');
    }
    if (oldV < 12) {
      // Care plans, goals, interventions, status history and programme
      // enrolments. Additive only: no existing clinical row is changed.
      for (final stmt in _carePlanSchema) {
        await db.execute(stmt);
      }
    }
    if (oldV < 13) {
      // LIMS specimen lifecycle. Additive only: a result gains an optional
      // specimen link, but existing results keep their unlinked state.
      for (final stmt in _limsSchema) {
        await db.execute(stmt);
      }
      await _addColumnIfMissing(db, 'lab_results', 'specimen_id TEXT');
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_results_specimen ON lab_results(specimen_id)',
      );
    }
    if (oldV < 14) {
      // Encrypted document vault. Additive only: existing documents remain
      // plaintext until explicitly migrated into the vault.
      for (final stmt in _vaultSchema) {
        await db.execute(stmt);
      }
      await _addColumnIfMissing(db, 'documents', 'ciphertext BLOB');
      await _addColumnIfMissing(db, 'documents', 'iv BLOB');
      await _addColumnIfMissing(db, 'documents', 'crypto_algorithm TEXT');
      await _addColumnIfMissing(db, 'documents', 'integrity_hash TEXT');
      await _addColumnIfMissing(db, 'documents', 'encrypted_at TEXT');
      await _addColumnIfMissing(db, 'documents', "vault_status TEXT NOT NULL DEFAULT 'plaintext'");
    }
    if (oldV < 15) {
      // Pharmacy formulary, FEFO stock batches, dispensing and controlled-drug
      // register. Additive only: no existing clinical row is changed.
      for (final stmt in _pharmacySchema) {
        await db.execute(stmt);
      }
    }
    if (oldV < 16) {
      // Structured CPOE: medication orders, order sets and offline interaction
      // rules. Additive only: no existing clinical row is changed.
      for (final stmt in _cpoeSchema) {
        await db.execute(stmt);
      }
    }
    if (oldV < 17) {
      // Nursing depth: refusal/withholding, IV therapy, nursing notes, shift
      // handover, risk assessments and fluid balance. Additive only.
      for (final stmt in _nursingSchema) {
        await db.execute(stmt);
      }
    }
    if (oldV < 18) {
      // Reporting and interoperability: report definitions, immutable runs and
      // export audit events. Additive only.
      for (final stmt in _reportingSchema) {
        await db.execute(stmt);
      }
    }
    if (oldV < 19) {
      // Organisational spine: departments, units/wards, positions, employees,
      // dated assignments and rosters. Additive only — no patient data changed.
      for (final stmt in _organisationSchema) {
        await db.execute(stmt);
      }
      await _addOrgScopeColumns(db);
    }
    if (oldV < 20) {
      // Department scope on the two worklists, so backfill can link both IDs.
      await _addColumnIfMissing(db, 'appointments', 'department_id TEXT');
      await _addColumnIfMissing(db, 'queue_entries', 'department_id TEXT');
    }
    if (oldV < 21) {
      // Physical infrastructure: buildings, floors, rooms, equipment,
      // maintenance and cleaning. Additive only.
      for (final stmt in _facilitiesSchema) {
        await db.execute(stmt);
      }
      await _addColumnIfMissing(db, 'beds', 'room_id TEXT');
    }
    if (oldV < 22) {
      // Supply chain and finance depth. Additive only.
      for (final stmt in _supplySchema) {
        await db.execute(stmt);
      }
    }
    if (oldV < 23) {
      // Governance and communication: notifications, incidents, quality and
      // delegated permissions. Additive only.
      for (final stmt in _governanceSchema) {
        await db.execute(stmt);
      }
    }
    if (oldV < 24) {
      // Unit-scoped ward shift sessions with named handover and acknowledgement.
      for (final stmt in _wardShiftSchema) {
        await db.execute(stmt);
      }
    }
    if (oldV < 25) {
      // Automatic bed-day charge capture with cost-centre attribution.
      await _addColumnIfMissing(db, 'charges', 'unit_id TEXT');
      await _addColumnIfMissing(db, 'charges', 'cost_centre_id TEXT');
      await _addColumnIfMissing(db, 'charges', 'service_date TEXT');
      for (final stmt in _bedChargeSchema) {
        await db.execute(stmt);
      }
    }
  }

  /// Adds ward/department foreign keys without rewriting existing rows.
  /// Existing text values remain untouched until a later, explicit backfill.
  Future<void> _addOrgScopeColumns(Database db) async {
    await _addColumnIfMissing(db, 'encounters', 'unit_id TEXT');
    await _addColumnIfMissing(db, 'encounters', 'department_id TEXT');
    await _addColumnIfMissing(db, 'beds', 'unit_id TEXT');
    await _addColumnIfMissing(db, 'beds', 'room_id TEXT');
    await _addColumnIfMissing(db, 'appointments', 'unit_id TEXT');
    await _addColumnIfMissing(db, 'appointments', 'department_id TEXT');
    await _addColumnIfMissing(db, 'queue_entries', 'unit_id TEXT');
    await _addColumnIfMissing(db, 'queue_entries', 'department_id TEXT');
    await _addColumnIfMissing(db, 'charges', 'unit_id TEXT');
    await _addColumnIfMissing(db, 'charges', 'cost_centre_id TEXT');
    await _addColumnIfMissing(db, 'charges', 'service_date TEXT');
  }

  Future<void> _addColumnIfMissing(Database db, String table, String ddl) async {
    final column = ddl.split(' ').first;
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    if (!columns.any((row) => row['name'] == column)) {
      await db.execute('ALTER TABLE $table ADD COLUMN $ddl');
    }
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}

/// Care-plan and disease-programme tables. Defined once so fresh installs and
/// additive v12 upgrades can never drift apart.
const List<String> _carePlanSchema = [
  '''CREATE TABLE IF NOT EXISTS care_plans (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    encounter_id TEXT, programme_id TEXT NOT NULL DEFAULT 'general',
    title TEXT NOT NULL, description TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'active', owner_id TEXT NOT NULL,
    started_on TEXT NOT NULL, target_review_date TEXT, next_review_date TEXT,
    closed_at TEXT, closed_reason TEXT, created_by TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_care_plans_patient ON care_plans(patient_id, status, next_review_date)''',
  '''CREATE INDEX IF NOT EXISTS idx_care_plans_programme ON care_plans(programme_id, status)''',
  '''CREATE TABLE IF NOT EXISTS care_plan_goals (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, care_plan_id TEXT NOT NULL,
    patient_id TEXT NOT NULL, description TEXT NOT NULL,
    measure TEXT NOT NULL DEFAULT '', baseline TEXT NOT NULL DEFAULT '',
    target_value TEXT NOT NULL DEFAULT '', unit TEXT NOT NULL DEFAULT '',
    target_date TEXT, status TEXT NOT NULL DEFAULT 'active',
    sequence INTEGER NOT NULL DEFAULT 0,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_care_plan_goals_plan ON care_plan_goals(care_plan_id, status, sequence)''',
  '''CREATE TABLE IF NOT EXISTS care_plan_interventions (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, care_plan_id TEXT NOT NULL,
    goal_id TEXT, patient_id TEXT NOT NULL, description TEXT NOT NULL,
    type TEXT NOT NULL DEFAULT 'task', frequency TEXT NOT NULL DEFAULT '',
    due_date TEXT, assigned_to TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'planned', completed_at TEXT, completed_by TEXT,
    sequence INTEGER NOT NULL DEFAULT 0,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_care_plan_interventions_plan ON care_plan_interventions(care_plan_id, status, sequence)''',
  '''CREATE TABLE IF NOT EXISTS care_plan_status_history (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, care_plan_id TEXT NOT NULL,
    patient_id TEXT NOT NULL, from_status TEXT NOT NULL, to_status TEXT NOT NULL,
    reason TEXT NOT NULL, changed_by TEXT NOT NULL, changed_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_care_plan_history_plan ON care_plan_status_history(care_plan_id, changed_at DESC)''',
  '''CREATE TABLE IF NOT EXISTS programme_enrolments (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    programme_id TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'active',
    stage TEXT NOT NULL DEFAULT 'enrolled', risk_tier TEXT NOT NULL DEFAULT 'routine',
    enrolled_at TEXT NOT NULL, next_due_at TEXT, exited_at TEXT, exit_reason TEXT,
    enrolled_by TEXT NOT NULL, notes TEXT NOT NULL DEFAULT '',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT,
    UNIQUE(patient_id, programme_id)
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_programme_enrolments_programme ON programme_enrolments(programme_id, status, next_due_at)''',
];

/// Encrypted document vault. The passphrase is deliberately absent: only a
/// random salt, a verifier and an event trail are stored on disk.
/// Pharmacy formulary, FEFO stock batches, goods-received notes, dispensing and
/// the controlled-drug register. Defined once so fresh installs and additive
/// v15 upgrades can never drift apart. Stock is never silently deleted: every
/// movement is appended to `stock_events`; dispensations are terminal records.
/// Structured CPOE: dose/route/frequency/duration medication orders, reusable
/// order sets and a bounded offline interaction catalogue. Defined once so
/// fresh installs and additive v16 upgrades can never drift apart.
/// Nursing depth: dose refusal/withholding, IV therapy, nursing notes, shift
/// handover, risk assessments and fluid balance. Defined once so fresh
/// installs and additive v17 upgrades can never drift apart. Everything is
/// append-only and attributed; a withheld or refused dose is never deleted.
/// Reporting and interoperability: saved report definitions, immutable report
/// runs and FHIR/DHIS2 export audit rows. Additive only.
const List<String> _reportingSchema = [
  '''CREATE TABLE IF NOT EXISTS report_definitions (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, code TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL, kind TEXT NOT NULL DEFAULT 'operational',
    description TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT 'active',
    created_by TEXT NOT NULL, version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE TABLE IF NOT EXISTS report_runs (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, definition_id TEXT,
    report_code TEXT NOT NULL, title TEXT NOT NULL,
    period_from TEXT NOT NULL, period_to TEXT NOT NULL,
    parameters TEXT NOT NULL DEFAULT '{}', result_json TEXT NOT NULL,
    summary TEXT NOT NULL DEFAULT '', generated_by TEXT NOT NULL,
    generated_at TEXT NOT NULL, version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_report_runs_code ON report_runs(report_code, generated_at DESC)''',
  '''CREATE TABLE IF NOT EXISTS export_events (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, format TEXT NOT NULL,
    subject TEXT NOT NULL DEFAULT '', resource_count INTEGER NOT NULL DEFAULT 0,
    payload_sha256 TEXT NOT NULL DEFAULT '', exported_by TEXT NOT NULL,
    exported_at TEXT NOT NULL, version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_export_events_at ON export_events(exported_at DESC)''',
];

/// The hospital organisation spine. Every row carries tenant scope so a second
/// facility can be added without a schema rewrite.
const List<String> _organisationSchema = [
  '''CREATE TABLE IF NOT EXISTS departments (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    code TEXT NOT NULL, name TEXT NOT NULL, division TEXT NOT NULL DEFAULT 'clinical',
    head_position_id TEXT, status TEXT NOT NULL DEFAULT 'active',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_departments_facility ON departments(facility_id)''',
  '''CREATE TABLE IF NOT EXISTS units (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    department_id TEXT NOT NULL, code TEXT NOT NULL, name TEXT NOT NULL,
    unit_type TEXT NOT NULL DEFAULT 'ward', location TEXT,
    status TEXT NOT NULL DEFAULT 'active',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_units_department ON units(department_id)''',
  '''CREATE INDEX IF NOT EXISTS idx_units_facility ON units(facility_id)''',
  '''CREATE TABLE IF NOT EXISTS positions (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    department_id TEXT, unit_id TEXT, code TEXT NOT NULL, title TEXT NOT NULL,
    reports_to_position_id TEXT, is_clinical INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL DEFAULT 'active',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_positions_unit ON positions(unit_id)''',
  '''CREATE INDEX IF NOT EXISTS idx_positions_reports_to ON positions(reports_to_position_id)''',
  '''CREATE TABLE IF NOT EXISTS employees (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    employee_no TEXT NOT NULL, first_name TEXT NOT NULL, last_name TEXT NOT NULL,
    job_title TEXT NOT NULL, email TEXT, phone TEXT,
    status TEXT NOT NULL DEFAULT 'active',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_employees_facility ON employees(facility_id)''',
  '''CREATE TABLE IF NOT EXISTS employee_assignments (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    employee_id TEXT NOT NULL, department_id TEXT, unit_id TEXT,
    position_id TEXT NOT NULL, supervisor_employee_id TEXT,
    starts_on TEXT NOT NULL, ends_on TEXT,
    delegated INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL DEFAULT 'active',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_assignments_employee ON employee_assignments(employee_id)''',
  '''CREATE INDEX IF NOT EXISTS idx_assignments_unit ON employee_assignments(unit_id)''',
  '''CREATE TABLE IF NOT EXISTS shift_templates (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    code TEXT NOT NULL, name TEXT NOT NULL,
    start_minute INTEGER NOT NULL, end_minute INTEGER NOT NULL,
    status TEXT NOT NULL DEFAULT 'active',
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE IF NOT EXISTS shift_rosters (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    unit_id TEXT NOT NULL, period_start TEXT NOT NULL, period_end TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'draft', published_at TEXT,
    created_by TEXT NOT NULL, approved_by TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_rosters_unit ON shift_rosters(unit_id)''',
  '''CREATE TABLE IF NOT EXISTS shift_assignments (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    roster_id TEXT NOT NULL, employee_id TEXT NOT NULL,
    shift_template_id TEXT NOT NULL, assignment_date TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'planned',
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_shift_assignments_roster ON shift_assignments(roster_id)''',
];

/// Unit-scoped ward shift sessions. A ward shift is opened by the in-charge,
/// handed over to a named colleague at close, and only closed once that person
/// acknowledges the handover. These are durable, audited state transitions —
/// not a free-text note.
const List<String> _wardShiftSchema = [
  '''CREATE TABLE IF NOT EXISTS ward_shift_sessions (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    unit_id TEXT NOT NULL, shift_date TEXT NOT NULL, shift TEXT NOT NULL,
    state TEXT NOT NULL DEFAULT 'open',
    opened_by TEXT NOT NULL, opened_at TEXT NOT NULL,
    opening_census INTEGER NOT NULL DEFAULT 0,
    closing_by TEXT, closing_at TEXT,
    handover_to TEXT, handover_summary TEXT,
    acknowledged_by TEXT, acknowledged_at TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_ward_shift_unit ON ward_shift_sessions(unit_id, state, shift_date DESC)''',
];

/// Durable idempotency marker for automatic bed-day charge capture. One
/// encounter is charged at most once per service day, attributed to the unit's
/// cost centre. Mirrors the `charge_postings` marker used by the finance ledger.
const List<String> _bedChargeSchema = [
  '''CREATE TABLE IF NOT EXISTS bed_day_captures (
    encounter_id TEXT NOT NULL,
    service_date TEXT NOT NULL,
    charge_id TEXT NOT NULL,
    unit_id TEXT NOT NULL,
    cost_centre_id TEXT NOT NULL,
    amount REAL NOT NULL,
    captured_by TEXT NOT NULL,
    captured_at TEXT NOT NULL,
    PRIMARY KEY (encounter_id, service_date)
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_bed_day_captures_unit ON bed_day_captures(unit_id, service_date DESC)''',
];

/// Supply chain and finance depth. Reuses the existing pharmacy stock and
/// billing tables rather than creating a second inventory.
const List<String> _governanceSchema = [
  '''CREATE TABLE IF NOT EXISTS notifications (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    type TEXT NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL DEFAULT '',
    recipient_id TEXT, recipient_role TEXT,
    entity TEXT, entity_id TEXT,
    status TEXT NOT NULL DEFAULT 'unread',
    read_at TEXT, acknowledged_at TEXT,
    created_at TEXT NOT NULL
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_notifications_status ON notifications(status)''',
  '''CREATE TABLE IF NOT EXISTS incident_reports (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    unit_id TEXT, title TEXT NOT NULL, description TEXT NOT NULL DEFAULT '',
    category TEXT NOT NULL DEFAULT 'safety', severity TEXT NOT NULL DEFAULT 'low',
    status TEXT NOT NULL DEFAULT 'open',
    reported_by TEXT NOT NULL, assigned_to TEXT,
    resolution TEXT, resolved_at TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_incidents_status ON incident_reports(status)''',
  '''CREATE TABLE IF NOT EXISTS quality_indicators (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    department_id TEXT, code TEXT NOT NULL, name TEXT NOT NULL,
    target REAL NOT NULL DEFAULT 0, actual REAL NOT NULL DEFAULT 0,
    period TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'on_track',
    measured_at TEXT NOT NULL, created_at TEXT NOT NULL
  )''',
  '''CREATE TABLE IF NOT EXISTS delegated_permissions (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    from_user_id TEXT NOT NULL, to_user_id TEXT NOT NULL,
    permission TEXT NOT NULL, unit_id TEXT,
    starts_at TEXT NOT NULL, ends_at TEXT NOT NULL,
    reason TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT 'active',
    created_at TEXT NOT NULL
  )''',
];

const List<String> _supplySchema = [
  '''CREATE TABLE IF NOT EXISTS suppliers (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    code TEXT NOT NULL, name TEXT NOT NULL, contact TEXT, phone TEXT, email TEXT,
    status TEXT NOT NULL DEFAULT 'active',
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE IF NOT EXISTS stores (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    code TEXT NOT NULL, name TEXT NOT NULL, store_type TEXT NOT NULL DEFAULT 'general',
    manager_id TEXT, status TEXT NOT NULL DEFAULT 'active',
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE IF NOT EXISTS cost_centres (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    code TEXT NOT NULL, name TEXT NOT NULL, department_id TEXT,
    status TEXT NOT NULL DEFAULT 'active',
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE IF NOT EXISTS chart_of_accounts (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, code TEXT NOT NULL,
    name TEXT NOT NULL, account_type TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'active',
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE IF NOT EXISTS purchase_requisitions (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    department_id TEXT, unit_id TEXT, cost_centre_id TEXT,
    title TEXT NOT NULL, justification TEXT NOT NULL DEFAULT '',
    estimated_cost REAL NOT NULL DEFAULT 0,
    status TEXT NOT NULL DEFAULT 'draft',
    requested_by TEXT NOT NULL, approved_by TEXT, approved_at TEXT,
    rejection_reason TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_requisitions_status ON purchase_requisitions(status)''',
  '''CREATE TABLE IF NOT EXISTS requisition_items (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, requisition_id TEXT NOT NULL,
    item_name TEXT NOT NULL, quantity INTEGER NOT NULL DEFAULT 1,
    unit TEXT NOT NULL DEFAULT 'each', estimated_unit_cost REAL NOT NULL DEFAULT 0
  )''',
  '''CREATE TABLE IF NOT EXISTS purchase_orders (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    requisition_id TEXT NOT NULL, supplier_id TEXT NOT NULL,
    po_number TEXT NOT NULL UNIQUE, status TEXT NOT NULL DEFAULT 'draft',
    total_amount REAL NOT NULL DEFAULT 0, issued_by TEXT, issued_at TEXT,
    grn_id TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE IF NOT EXISTS purchase_order_lines (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, po_id TEXT NOT NULL,
    item_name TEXT NOT NULL, quantity INTEGER NOT NULL DEFAULT 1,
    unit_cost REAL NOT NULL DEFAULT 0, received_quantity INTEGER NOT NULL DEFAULT 0
  )''',
  '''CREATE TABLE IF NOT EXISTS journal_entries (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    reference TEXT NOT NULL, description TEXT NOT NULL DEFAULT '',
    entry_date TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'draft',
    created_by TEXT NOT NULL, posted_at TEXT,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE IF NOT EXISTS journal_entry_lines (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, journal_entry_id TEXT NOT NULL,
    account_code TEXT NOT NULL, debit REAL NOT NULL DEFAULT 0,
    credit REAL NOT NULL DEFAULT 0, cost_centre_id TEXT
  )''',
];

/// Physical hospital infrastructure, linked to the organisational units.
const List<String> _facilitiesSchema = [
  '''CREATE TABLE IF NOT EXISTS buildings (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    code TEXT NOT NULL, name TEXT NOT NULL, address TEXT,
    status TEXT NOT NULL DEFAULT 'active',
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE IF NOT EXISTS floors (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    building_id TEXT NOT NULL, code TEXT NOT NULL, name TEXT NOT NULL,
    level INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'active',
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_floors_building ON floors(building_id)''',
  '''CREATE TABLE IF NOT EXISTS rooms (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    floor_id TEXT NOT NULL, unit_id TEXT, code TEXT NOT NULL, name TEXT NOT NULL,
    room_type TEXT NOT NULL DEFAULT 'ward', status TEXT NOT NULL DEFAULT 'ready',
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_rooms_floor ON rooms(floor_id)''',
  '''CREATE INDEX IF NOT EXISTS idx_rooms_unit ON rooms(unit_id)''',
  '''CREATE TABLE IF NOT EXISTS medical_equipment (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    room_id TEXT, unit_id TEXT, asset_id TEXT NOT NULL, name TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT 'medical', manufacturer TEXT, serial_number TEXT,
    status TEXT NOT NULL DEFAULT 'operational',
    last_maintenance TEXT, next_maintenance TEXT,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_equipment_room ON medical_equipment(room_id)''',
  '''CREATE TABLE IF NOT EXISTS maintenance_requests (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    equipment_id TEXT, room_id TEXT, title TEXT NOT NULL,
    priority TEXT NOT NULL DEFAULT 'routine',
    status TEXT NOT NULL DEFAULT 'open', requested_by TEXT, assigned_to TEXT,
    resolution TEXT, resolved_at TEXT,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_maintenance_status ON maintenance_requests(status)''',
  '''CREATE TABLE IF NOT EXISTS cleaning_schedules (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    room_id TEXT NOT NULL, unit_id TEXT, frequency TEXT NOT NULL DEFAULT 'daily',
    assigned_to TEXT, status TEXT NOT NULL DEFAULT 'active',
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE IF NOT EXISTS cleaning_logs (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    room_id TEXT NOT NULL, bed_id TEXT, unit_id TEXT,
    cleaned_by TEXT, cleaned_at TEXT, inspected_by TEXT,
    status TEXT NOT NULL DEFAULT 'cleaning',
    created_at TEXT NOT NULL
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_cleaning_logs_room ON cleaning_logs(room_id)''',
];

const List<String> _nursingSchema = [
  '''CREATE TABLE IF NOT EXISTS nursing_dose_events (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    administration_id TEXT, drug_name TEXT NOT NULL, action TEXT NOT NULL,
    reason TEXT NOT NULL, witness TEXT NOT NULL DEFAULT '',
    actor TEXT NOT NULL, occurred_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_nursing_dose_patient ON nursing_dose_events(patient_id, occurred_at DESC)''',
  '''CREATE TABLE IF NOT EXISTS iv_records (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    solution TEXT NOT NULL, additive TEXT NOT NULL DEFAULT '',
    rate_ml_per_hour REAL NOT NULL DEFAULT 0,
    site TEXT NOT NULL DEFAULT '', started_at TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'running',
    stopped_at TEXT, stopped_by TEXT, stop_reason TEXT,
    started_by TEXT NOT NULL, notes TEXT NOT NULL DEFAULT '',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_iv_patient ON iv_records(patient_id, status, started_at DESC)''',
  '''CREATE TABLE IF NOT EXISTS nursing_notes (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    note_type TEXT NOT NULL DEFAULT 'progress',
    assessment TEXT NOT NULL DEFAULT '', intervention TEXT NOT NULL DEFAULT '',
    response TEXT NOT NULL DEFAULT '',
    status TEXT NOT NULL DEFAULT 'draft',
    authored_by TEXT NOT NULL, authored_at TEXT NOT NULL,
    signed_by TEXT, signed_at TEXT,
    amendment_of TEXT, amendment_reason TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_nursing_notes_patient ON nursing_notes(patient_id, status, authored_at DESC)''',
  '''CREATE TABLE IF NOT EXISTS shift_handovers (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    shift TEXT NOT NULL, handover_from TEXT NOT NULL, handover_to TEXT NOT NULL DEFAULT '',
    summary TEXT NOT NULL, pending_tasks TEXT NOT NULL DEFAULT '',
    risks TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT 'open',
    acknowledged_by TEXT, acknowledged_at TEXT,
    created_by TEXT NOT NULL, created_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_handover_patient ON shift_handovers(patient_id, status, created_at DESC)''',
  '''CREATE TABLE IF NOT EXISTS risk_assessments (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    assessment_type TEXT NOT NULL, score INTEGER NOT NULL DEFAULT 0,
    category TEXT NOT NULL DEFAULT '', findings TEXT NOT NULL DEFAULT '',
    actions TEXT NOT NULL DEFAULT '', assessed_by TEXT NOT NULL,
    assessed_at TEXT NOT NULL, next_review_at TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_risk_patient ON risk_assessments(patient_id, assessment_type, assessed_at DESC)''',
  '''CREATE TABLE IF NOT EXISTS fluid_balance (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    intake_ml INTEGER NOT NULL DEFAULT 0, output_ml INTEGER NOT NULL DEFAULT 0,
    fluid_type TEXT NOT NULL DEFAULT '', route TEXT NOT NULL DEFAULT 'oral',
    balance_note TEXT NOT NULL DEFAULT '', recorded_by TEXT NOT NULL,
    recorded_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_fluid_patient ON fluid_balance(patient_id, recorded_at DESC)''',
];

const List<String> _cpoeSchema = [
  '''CREATE TABLE IF NOT EXISTS medication_orders (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    encounter_id TEXT, order_set_id TEXT, formulary_id TEXT,
    drug_name TEXT NOT NULL, strength TEXT NOT NULL DEFAULT '',
    dose TEXT NOT NULL, route TEXT NOT NULL, frequency TEXT NOT NULL DEFAULT '',
    duration_days INTEGER NOT NULL DEFAULT 0, quantity INTEGER NOT NULL DEFAULT 0,
    refills INTEGER NOT NULL DEFAULT 0, indication TEXT NOT NULL DEFAULT '',
    priority TEXT NOT NULL DEFAULT 'routine', status TEXT NOT NULL DEFAULT 'pending',
    department_route TEXT NOT NULL DEFAULT 'pharmacy',
    ordered_by TEXT NOT NULL, ordered_at TEXT NOT NULL,
    verified_by TEXT, verified_at TEXT,
    discontinued_at TEXT, discontinue_reason TEXT,
    notes TEXT NOT NULL DEFAULT '',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_med_orders_patient ON medication_orders(patient_id, status, ordered_at DESC)''',
  '''CREATE INDEX IF NOT EXISTS idx_med_orders_status ON medication_orders(status, department_route)''',
  '''CREATE TABLE IF NOT EXISTS medication_order_events (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, order_id TEXT NOT NULL,
    patient_id TEXT NOT NULL, from_status TEXT NOT NULL, to_status TEXT NOT NULL,
    actor TEXT NOT NULL, reason TEXT NOT NULL DEFAULT '',
    context TEXT NOT NULL DEFAULT '{}', occurred_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_med_order_events_order ON medication_order_events(order_id, occurred_at DESC)''',
  '''CREATE TABLE IF NOT EXISTS order_sets (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, code TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL, category TEXT NOT NULL DEFAULT 'general',
    created_by TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'active',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE TABLE IF NOT EXISTS order_set_items (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, order_set_id TEXT NOT NULL,
    drug_name TEXT NOT NULL, strength TEXT NOT NULL DEFAULT '',
    dose TEXT NOT NULL, route TEXT NOT NULL, frequency TEXT NOT NULL DEFAULT '',
    duration_days INTEGER NOT NULL DEFAULT 0, sequence INTEGER NOT NULL DEFAULT 0,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_order_set_items_set ON order_set_items(order_set_id, sequence)''',
  '''CREATE TABLE IF NOT EXISTS interaction_rules (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, drug_a TEXT NOT NULL,
    drug_b TEXT NOT NULL, severity TEXT NOT NULL DEFAULT 'moderate',
    description TEXT NOT NULL DEFAULT '', recommendation TEXT NOT NULL DEFAULT '',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_interaction_pair ON interaction_rules(drug_a, drug_b)''',
];

const List<String> _pharmacySchema = [
  '''CREATE TABLE IF NOT EXISTS formulary_items (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, code TEXT NOT NULL,
    name TEXT NOT NULL, strength TEXT NOT NULL DEFAULT '', form TEXT NOT NULL DEFAULT '',
    unit TEXT NOT NULL DEFAULT 'tablet', route TEXT NOT NULL DEFAULT 'oral',
    category TEXT NOT NULL DEFAULT 'general', controlled INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL DEFAULT 'active', created_by TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT,
    UNIQUE(org_id, code)
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_formulary_code ON formulary_items(code, status)''',
  '''CREATE TABLE IF NOT EXISTS grn_sequence (
    org_id TEXT PRIMARY KEY, year INTEGER NOT NULL, next_value INTEGER NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE TABLE IF NOT EXISTS stock_batches (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, formulary_id TEXT NOT NULL,
    batch_number TEXT NOT NULL, expiry_date TEXT NOT NULL,
    quantity_on_hand INTEGER NOT NULL, quantity_received INTEGER NOT NULL,
    unit_cost REAL NOT NULL DEFAULT 0, location TEXT NOT NULL DEFAULT 'pharmacy',
    status TEXT NOT NULL DEFAULT 'available', received_at TEXT NOT NULL,
    received_by TEXT NOT NULL, grn_id TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_stock_fefo ON stock_batches(formulary_id, status, expiry_date)''',
  '''CREATE TABLE IF NOT EXISTS goods_receipts (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, grn_number TEXT NOT NULL UNIQUE,
    supplier TEXT NOT NULL, received_at TEXT NOT NULL, received_by TEXT NOT NULL,
    notes TEXT NOT NULL DEFAULT '', item_count INTEGER NOT NULL DEFAULT 0,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE TABLE IF NOT EXISTS dispensations (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    formulary_id TEXT NOT NULL, stock_batch_id TEXT NOT NULL,
    order_id TEXT, quantity INTEGER NOT NULL,
    route TEXT NOT NULL DEFAULT 'oral', frequency TEXT NOT NULL DEFAULT '',
    duration_days INTEGER NOT NULL DEFAULT 0,
    prescriber TEXT NOT NULL DEFAULT '', dispensed_by TEXT NOT NULL,
    dispensed_at TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'dispensed',
    controlled INTEGER NOT NULL DEFAULT 0, notes TEXT NOT NULL DEFAULT '',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_dispensations_patient ON dispensations(patient_id, dispensed_at DESC)''',
  '''CREATE INDEX IF NOT EXISTS idx_dispensations_batch ON dispensations(stock_batch_id)''',
  '''CREATE TABLE IF NOT EXISTS stock_events (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, formulary_id TEXT NOT NULL,
    stock_batch_id TEXT NOT NULL, event_type TEXT NOT NULL,
    quantity_before INTEGER NOT NULL, quantity_delta INTEGER NOT NULL,
    quantity_after INTEGER NOT NULL, patient_id TEXT NOT NULL DEFAULT '',
    reference_id TEXT NOT NULL DEFAULT '', actor TEXT NOT NULL,
    reason TEXT NOT NULL DEFAULT '', occurred_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_stock_events_batch ON stock_events(stock_batch_id, occurred_at DESC)''',
  '''CREATE TABLE IF NOT EXISTS controlled_drug_register (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, dispensation_id TEXT NOT NULL,
    formulary_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    quantity INTEGER NOT NULL, prescriber TEXT NOT NULL,
    witness TEXT NOT NULL DEFAULT '', dispensed_by TEXT NOT NULL,
    recorded_at TEXT NOT NULL, version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_controlled_register_drug ON controlled_drug_register(formulary_id, recorded_at DESC)''',
];

const List<String> _vaultSchema = [
  '''CREATE TABLE IF NOT EXISTS vault_config (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL UNIQUE, salt BLOB NOT NULL,
    verifier TEXT NOT NULL, kdf_iterations INTEGER NOT NULL,
    algorithm TEXT NOT NULL, created_by TEXT NOT NULL, created_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE TABLE IF NOT EXISTS vault_events (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, document_id TEXT,
    patient_id TEXT NOT NULL DEFAULT '', action TEXT NOT NULL,
    actor TEXT NOT NULL, reason TEXT NOT NULL DEFAULT '',
    context TEXT NOT NULL DEFAULT '{}', occurred_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_vault_events_document ON vault_events(document_id, occurred_at DESC)''',
];

/// LIMS specimen lifecycle. Defined once so fresh installs and additive v13
/// upgrades can never drift apart. A specimen is never silently deleted and
/// accession numbers come from a durable local sequence, not a clock.
const List<String> _limsSchema = [
  '''CREATE TABLE IF NOT EXISTS lab_specimens (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    order_id TEXT, test_code TEXT NOT NULL, test_name TEXT NOT NULL,
    specimen_type TEXT NOT NULL, container TEXT NOT NULL DEFAULT '',
    priority TEXT NOT NULL DEFAULT 'routine',
    status TEXT NOT NULL DEFAULT 'requested', accession_number TEXT,
    collected_by TEXT, collected_at TEXT,
    received_at TEXT, resulted_at TEXT, rejected_at TEXT,
    rejection_reason TEXT, result_id TEXT, notes TEXT NOT NULL DEFAULT '',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_specimens_patient ON lab_specimens(patient_id, collected_at DESC)''',
  '''CREATE INDEX IF NOT EXISTS idx_specimens_status ON lab_specimens(status, priority, collected_at)''',
  '''CREATE UNIQUE INDEX IF NOT EXISTS idx_specimens_accession ON lab_specimens(accession_number) WHERE accession_number IS NOT NULL''',
  '''CREATE TABLE IF NOT EXISTS specimen_events (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, specimen_id TEXT NOT NULL,
    patient_id TEXT NOT NULL, from_status TEXT NOT NULL, to_status TEXT NOT NULL,
    actor TEXT NOT NULL, reason TEXT NOT NULL DEFAULT '',
    context TEXT NOT NULL DEFAULT '{}', occurred_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_specimen_events_specimen ON specimen_events(specimen_id, occurred_at DESC)''',
  '''CREATE TABLE IF NOT EXISTS accession_sequence (
    org_id TEXT PRIMARY KEY, year INTEGER NOT NULL, next_value INTEGER NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
];

const List<String> _schema = [
  // Facilities & organization (multi-tenant anchor)
  // User accounts — identity is separate from entitlement and from role preview.
  '''CREATE TABLE users (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    username TEXT NOT NULL UNIQUE, full_name TEXT NOT NULL,
    role_id TEXT NOT NULL, authz_user_id TEXT NOT NULL,
    email TEXT, phone TEXT, active INTEGER NOT NULL DEFAULT 1,
    mfa_enabled INTEGER NOT NULL DEFAULT 1,
    permissions_json TEXT NOT NULL DEFAULT '{}',
    last_login_at TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX idx_users_role ON users(role_id)''',
  // Commercial entitlement — never a clinical access control.
  '''CREATE TABLE entitlement (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, state TEXT NOT NULL,
    expires_at TEXT, grace_until TEXT, reason TEXT, changed_by TEXT,
    banner_dismissed_until TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE TABLE organizations (
    id TEXT PRIMARY KEY, name TEXT NOT NULL, code TEXT NOT NULL,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE TABLE facilities (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, name TEXT NOT NULL, code TEXT NOT NULL,
    facility_type TEXT, address TEXT, phone TEXT,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  // Staff
  '''CREATE TABLE staff (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    first_name TEXT NOT NULL, last_name TEXT NOT NULL, role_template TEXT NOT NULL,
    email TEXT, phone TEXT, active INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  // Patients
  '''CREATE TABLE patients (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL,
    mrn TEXT NOT NULL UNIQUE, first_name TEXT NOT NULL, last_name TEXT NOT NULL,
    date_of_birth TEXT NOT NULL, sex TEXT NOT NULL, phone TEXT, address TEXT,
    sensitivity TEXT NOT NULL DEFAULT 'normal', status TEXT NOT NULL DEFAULT 'active',
    primary_provider_id TEXT,
    is_emergency INTEGER NOT NULL DEFAULT 0, merged_into TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX idx_patients_name ON patients(last_name, first_name)''',
  '''CREATE INDEX idx_patients_mrn ON patients(mrn)''',
  // Allergies
  '''CREATE TABLE allergies (
    id TEXT PRIMARY KEY, patient_id TEXT NOT NULL, substance TEXT NOT NULL,
    reaction TEXT, severity TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'active',
    verified_by TEXT, verified_at TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  // Phase 1 clinical record — vitals time series.
  '''CREATE TABLE vitals (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    encounter_id TEXT, recorded_at TEXT NOT NULL, recorded_by TEXT NOT NULL,
    systolic INTEGER, diastolic INTEGER, heart_rate INTEGER,
    respiratory_rate INTEGER, temperature_c REAL, spo2 INTEGER,
    weight_kg REAL, height_cm REAL, pain_score INTEGER,
    notes TEXT, source TEXT NOT NULL DEFAULT 'manual',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX idx_vitals_patient_time ON vitals(patient_id, recorded_at DESC)''',
  // Signed clinical notes; amendments are linked rows, never overwrites.
  '''CREATE TABLE clinical_notes (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    encounter_id TEXT, note_type TEXT NOT NULL, title TEXT NOT NULL,
    body TEXT NOT NULL, authored_by TEXT NOT NULL, authored_at TEXT NOT NULL,
    signed_by TEXT, signed_at TEXT, status TEXT NOT NULL DEFAULT 'draft',
    sensitivity TEXT NOT NULL DEFAULT 'normal', amended_from TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX idx_notes_patient_time ON clinical_notes(patient_id, authored_at DESC)''',
  '''CREATE TABLE problem_list (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    code TEXT, title TEXT NOT NULL, category TEXT NOT NULL DEFAULT 'diagnosis',
    onset_date TEXT, status TEXT NOT NULL DEFAULT 'active',
    severity TEXT NOT NULL DEFAULT 'moderate', notes TEXT,
    recorded_by TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX idx_problems_patient ON problem_list(patient_id, status)''',
  '''CREATE TABLE documents (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    encounter_id TEXT, title TEXT NOT NULL, document_type TEXT NOT NULL,
    file_name TEXT NOT NULL, mime_type TEXT NOT NULL, size_bytes INTEGER NOT NULL DEFAULT 0,
    sha256 TEXT NOT NULL, uri TEXT, status TEXT NOT NULL DEFAULT 'available',
    ciphertext BLOB, iv BLOB, crypto_algorithm TEXT, integrity_hash TEXT,
    encrypted_at TEXT, vault_status TEXT NOT NULL DEFAULT 'plaintext',
    uploaded_by TEXT NOT NULL, uploaded_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX idx_documents_patient ON documents(patient_id, uploaded_at DESC)''',
  ..._carePlanSchema,
  ..._vaultSchema,
  ..._limsSchema,
  ..._pharmacySchema,
  ..._cpoeSchema,
  ..._nursingSchema,
  ..._reportingSchema,
  ..._organisationSchema,
  ..._facilitiesSchema,
  ..._supplySchema,
  ..._governanceSchema,
  ..._wardShiftSchema,
  ..._bedChargeSchema,
  '''CREATE TABLE appointments (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    appointment_type TEXT NOT NULL, department TEXT NOT NULL,
    scheduled_at TEXT NOT NULL, duration_minutes INTEGER NOT NULL DEFAULT 30,
    provider_id TEXT, reason TEXT, status TEXT NOT NULL DEFAULT 'booked',
    checked_in_at TEXT,
    cancelled_at TEXT, completed_at TEXT, no_show_at TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX idx_appointments_time ON appointments(scheduled_at)''',
  '''CREATE TABLE queue_entries (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    encounter_id TEXT, queue_type TEXT NOT NULL, department TEXT NOT NULL,
    priority TEXT NOT NULL DEFAULT 'routine', status TEXT NOT NULL DEFAULT 'waiting',
    position INTEGER NOT NULL DEFAULT 0, checked_in_at TEXT NOT NULL,
    called_at TEXT, started_at TEXT, completed_at TEXT, cancelled_at TEXT, notes TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX idx_queue_active ON queue_entries(department, status, position)''',
  '''CREATE TABLE consents (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    consent_type TEXT NOT NULL, purpose TEXT NOT NULL,
    granted INTEGER NOT NULL DEFAULT 1, granted_at TEXT NOT NULL,
    expires_at TEXT, withdrawn_at TEXT, witness_name TEXT,
    recorded_by TEXT NOT NULL, notes TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX idx_consents_patient ON consents(patient_id, consent_type)''',
  '''CREATE TABLE patient_identifiers (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    identifier_type TEXT NOT NULL, value TEXT NOT NULL,
    verified INTEGER NOT NULL DEFAULT 0,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT,
    UNIQUE(identifier_type, value)
  )''',
  '''CREATE INDEX idx_identifiers_patient ON patient_identifiers(patient_id)''',
  // Patient identity integrity (v10): emergency registration, non-destructive
  // merge aliases and reviewer/justification history.
  '''CREATE TABLE IF NOT EXISTS patient_aliases (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, alias_patient_id TEXT NOT NULL,
    canonical_patient_id TEXT NOT NULL, alias_mrn TEXT, alias_name TEXT,
    reason TEXT NOT NULL DEFAULT '', merged_by TEXT NOT NULL, merged_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT,
    UNIQUE(alias_patient_id)
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_aliases_canonical ON patient_aliases(canonical_patient_id)''',
  '''CREATE TABLE IF NOT EXISTS merge_history (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL,
    survivor_id TEXT NOT NULL, absorbed_id TEXT NOT NULL,
    survivor_mrn TEXT, absorbed_mrn TEXT,
    reason TEXT NOT NULL, reviewer TEXT NOT NULL, approved_at TEXT NOT NULL,
    moved_counts TEXT NOT NULL DEFAULT '{}',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
    synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX IF NOT EXISTS idx_merge_history_survivor ON merge_history(survivor_id)''',
  // Beds (ADT)
  '''CREATE TABLE beds (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    ward TEXT NOT NULL, label TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'free',
    patient_id TEXT, encounter_id TEXT,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  '''CREATE INDEX idx_beds_ward ON beds(ward)''',
  // Encounters (ADT)
  '''CREATE TABLE encounters (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    patient_id TEXT NOT NULL, encounter_type TEXT NOT NULL, status TEXT NOT NULL,
    ward TEXT, bed TEXT, admitted_at TEXT, discharged_at TEXT,
    attending_id TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX idx_encounters_patient ON encounters(patient_id)''',
  // Orders
  '''CREATE TABLE orders (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL, encounter_id TEXT,
    order_type TEXT NOT NULL, name TEXT NOT NULL, details TEXT, priority TEXT NOT NULL DEFAULT 'routine',
    status TEXT NOT NULL DEFAULT 'pending', ordered_by TEXT NOT NULL, ordered_at TEXT NOT NULL,
    due_at TEXT, completed_at TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  // Medication administration
  '''CREATE TABLE medication_administrations (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    medication TEXT NOT NULL, dose TEXT NOT NULL, route TEXT NOT NULL,
    scheduled_at TEXT NOT NULL, given_at TEXT, given_by TEXT, status TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  // Lab results (immutable; amendments are separate rows)
  '''CREATE TABLE lab_results (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    test_code TEXT NOT NULL, test_name TEXT NOT NULL, value TEXT NOT NULL, unit TEXT,
    reference_range TEXT, flag TEXT NOT NULL DEFAULT 'normal', status TEXT NOT NULL DEFAULT 'final',
    amended_from TEXT, amendment_reason TEXT, specimen_id TEXT,
    resulted_by TEXT, resulted_at TEXT NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX idx_results_patient ON lab_results(patient_id, resulted_at DESC)''',
  '''CREATE INDEX idx_results_specimen ON lab_results(specimen_id)''',
  // Billing claims — NHIA/NHIS insurance fields are first-class, not notes.
  '''CREATE TABLE claims (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    patient_id TEXT NOT NULL, encounter_id TEXT, claim_number TEXT NOT NULL UNIQUE,
    scheme TEXT NOT NULL, bill_type TEXT NOT NULL DEFAULT 'insurance',
    payer_member_id TEXT, provider_code TEXT,
    diagnosis_codes TEXT, service_codes TEXT,
    amount REAL NOT NULL, currency TEXT NOT NULL DEFAULT 'GHS',
    status TEXT NOT NULL, submitted_at TEXT,
    approved_amount REAL, rejection_reason TEXT, paid_at TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  // Charge capture — line items that can be grouped into a claim.
  '''CREATE TABLE charges (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, patient_id TEXT NOT NULL,
    encounter_id TEXT, claim_id TEXT,
    service_code TEXT NOT NULL, service_name TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT 'service',
    quantity REAL NOT NULL DEFAULT 1, unit_price REAL NOT NULL, amount REAL NOT NULL,
    status TEXT NOT NULL DEFAULT 'captured', captured_by TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  '''CREATE INDEX idx_charges_patient ON charges(patient_id)''',
  '''CREATE INDEX idx_charges_claim ON charges(claim_id)''',
  // Facility rule registry — critical rules are locked, others configurable.
  '''CREATE TABLE facility_rules (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, facility_id TEXT NOT NULL,
    policy_id TEXT NOT NULL, name TEXT NOT NULL, description TEXT NOT NULL,
    effect TEXT NOT NULL, scope TEXT NOT NULL,
    critical INTEGER NOT NULL DEFAULT 0, enabled INTEGER NOT NULL DEFAULT 1,
    test_user TEXT, test_action TEXT NOT NULL,
    test_patient TEXT, test_facility TEXT,
    test_context TEXT NOT NULL DEFAULT '{}',
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  // Conflict review queue — human decision is mandatory; arbiter only advises.
  '''CREATE TABLE conflict_cases (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, data_type TEXT NOT NULL,
    rule_id TEXT, mechanism TEXT, review_role TEXT,
    patient_id TEXT, summary TEXT NOT NULL, candidates TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'open', assigned_to TEXT,
    arbiter_result TEXT, arbiter_detail TEXT,
    resolution TEXT, resolution_note TEXT, resolved_by TEXT, resolved_at TEXT,
    version INTEGER NOT NULL DEFAULT 1,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL, synced_at TEXT, origin_node TEXT
  )''',
  // Sync outbox — durable queue; never on the clinical interaction path.
  '''CREATE TABLE outbox (
    id TEXT PRIMARY KEY, entity TEXT NOT NULL, entity_id TEXT NOT NULL,
    operation TEXT NOT NULL, payload TEXT NOT NULL, attempts INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL, synced_at TEXT
  )''',
  // Node registry — every workstation holds a replica; the cloud node is a bridge.
  '''CREATE TABLE nodes (
    id TEXT PRIMARY KEY, name TEXT NOT NULL, role TEXT NOT NULL,
    address TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'online',
    last_synced_at TEXT, pending_count INTEGER NOT NULL DEFAULT 0,
    replicated_count INTEGER NOT NULL DEFAULT 0,
    schema_version TEXT NOT NULL, policy_version TEXT NOT NULL,
    protocol_version TEXT NOT NULL, is_local INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL, updated_at TEXT NOT NULL
  )''',
  // Audit log (append-only, hash-chained)
  '''CREATE TABLE audit_log (
    id TEXT PRIMARY KEY, org_id TEXT NOT NULL, actor_id TEXT NOT NULL,
    actor_name TEXT, action TEXT NOT NULL, resource TEXT, patient_id TEXT,
    policy_id TEXT, decision INTEGER NOT NULL, reason TEXT, context TEXT,
    occurred_at TEXT NOT NULL, sequence INTEGER NOT NULL DEFAULT 0,
    prev_hash TEXT, hash TEXT
  )''',
  '''CREATE INDEX idx_audit_occurred ON audit_log(occurred_at)''',
  '''CREATE INDEX idx_audit_decision ON audit_log(decision)''',
  '''CREATE INDEX idx_audit_sequence ON audit_log(sequence)''',
  // Preferences (facility-defined rules, layout, a11y)
  '''CREATE TABLE preferences (
    key TEXT PRIMARY KEY, value TEXT NOT NULL, scope TEXT NOT NULL DEFAULT 'device',
    updated_at TEXT NOT NULL
  )''',
];

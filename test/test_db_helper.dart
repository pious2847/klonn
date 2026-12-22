import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'dart:io';

import 'package:klonn/data/app_database.dart';
import 'package:klonn/data/app_repository.dart';

/// Reset all seeded tables so repository tests are isolated, then reseed.
/// Tests share one SQLite file on disk, so each must start from a clean state.
Future<AppRepository> resetAndSeed() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  await AppDatabase().close();
  // Unique file per test isolate so parallel test files cannot race.
  final dir = await databaseFactory.getDatabasesPath();
  final path = '$dir${Platform.pathSeparator}klonn_test_${DateTime.now().microsecondsSinceEpoch}.db';
  AppDatabase().testPath = path;
  final Database db = await AppDatabase().database;
  for (final table in [
    'audit_log', 'outbox', 'nodes', 'preferences', 'entitlement', 'users',
    'facility_rules', 'conflict_cases', 'charges', 'claims',
    'lab_results', 'medication_administrations', 'orders', 'encounters',
    'vitals', 'clinical_notes', 'problem_list', 'documents',
    'care_plans', 'care_plan_goals', 'care_plan_interventions',
    'care_plan_status_history', 'programme_enrolments',
    'lab_specimens', 'specimen_events', 'accession_sequence',
    'vault_config', 'vault_events',
    'formulary_items', 'grn_sequence', 'stock_batches', 'goods_receipts',
    'dispensations', 'stock_events', 'controlled_drug_register',
    'nursing_dose_events', 'iv_records', 'nursing_notes', 'shift_handovers',
    'risk_assessments', 'fluid_balance',
    'medication_orders', 'medication_order_events', 'order_sets',
    'order_set_items', 'interaction_rules',
    'appointments',
    'queue_entries', 'consents', 'patient_identifiers',
    'patient_aliases', 'merge_history',
    'beds', 'allergies', 'patients', 'staff', 'facilities', 'organizations',
    'shift_assignments', 'shift_rosters', 'shift_templates',
    'employee_assignments', 'employees', 'positions', 'units', 'departments',
    'cleaning_logs', 'cleaning_schedules', 'maintenance_requests',
    'medical_equipment', 'rooms', 'floors', 'buildings',
    'journal_entry_lines', 'journal_entries', 'purchase_order_lines',
    'purchase_orders', 'requisition_items', 'purchase_requisitions',
    'chart_of_accounts', 'cost_centres', 'stores', 'suppliers',
    'delegated_permissions', 'quality_indicators', 'incident_reports',
    'notifications', 'ward_shift_sessions', 'bed_day_captures',
  ]) {
    await db.delete(table);
  }
  final repo = AppRepository();
  await repo.seed();
  await repo.seedBeds();
  return repo;
}

# Build and workspace conventions

## Prerequisites

- Flutter 3.44.5 (stable), Dart 3.12.2, Windows desktop build toolchain.
- Path environment gives `flutter` from `C:\flutter\bin`.

## Commands

```powershell
cd "C:\Users\Code-D\OneDrive\Desktop\DEV\Flutter\Klonn"
flutter pub get
flutter analyze      # must be: No issues found
flutter test         # must pass
flutter build windows --debug
flutter run -d windows
```

## Conventions

- **Import paths**: screens in `lib/screens/` import `../models/...`,
  `../state/...`, `../theme/...`, `../widgets/...` and sibling screens
  directly. `lib/models/nav_catalog.dart` must import `models.dart`.
- **State**: `AppState extends ChangeNotifier`, provided once at the root.
  Persisted keys are prefixed `klonn_`.
- **Design tokens**: colours and type come from `lib/theme/klonn_theme.dart`.
  The painted prototype uses the same palette
  (`research/prototype/HMS_Prototype.html` `:root` variables).
- **Sidebar**: `KlonnRail` owns expanded (icon + label) and collapsed
  (icon-only, `Tooltip` label on hover) states. The toggle is a button
  (`Collapse`/`Expand`) and `Ctrl+B`. State is persisted in
  `shared_preferences` as `klonn_rail_collapsed`.
- **Onboarding**: `GuideDialog` shows on first run and is re-openable from the
  sidebar "?" and topbar "?". Seen-once is persisted as `klonn_guide_seen`.
- **Local database**: `lib/data/app_database.dart` (SQLite via FFI) + `app_repository.dart`.
  Seed data is idempotent (`ConflictAlgorithm.replace`). Screens never write SQL.
  Every table carries version + sync metadata for the later online target.
- **Design system**: `lib/design/` — blended panels (`KPanel`), inline stat bands
  (`KStatStrip`), and the centrepiece `KDataTable<T>` with sort/search/filter
  chips/pagination/density/row-selection/column toggles. No floating shadows.
- **Modules built**: split-screen login (`screens/login_screen.dart`), role-aware
  Command Center (`features/dashboard/`), patient directory (`features/patients/`),
  full Patient Chart (`screens/chart_screen.dart` + `features/patients/chart_data.dart`
  — structured SOAP templates, offline ICD-10 lookup, versioned draft editing,
  signed notes and linked amendments),
  Triage & Queue (`features/triage/` — appointments and waiting-room worklist,
  booking, walk-in check-in, call/start/complete/cancel, explicit state machines),
  Care Plans & Programmes (`features/careplans/` — longitudinal plans, goals,
  interventions, append-only history and an offline disease-programme register),
  ADT / bed board (`features/adt/` — admit/transfer/discharge, 24 beds, v2 schema),
  Orders/CPOE (`features/orders/` — create with allergy decision support, status workflow),
  Medication admin (`features/meds/` — MAR, five-rights gate, administration record),
  Lab results (`features/lab/` — entry, critical ack, amendment with retained original),
  Specimens / LIMS (`features/lims/` — request, collect, accession, receive,
  reject and result a specimen with a durable chain of custody),
  Billing & claims (`features/billing/` — charge capture, NHIA/NHIS fields,
  versioned claim workflow, local export payload, v3 schema),
  Conflict Review (`features/conflicts/` — v4 schema, registry-backed arbiter,
  dry runs, side-by-side candidates, accountable human resolution),
  Sync & Nodes (`features/sync/` — v5 schema, node registry, durable outbox,
  version gate, LAN/WAN simulation, quarantine),
  Access & Roles (`features/access/` — v6 schema, facility rule registry,
  live decision console, dry-run vectors, role matrix, configurable permits),
  Durable Audit (`features/audit/` — v7 schema, append-only hash chain,
  verification, filters, detail view and local export batch),
  Users & Access (`features/users/` — v8 schema, named accounts, role
  assignment, permission overrides and audited lifecycle),
  Entitlement (`features/entitlement/` — validated four-state engine,
  guaranteed clinical capabilities, audited transitions),
  Settings (`features/settings/` — live a11y/density, notifications,
  facility profile, backup and restore drill).
- **Authorization rules**: facility administrators may enable/disable only
  non-critical permits. Critical forbids and emergency break-glass are locked
  in both the repository and the engine (`AuthzEngine.criticalPolicies`), so a
  direct database write cannot relax a safety rule. Every rule carries a
  reproducible dry-run vector; dry runs write nothing. The committed disabled
  set is cached in device preferences so startup never waits on SQLite; a
  toggle calls `AppState.reloadFacilityRules()` to update every module.
- **Billing rules**: claim amounts are always summed from captured `charges`
  lines, never typed by hand. The workflow is
  `draft → submitted → approved → paid`, with `rejected → draft` and a mandatory
  rejection reason. Rejecting a paid claim is impossible. Charges and claims are
  never deleted; a voided line is retained for audit. When the licence is
  expired, `BillingScreen(commercialReadOnly: true)` disables mutations but
  keeps read/search/export working — clinical care is never affected.
- **Currency**: claims are in Ghana cedis (`GHS`, rendered `₵`). Export payloads
  declare `currency: 'GHS'` and use format `klonn-nhia-claim-batch/1`.
- **Conflict rules**: `lib/conflict/conflict_arbiter.dart` is a typed port of
  `research/spikes/conflict-rules.json`. It ADVISES only — `HUMAN_REVIEW` is a
  first-class abstention and can never be stored as a clinical fact. The UI
  writes a resolution only through `resolveConflictWithReview()`, which requires
  a named reviewer, a decision and a note, and refuses to change a resolved
  case. All 15 Python spike vectors are mirrored in
  `test/conflict_arbiter_test.dart`. Conflict Review stays available when the
  licence is expired; it is a clinical safety function, not a commercial one.
- **Sync rules**: `outbox` is a durable queue and transport is a separate step
  — never on the clinical interaction path. `drainOutbox()` is currently a
  **local transport simulation** (acknowledges deltas and refreshes reachable
  nodes); no real LAN/cloud channel exists yet. An unreachable node is never
  optimistically marked as synced. `quarantined` requires explicit re-verification
  before restore. All schema/policy/entitlement/protocol versions are shown and
  checked before replication. Data-layer operations live in `AppRepository`;
  the online SQL URL will be added as a second target, not a rewrite.
- **Entitlement**: `lib/entitlement/entitlement.dart` is the validated state
  machine. Commercial state is stored in `entitlement` and cached in
  preferences; changing it never signs out, clears work or removes a clinical
  capability. `AppState.can(capability)` is the single query point.
- **Patient identity (v10)**: durable MRNs, typed identifier registry, duplicate
  candidates, unidentified emergency registration with verified conversion, and
  justified non-destructive merges. Absorbed records remain as aliases with a
  reviewer, reason and timestamp; `totalMoved` counts moved clinical rows, not
  the bookkeeping entry.
- **Clinical record (v17)**: `vitals`, `clinical_notes`, `problem_list`,
  `documents`, `appointments`, `queue_entries`, `consents` and
  `patient_identifiers` are append-oriented. Vitals are never overwritten;
  signed notes are terminal and amendments are linked rows; draft-only edits use
  an optimistic version check and cannot overwrite a note signed elsewhere.
  Consent withdrawal keeps the original grant. Appointments and queue entries
  have explicit state machines with no silent jumps and terminal timestamps
  (`checked_in_at`, `called_at`, `started_at`, `completed_at`, `cancelled_at`,
  `no_show_at`). `patientRows()` carries identity-quality indicators so the
  directory never needs to invent them. `nextMrn()` derives the next number
  from the durable register, not a clock.
- **Care plans (v12)**: `care_plans`, `care_plan_goals`,
  `care_plan_interventions`, `care_plan_status_history` and
  `programme_enrolments` make longitudinal work explicit. A plan can only move
  active → completed/cancelled with a reason and a named actor; goals and
  interventions have their own terminal states and can never be reopened.
  Reviews and status changes append history rows rather than overwriting the
  plan. The offline catalogue in `lib/domain/disease_programmes.dart` supplies
  stages and review intervals for NCD, HIV, TB and antenatal follow-up without
  needing a network. Plan writes are patient-scoped (`writePlan`), audited and
  visible in the chart timeline; entitlement state is never consulted.
- **LIMS specimens (v13)**: `lab_specimens`, `specimen_events`,
  `accession_sequence` and `lab_results.specimen_id` implement the physical
  chain of custody. Accession numbers are issued from a durable per-year
  sequence inside a transaction, so offline workstations cannot collide.
  Transitions are explicit and terminal states are immutable; rejection
  reasons are retained. `writeSpecimen` is patient-scoped and clinical-role
  scoped in the policy engine, and every transition is mirrored to the audit
  chain and the chart timeline.
- **Encrypted document vault (v14)**: `vault_config` stores only a random salt,
  a key verifier and the KDF policy — never the passphrase. `documents` gained
  encryption metadata (`ciphertext`, `iv`, `digest`, `vault_status`,
  `crypto_algorithm`). AES-256-GCM provides authenticated encryption;
  PBKDF2-HMAC-SHA256 (210k iterations) derives the session key in memory.
  Corrupt ciphertext fails verification and the document is quarantined with
  the original bytes retained, not deleted. `writeVault` is patient-scoped and
  care-team scoped; every vault event is audited. Vault state is entirely
  optional to clinical work — entitlement, lockout and forgotten passphrase
  can never stop charting, triage or orders.
- **Pharmacy (v15)**: `formulary_items`, `grn_sequence`, `stock_batches`,
  `goods_receipts`, `dispensations`, `stock_events` and
  `controlled_drug_register` implement real inventory. FEFO selection picks
  the earliest-expiry usable batch atomically under a version check; a
  dispense writes a terminal record, decrements the batch and appends a
  before/after stock event in one transaction. Controlled drugs cannot be
  dispensed without a witness and are written to the register. Quarantine and
  signed adjustments append events and never rewrite history. `writePharmacy`
  is patient-scoped and care-team scoped; lab and billing roles are denied.
- **Structured CPOE (v16)**: `medication_orders` holds dose/route/frequency/
  duration, priority, indication and department routing. Transitions
  pending → verified → active → completed and reason-required discontinue/
  cancel are guarded by a version check and appended to
  `medication_order_events` and the audit chain. `order_sets` and
  `order_set_items` provide reusable protocols. `interaction_rules` is a
  bounded offline advisory catalogue — checks never throw and never block an
  order. `writeOrder` is patient-scoped to prescribers (physician/nurse).
- **Nursing depth (v17)**: `nursing_dose_events`, `iv_records`,
  `nursing_notes`, `shift_handovers`, `risk_assessments` and `fluid_balance`
  capture the ward-level work that surrounds prescribing. Refused and
  withheld doses are never deleted; IVs follow running → stopped with a
  reason; nursing notes are drafted, signed and then only amendable; shift
  handovers require acknowledgement; risk scores compute low/moderate/high
  bands; net fluid is derived from entries rather than stored. `writeNursing`
  is patient-scoped to nurses, physicians and midwives.
- **Clinical documentation**: `lib/domain/clinical_templates.dart` renders
  configurable SOAP-style headings into the existing immutable note body;
  `StructuredNote.fromAnyTemplate` reads every known heading so changing a
  template never hides older content, and `isStructured` prevents a free-text
  draft being silently narrowed when reopened. `lib/domain/icd10_catalog.dart`
  is an explicitly bounded offline reference for type-ahead and validation —
  not an official complete WHO/ICD classification. Duplicate appointment
  check-in is refused while a visit is active; the queue never caches a second
  worklist.
- **Chart and directory**: `AppState.selectedPatientId` is the only source of
  the chart patient. Selecting a patient in the directory retargets the chart
  through `selectPatient(id)`. Sensitive notes and consent entries are masked
  when `viewSensitive` denies; the timeline still shows a withheld marker so
  the record is not silently incomplete.
- **Backup**: `AppRepository.createBackup()` snapshots 58 tables with a SHA-256
  integrity hash. `restoreBackup(dryRun: true)` is non-destructive; a real
  restore needs `allowOverwrite: true` and takes a pre-restore snapshot first.
- **Settings**: `AppState` persists a11y, density, notifications and facility
  profile in one preference blob. `main.dart` rebuilds the theme from it;
  `KlonnTheme.light()` applies font scale, contrast, density and reduced motion.
- **Authorization**: `lib/authz/` is a faithful Dart port of the validated
  reference PDP. Forbids are evaluated first and always win; default is deny;
  every decision returns `(allowed, policyId, reason)`. Clinical plan writes
  use the additional patient-scoped `writePlan` action; billing and lab roles
  are denied by default for plans; specimen work uses `writeSpecimen` and permits the lab role; vault writes use `writeVault`; pharmacy writes use `writePharmacy`; orders use `writeOrder`; nursing writes use `writeNursing`. Break-glass remains the only emergency route.
  - Screens must call `app.decide(action:..., patientId:...)` — never read a
    static boolean such as `role.sensitive`. `decide()` keeps a short in-memory
    session cache and appends the durable hash-chained audit event; the Audit
    screen reads SQLite, not the cache. `AppState.auditFlushed` is the test
    hook for pending writes.
  - Audit rows are never edited or deleted. `AuditChain.verify()` detects both
    modification and removal; a filtered export still verifies against the
    complete chain.
  - `RoleProfile.authzUserId` maps the UI role preview to a user in the graph.
  - The 18 spike vectors are mirrored in `test/authz_engine_test.dart`;
    `test/authz_ui_test.dart` proves context changes flip decisions.
  - When replacing the reference engine with Cedar/OpenFGA, keep the decision
    shape and the `AuthZEN`-style `AuthzContext` envelope unchanged.

## Do not

- Do not put `Positioned` inside a `Row`; in the collapsed rail the badge is
  placed on a `Stack`.
- Do not let a `SharedPreferences` read block startup; `AppState.load()` wraps
  it in a try/catch and falls back to defaults.
- Do not open SQLite from `AppState.load()`: the database path lookup hangs in
  the widget-test binding. Persist small committed settings in
  `SharedPreferences` and read them at startup instead; load rules only when a
  module asks or after an explicit toggle.
- Do not hard-code a role's navigation in a screen; read `app.role.nav`.
- Do not mark a task done with analyzer errors or failing tests.
- **Never** write `setState(() => _future = repo.someQuery())`: the callback
  returns a `Future`, which Flutter asserts against and which corrupts the
  element tree (`_elements.contains(element)` red screen on navigation).
  Always use a block body:
  ```dart
  void _reload() {
    setState(() {
      _future = repo.someQuery();
    });
  }
  ```
  `test/navigation_smoke_test.dart` walks all 16 modules and guards this.
- Initialize `TabController` in `initState()`, not in a `late final` field
  initializer. A screen can be disposed before its loading future completes;
  a lazily created controller would then be built from a deactivated context.
- `KDataTable.trailingWidth` defaults to 60 for icon-only actions. Screens with
  labelled row actions must widen it (Triage uses 250) so the action row cannot
  overflow.
- `KDataTable` builds its page-size dropdown from the default options plus the
  caller's `initialRowsPerPage`. Chart and Command Center use 6, Entitlement
  uses 10; a hard-coded 8/15/25 list made Flutter assert that the current value
  had no matching item. `test/data_table_test.dart` guards both.
- Dialog forms must survive the accessibility text scale. The Triage booking
  dialog derives its clinic/visit-type widths from available space instead of
  fixed 410/145 boxes, and `test/triage_workflow_test.dart` pumps it at 1.3x to
  guard against right-overflow stripes.
- Widget tests that touch the database must call `sqfliteFfiInit()` and set
  `databaseFactory = databaseFactoryFfi` at the top of `main()`, outside the
  fake-async `testWidgets` zone. Direct `await resetAndSeed()` inside
  `testWidgets` hangs the runner; use `await tester.runAsync(resetAndSeed)` and
  wrap repository reads the same way.
- DB tests use an isolated file per test isolate via `AppDatabase().testPath`
  set by `resetAndSeed()` in `test/test_db_helper.dart` — needed because Flutter
  runs test files in parallel and share one default DB path.
- Login pane must never use a `Spacer` inside a bounded column — see the
  `SingleChildScrollView` + `ConstrainedBox(minHeight)` pattern in `login_screen.dart`;
  `test/login_overflow_test.dart` guards 4 window sizes.
- If `flutter build windows` fails in `INSTALL.vcxproj` with "cannot copy
  kernel_blob.bin / Invalid argument", a running `klonn.exe` is locking it.
  Stop it (`Stop-Process -Name klonn -Force`) and rebuild. Not a code fault.

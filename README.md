# Klonn — by Tovo Labs

Offline-first hospital management system for Windows, built on a facility-defined
authorization model that keeps clinical care running through network, internet
and licence failure.

> Durable copy of the workspace is at
> `C:\Users\Code-D\OneDrive\Desktop\DEV\Flutter\Klonn`.

## Brand and product naming

- **Product**: **Klonn**
- **Company**: **Tovo Labs**
- **Workspace**: branch, build commands and package/executable name `klonn`
- **Windows package / executable**: `klonn.exe` under
  `build\windows\x64\runner\Debug\`

**Why Klonn**: "klon" reads as *clone* — every node holds a copy of the record —
in a word short enough for title bars, file paths and taskbar labels. It is not
a common product name, sits well beside the "Tovo Labs" identity, and leaves
room for subtitles such as "Klonn · offline-first clinical system".

A candidate shortlist lives in `research/reports/NAMING.md` so the working name
can be changed in a single pass if a formal trademark search later calls for it.
The public brand read is **Klonn — by Tovo Labs**.

## Where everything is

```
Klonn/
├─ lib/                         Flutter application (Windows desktop)
│  ├─ main.dart                 Provider + AppState entry
│  ├─ theme/klonn_theme.dart    "calm clinical premium" palette + type
│  ├─ design/                   blended tokens, panels, stat strips, KDataTable
│  ├─ data/                     SQLite schema + repository (v22)
│  ├─ domain/models.dart        clinical record, billing and conflict models
│  ├─ authz/                    Dart port of the validated policy engine
│  ├─ conflict/                 registry-backed conflict arbiter (advisory only)
│  ├─ features/                 dashboard, patients, triage, adt, orders, meds, lab, billing, conflicts, sync, access, audit, users, entitlement, settings
│  ├─ models/                   NavItem, RoleProfile, navigation catalogue, live-assignment nav entitlement
│  ├─ state/app_state.dart      role, page, expiry, collapse, guide-once
│  ├─ widgets/klonn_rail.dart   collapsible sidebar; collapsed shows icon + tooltip
│  ├─ widgets/guide_dialog.dart first-run onboarding + re-openable quick guide
│  ├─ widgets/break_glass_dialog.dart
│  └─ screens/                  shell, chart and 16 role-aware nav destinations
├─ test/widget_test.dart        renders shell; collapsing flips icon-only rail
├─ research/
│  ├─ reports/                  recon dossier, foundation blueprint, naming notes
│  ├─ spikes/                   runnable authz / conflict / continuity spikes
│  └─ prototype/HMS_Prototype.html  the validated clickable visual contract
├─ docs/                        build notes, decisions, conventions
└─ windows/                     generated 3D/Windows runner
```

The research, spikes, decisions and prototype were moved here intact from the
earlier scratch workspace and are the design of record. `research/prototype/HMS_Prototype.original-backup.html`
is the pre-rebrand snapshot.

## Run

```powershell
flutter pub get
flutter test
flutter run -d windows
```

`flutter analyze` must report no issues before a change is offered as done.
`test/navigation_smoke_test.dart` opens every module in one session and must
stay green — it guards against widget-tree crashes on navigation.

The Windows window opens centred on the monitor's work area (taskbar excluded)
rather than at the top-left corner; placement is handled in
`windows/runner/main.cpp`.

## Keyboard

| Shortcut | Action |
|---|---|
| `Ctrl+B` | Collapse / expand the sidebar |

## State today

- **Live authorization engine** in `lib/authz/`: a Dart port of the validated
  reference PDP (two engines, forbid-wins, default-deny, explainable decisions).
  All 18 spike vectors pass against it (`test/authz_engine_test.dart`).
- **Patient Chart** is now a real clinical record: a merged timeline, vitals
  trend, signed notes with linked amendments, problem list, document index,
  consent register and appointment/queue history. Record and sensitive-field
  visibility still come from live `viewRecord` / `viewSensitive` decisions, with
  the policy ID and reason shown on screen. Selecting a patient in the directory
  retargets the chart; no chart patient is hard-coded. Structured SOAP-style
  drafts, versioned draft editing, a bounded offline ICD-10 lookup and linked
  amendments now sit on the same immutable note store.
- **Phase 1 clinical record slice** — schema v9 adds append-only vitals, signed
  notes, problem list, document digests, appointments, queue state machines,
  consent events and a typed identifier registry. MRNs come from the durable
  register, duplicate registrations are flagged but never auto-merged, and
  consent withdrawal retains the original grant.
- **Patient identity (v10)** — emergency registration with verified conversion
  and justified non-destructive merges. The absorbed record stays as an alias
  with reviewer, reason and timestamp; clinical rows move to the survivor.
- **Triage & Queue (v11)** — a dedicated role-aware worklist for appointments
  and the waiting room. Booking, walk-in check-in, call/start/complete/cancel,
  duplicate check-in protection, terminal timestamps and audit events all use
  the existing clinical state machines. No separate worklist is cached.
- **Care plans & disease programmes (v12)** — a longitudinal worklist of
  actionable plans, measurable goals, assigned interventions and append-only
  status history. Offline programme catalogues (diabetes, hypertension, HIV,
  TB, antenatal and general) carry stages and review defaults. Plan writes are
  patient-scoped, policy-checked (`writePlan`), attributed to a named actor,
  audited and reflected in the chart timeline. The patient chart shows active
  plans and enrolments; entitlement state never affects clinical access.
- **LIMS specimen lifecycle (v13)** — a worklist for requested, collected,
  accessioned, received, resulted and rejected specimens. Accession numbers
  come from a durable local sequence; every transition is attributed, audited
  and appended to a chain-of-custody view. Released results link back to the
  specimen, and the whole flow works with the network unplugged.
- **Encrypted document vault (v14)** — seals local files as AES-256-GCM
  ciphertext with PBKDF2-HMAC-SHA256 key derivation. The passphrase is held in
  memory only and never written to disk; verification failures quarantine the
  document rather than deleting it. Configuration, unlock, read and quarantine
  events are append-only and attributed. A locked or forgotten vault never
  blocks clinical work or signs a user out.
- **Pharmacy & formulary (v15)** — a formulary catalogue, FEFO stock batches,
  goods-received notes, dispensing with atomic batch deduction and controlled-
  drug witness/register entries. Every stock movement is an attributed,
  append-only ledger event; quarantined batches are retained and excluded from
  FEFO. `writePharmacy` is patient-scoped to the care team.
- **Structured CPOE (v16)** — medication orders with dose, route, frequency
  and duration; explicit pending → verified → active → completed workflow plus
  reason-required discontinue/cancel; reusable order sets; and a bounded
  offline interaction catalogue that advises but never silently blocks a
  prescriber. Every transition is attributed, audited and on the chart timeline.
- **Nursing depth (v17)** — refused and withheld doses with a reason, IV therapy
  with a running → stopped state, signed nursing notes with reasoned amendments,
  shift handover with acknowledgement, structured risk assessments with
  computed bands, and fluid balance with derived net totals. All attributed,
  audited and append-only.
- **Access & Roles** exposes dry-run context controls (purpose of use, MFA,
  trusted device, stale policy) and a facility rule registry with 12 policies,
  each carrying a reproducible dry-run vector. A facility may toggle only
  non-critical permits; critical forbids and emergency break-glass are locked
  in both the repository and the engine. Toggles update decisions in every
  module. Decisions are written to the **Audit Log** screen; dry runs are not.
- **Break-glass** grants a scoped, time-limited emergency decision and records it.
- **Phase Zero platform spine** — named user accounts with roles and audited
  permission overrides; a four-state entitlement engine where no commercial
  state can sign a user out or remove a clinical capability; runtime
  accessibility and layout settings that actually change the theme; and
  verified 58-table backups with a guarded restore drill.
- **Durable audit trail** (`lib/audit/audit_chain.dart`, `features/audit/`) —
  append-only SQLite events with SHA-256 predecessor hashing, chain
  verification that detects edits and deletions, filters, detail view and a
  local `klonn-audit-export/1` batch. Audit writes are serialised and never
  block a clinical decision.
- **Scope honesty:** this is a foundation, not a complete hospital system. The
  definitive capability audit is `research/reports/FEATURE_GAP_ANALYSIS.html`;
  `docs/PRODUCTION_PLAN.md` is the full-build contract;
  `docs/HOSPITAL_ORGANISATION_PATH.md` is the agreed direction for adding the
  hospital/department/ward/employee spine. The implementation is still under
  half of the target capability set after eight delivered slices.
- **Organisation spine (v22)** — configurable departments, units/wards,
  positions, employees and time-bounded assignments, plus shift templates,
  rosters and shift assignments. The Organisation screen shows the real
  facility → department → ward → position → employee tree and distinguishes
  the administrative reporting line from the clinical one. Bespoke vector
  glyphs in `lib/design/org_glyphs.dart` keep the interface crisp without an
  external icon dependency.
- **Duty roster** — a week grid of configured shifts with real assignments.
  The "Acting as" selector builds the authorization graph from live employee
  assignments, so an in-charge or delegated nurse can edit while a staff nurse
  sees a read-only roster. Legacy ward text is backfilled to real unit IDs
  without overwriting staff corrections.
- **Facilities & assets (v21)** — buildings → floors → rooms linked to units,
  a medical equipment register, maintenance requests and an explicit bed
  readiness lifecycle (awaiting cleaning → cleaning → inspected → available).
  Discharge never releases a bed directly; every transition is logged.
- **Organisation setup** — departments and units can be created, edited and
  deactivated in the app. The capability is gated by a held head/director
  position through `manageOrganisation`, not by a hardcoded role name.
- **Procurement & finance depth (v22)** — suppliers, stores, cost centres,
  chart of accounts, requisition approval, purchase orders and goods receipt.
  Receiving an order creates a GRN in the existing pharmacy stock tables and
  posts a balanced journal entry. Approval is gated by a held head/director
  position, not by a hardcoded role name.
- **Hospital-aligned shell** — navigation follows service lines (Care Delivery,
  Workforce & Facilities, Finance, Governance & System) and the rail menu is
  derived from the incumbent's live assignment (job title, configured unit
  type, held position, delegation), so a transfer or acting-in-charge grant
  changes the visible service line as well as authorization. A facility →
  department → ward context strip is visible
  in every module and feeds the authorization scope and audit event. The
  **Ward Board** is a real unit-scoped surface: census, bed state, on-duty
  team, roster status and shift operations. Its shift workflow enforces
  `open → named handover → named acknowledgement` from the active in-charge
  assignment, with every transition recorded in the hash-chained audit log.
  Bed-day charges are captured automatically from the ward census to the
  unit's cost centre, are idempotent per encounter/day, and flow into the
  finance ledger's double-entry journal. Patient search is backed by the
  repository rather than a placeholder toast.
- **Live local database** (SQLite via FFI, schema v25) backs Command Center,
  Patients, ADT, Orders, Medication Admin, Lab Results, Billing & Claims,
  Conflict Review, Sync & Nodes and Access & Roles. Billing supports charge capture, NHIA/NHIS
  claim fields, a validated claim workflow and an inspectable local export
  batch. Conflict Review runs the registry arbiter as an advisory dry run and
  records only named human decisions with a mandatory note. Sync & Nodes shows
  the node registry, durable outbox and version gate; transport is still a
  local simulation until the real LAN/cloud channel is connected.
- Persisted locally via `shared_preferences`: active role preview, collapsed
  rail state, first-run guide seen-once, and the committed disabled-policy set
  so startup never waits on SQLite.
- The sample roles and "sample patient" data are placeholders for the facility
  rule intake (see `research/spikes/CLINICAL_CONTINUITY_KIT.html`, intake form).

## What is deliberately not decided here

The authoritative clinical decisions remain as recorded in
`research/reports/` and `research/spikes/`: authorization two-engine split,
conflict abstention, clinical-continuity invariants. Do not hard-code around
them; the next build step is replacing sample data with the facility profile
and wiring authorization decisions to the Flutter UI.

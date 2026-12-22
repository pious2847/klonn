# Klonn — production build plan

This is the build contract for the **complete** hospital system, not a
prototype or a seeded demo. Scope is defined by
`research/reports/FEATURE_GAP_ANALYSIS.html`, which audits 150+ capabilities
against Ghana's LHIMS/LIMS landscape and the leading global EMR, LIS and
hospital platforms. That document supersedes the earlier shallow checklist.

One capability is finished only when **data, workflow, authorization, audit
and tests** all exist. Screens that display seeded sample data are not done.

## Current honest position

The foundation is real and worth keeping: versioned local SQLite, two-engine
authorization, advisory conflict arbitration, and the clinical-continuity
invariant. After Phase Zero and two Phase 1 slices, coverage is still well
under half of the target system. The clinical record, Command Center, Patient
directory, chart and Triage & Queue are backed by real rows and workflows;
identity merge, structured documentation and offline ICD validation are live.
The largest remaining gaps are the laboratory sample lifecycle,
pharmacy/formulary, care-plan/CPOE depth, real sync transport, and
reporting/interoperability.

We do not start over. We replace demo-depth with production-depth in place,
following the phase order below.

## Design language — "integrated, not floating"

The user rejected the earlier look where cards "pop up". The new language:

- **One continuous surface.** Panels sit on the same canvas tone and are
  separated by *hairline borders and spacing*, not drop shadows or colour jumps.
- **Stats are inline strips**, not floating boxes. A stat band is a single
  container with dividers between metrics; it reads as part of the page.
- **Depth only when it means something** — modals and popovers only. No
  decorative elevation on static content.
- **Accent is restrained**: teal for primary action / positive status, red for
  critical, gold for warning. Status is conveyed by a coloured dot + text, not
  large colour blocks.
- **Premium and calm**: generous whitespace, 13px base type, consistent
  8px rhythm, crisp 1px borders, rounded 10px on containers.

## The reusable component inventory (`lib/design/`)

Built once, used everywhere — no ad-hoc widgets in feature screens.

| Component | Purpose | Key controls |
|---|---|---|
| `KPanel` | blended surface section | title, caption, actions, padding |
| `KStatStrip` | inline stat band | label, value, delta, tone, divider |
| `KDataTable<T>` | the table | sortable columns, search, filter chips, pagination, density, row selection, empty state |
| `KToolbar` | page action bar | search, filters, actions |
| `KStatus` | status pill | dot + label + tone |
| `KButton` / `KIconButton` | actions | variants |
| `KTextField` / `KSelect` | forms | consistent sizing |
| `KAvatar` / `KBadge` | identity & counts | — |
| `KEmptyState` | no-data / no-permission | illustration + action |

The table is the centrepiece: every list screen uses the same table with
sorting, filtering, searching, pagination and configurable density.

## Build phases

### Phase 0 — Platform spine ✅ built

Status: user accounts, durable hash-chained audit, four-state entitlement
engine, runtime settings/accessibility, and verified backup/restore are live
and tested (schema v8 at the time; current schema is v17). Next work continues
in Phase 1.

- User management: staff records, user accounts, role assignment, permission
  editor, MFA enforcement, active/deactive with audit.
- Durable audit store: append-only rows, hash chain, search/filter/export,
  retention policy. Replace the in-memory decision list.
- Entitlement state machine: `ACTIVE`, `GRACE`, `EXPIRED_CONTINUITY`,
  `REGULATORY_SAFE_MODE`; commercial read-only where appropriate, clinical
  capabilities guaranteed in every state.
- Settings & customization: density, font scale, high contrast, reduced
  motion, layout/pinned modules, facility profile, notification preferences.
- Backup/restore with a verified restore drill; encryption at rest for
  sensitive fields.

### Phase 1 — Clinical core (in progress)

**Built in the first slice (schema v9):** durable MRN sequence, duplicate
detection, typed identifier registry, document metadata with SHA-256,
consent events with withdrawal history, full chart timeline, append-only
vitals with a trend, free-text notes with signed state and linked amendments,
longitudinal problem list, appointment and queue state machines, a reworked
Command Center, Patient directory and Patient Chart.

**Built in the second slice (schema v10 → v11):** emergency registration and
verified conversion, justified non-destructive merge with aliases and reviewer
history, structured SOAP-style note templates with versioned draft editing and
linked amendments, an explicitly bounded offline ICD-10 reference, and a
dedicated Triage & Queue screen with booking, walk-in check-in, call/start/
complete/cancel, terminal timestamps, audit events and joined worklist views.

**Built in the third slice (schema v12):** actionable care plans with measurable
goals, assigned interventions and append-only status history; an offline
disease-programme catalogue with stages, risk tiers and review intervals; a
dedicated care-plan worklist and patient-chart panel; patient-scoped `writePlan`
authorization and audit events for every plan write.

**Built in the fourth slice (schema v13):** the LIMS specimen lifecycle —
request, collection, durable accessioning, laboratory receipt, rejection with
reason, and result linkage, with an append-only chain-of-custody view and
patient-scoped `writeSpecimen` authorization.

**Built in the fifth slice (schema v14):** an encrypted document vault —
AES-256-GCM authenticated encryption with PBKDF2-HMAC-SHA256 session keys,
in-memory-only passphrase, integrity verification with non-destructive
quarantine, a dedicated vault worklist, and patient-scoped `writeVault`
authorization. Vault lock state never affects clinical continuity.

**Built in the sixth slice (schema v15):** pharmacy and formulary — a drug
catalogue, FEFO batch stock with goods-received notes, atomic dispensing with a
controlled-drug witness and register, and an append-only stock ledger with
quarantine and signed adjustments.

**Built in the seventh slice (schema v16):** structured CPOE — medication
orders with dose/route/frequency/duration and an explicit, audited state
machine; reusable order sets; and an advisory offline interaction catalogue.

**Built in the eighth slice (schema v17):** nursing depth — refused/withheld
doses, IV therapy state, signed nursing notes with amendments, shift handover
acknowledgement, structured risk assessments with computed bands and derived
fluid balance.

- Patient identity remaining: none of the core identity workflows; encrypted document vault is built.
- Clinical documentation remaining: configurable form builder.
- Scheduling remaining: calendar UI, referral workflow and waiting-time
  analytics. The flow board and explicit state machines now exist.
- CPOE depth: structured medication orders, interaction checking, order sets
  and department routing are built; result-to-order reconciliation and
  e-prescribing transfer remain.
- Nursing: withheld/refused doses, IV, nursing notes, shift handover, risk
  assessments, fluid balance.

### Phase 2 — Laboratory & pharmacy

- Lab catalogue with LOINC codes, units and reference ranges.
- Order → specimen → accession → aliquot → result → validated release is
  partly built: request, collection, accession, receipt, rejection, result
  linkage and custody events exist. Barcodes, aliquots, QC and e-signature remain.
- Delta/limit checks, workflow holds, QC samples, Levey–Jennings charts,
  control batches, TAT dashboard, report templates.
- HeFRA equipment/staff registers and inspection pack.
- Pharmacy: formulary, dispensing, stock/FEFO batches, expiry/quarantine,
  controlled-drug register and goods received are built; pharmacy↔billing linkage remains.
- Imaging: orders, scheduling, structured reports, critical flags, chart
  visibility and charge linkage.

### Phase 3 — Revenue & reporting

- Tariff catalogue with prices; automatic charge capture from clinical events.
- Cashier, receipts, payment posting; cash vs insurance separation.
- NHIA claim validation, rejection management, approved amounts, EOB
  reconciliation, AR, collections, cash-up reports.
- Report engine with templates and scheduled output; TAT, waiting time,
  occupancy, morbidity and disease programme reports.
- DHIS2/HMIS aggregate export and the real NHIA claims format.

### Phase 4 — Connectivity & ecosystem

- Real LAN peer replication and the online SQL target; version gates and
  conflict rules already defined.
- FHIR R4 and HL7 v2 adapters; terminology lookup; patient summary exchange.
- Device telemetry ingest, time-series storage, IEEE 11073 / FHIR Observation
  mapping.
- In-app updates with staged rollout and rollback; patient portal and
  notifications.

## Modules already present (to be deepened, not discarded)

| Module | Status | Work still required |
|---|---|---|
| Command Center | partial | formal KPI definitions, TAT/occupancy, saved views, drill-down |
| Patients | partial | identity workflows and encrypted document vault built; advanced search/merge UI refinements remain |
| Patient Chart | partial | structured SOAP/ICD documentation, care-plan and programme panels built; immunisations and form builder remain |
| Triage & Queue | built | waiting-time analytics, calendar and referral workflow remain |
| Care Plans & Programmes | built | outcome dashboards, protocol-driven care pathways and reminders remain |
| ADT | built | wards, referrals, waiting list, bed history, occupancy |
| Orders / CPOE | built | structured meds, state machine, order sets, advisory interactions and routing; result-to-order reconciliation remains |
| Medication admin | built | withheld/refused, IV, nursing notes, risk assessments |
| Lab results / LIMS | partial | specimen lifecycle built; catalogue, barcodes, aliquots, QC and TAT remain |
| Pharmacy | built | formulary, FEFO stock, dispensing, controlled register; stock transfers and supplier returns remain |
| Billing & claims | partial | tariffs, cashier, payments, rejections, AR |
| Conflict review | built | more rules wired in; conflict analytics |
| Sync & nodes | simulated | real LAN transport, real cloud SQL, verified restore |
| Access & roles | built | user management UI, MFA enforcement, privacy shield |
| Entitlement | built | validated state machine, continuity invariants, deeper module gating |
| Audit | built | durable append-only store, hash chain, search, export |
| Settings | built | live a11y/density, facility profile, backup and restore drill |
| Reporting / interoperability / devices | missing | as described in phases 3–4 |

## Data approach

- Local SQLite (`sqflite_common_ffi`) is the source of truth in this phase.
- Repositories hide SQL from screens; an online SQL URL will be added later as
  a second sync target, not a rewrite.
- Schema and every table carry `version`, `created_at`, `updated_at`,
  `synced_at` and `origin_node` to support the later replication layer.
- No demo data in production paths. Seed data is for tests and first-run
  configuration only, clearly marked as such.

## Verification per capability

`flutter analyze` clean · `flutter test` green (currently 174 tests) ·
repository tests for data invariants · widget test for the workflow · works
with the network unplugged · Windows build passes. No capability is marked
done otherwise.

## Non-negotiable clinical safety invariants

- No automatic logout or lockout, ever.
- No last-write-wins on safety fields.
- No silent auto-resolution of clinical conflicts.
- Licence expiry changes presentation and commercial features only.
- Every release updates the gap analysis with real status.

# Klonn — hospital organisation path

This is the agreed direction for turning Klonn from a strong clinical foundation
into a system that represents a **whole hospital organisation**. It extends
`docs/PRODUCTION_PLAN.md`; it does not replace it. The production plan defines
*how complete* a capability must be. This document defines *what the hospital
is made of* and *how the parallel build tracks stay compatible*.

## 0. Decisions locked

| Question | Decision | Consequence for the build |
|---|---|---|
| Hospital level | **All levels, configurable** | Never hardcode a ward list, a department list or a position. Every facility enables its own structure from configuration. |
| Deployment | **Multi-tenant ready, one hospital first** | `org_id` and `facility_id` exist on every new row and are enforced in the repository, not only in the UI. We onboard one facility first. |
| Build scope | **All domains in parallel** | Four tracks run at once — organisation/workforce, clinical, finance/supply, facilities/operations. A short **Track 0** (shared contracts) must land before they fan out, and every milestone ends in one integrated vertical slice. |
| Market | **Ghana first** | NHIA/NHIS, GHS and local workflows stay first-class. Country-specific rules live behind adapters so a second country can be added later. |

## 1. Honest position: what exists and what is missing

Klonn already has real depth: schema **v25**, 70+ tables, a two-engine
authorization model (forbid-wins, default-deny), a hash-chained audit log,
patient identity and chart, triage/queue, care plans, LIMS specimens, encrypted
vault, pharmacy/formulary, CPOE, nursing depth, charge capture and NHIS claims,
conflict review and an outbox-based sync simulation.

The **organisational spine you described is no longer missing**. Schema v19–v23
added departments, units, positions, employees, time-bounded assignments, shift
templates/rosters, buildings, floors, rooms, equipment, maintenance and cleaning
logs, suppliers, stores, cost centres, chart of accounts, purchase requisitions,
orders, journal entries, notifications, incidents, quality indicators and
delegated permissions. `AuthzUser` and `AuthzContext` now carry unit/department
scope, and the Windows shell opens centred on the monitor work area.

The section below records the *original* assessment and the debts that had to
be paid. It is kept because it explains why the migrations are additive and why
the legacy text fields still exist alongside their new ID columns.

Three concrete integration debts were paid during the first migrations:

- `encounters.ward` and `encounters.bed` are **free text**. They become
  `unit_id` and `bed_id` foreign keys, with a display label derived from the
  referenced row.
- `beds.ward` is free text. It becomes `unit_id`.
- `appointments.department` and `queue_entries.department` are free text. They
  become `department_id` (or `unit_id` where the destination is a clinic/ward).

Keeping text as the primary key is what makes a multi-hospital, multi-ward
system quietly inconsistent. Fix it before the parallel tracks add more rows.

## 2. The organisational model — the spine

```
Hospital (org)
└── Branch / facility
    └── Organisational division  (Clinical Services, Administration, Finance, Operations)
        └── Department           (Nursing, Medicine, Pharmacy, Finance, Estates…)
            └── Unit / ward      (Female Medical Ward, ICU, Theatre, OPD…)
                ├── Room / bed / equipment
                └── Position     (Ward In-Charge, Staff Nurse, Cashier…)
                     └── held by an Employee, for a time-bounded Assignment
```

### Five things that are deliberately different

| Concept | What it is | Why it must be separate |
|---|---|---|
| **Employee** | The person employed by the hospital (`EMP-00045`, Ama Mensah) | Exists even when they change role, ward or shift. |
| **Position** | A post in the structure (`Ward In-Charge`, `Staff Nurse`) | Two nurses can hold the same job title with different duties and permissions. |
| **Assignment** | Employee → department/unit + position + supervisor, with dates | Supports transfers, promotions and rotations without rewriting history. |
| **UserAccount** | The login (`users` table today) | Not every employee is a system user; every user should eventually map to an employee. |
| **Role / permission** | What the software lets them do | Deliberately not the same as job title or seniority. |

A ward in-charge is therefore **a position filled by an assignment**, not a
special kind of user. When the in-charge goes on leave, a new assignment with a
delegation flag gives another nurse the authority — and the audit log records
who granted it.

### Clinical authority is a different line from administrative authority

A nurse administratively reports to the Ward In-Charge → Nursing Manager →
Director of Nursing Services. A medical consultant treating patients in that
ward is **not** administratively subordinate to the Ward In-Charge; they are
connected through the care-team and attending-physician relations. The model
must hold both lines at once or it will distort clinical accountability.

### Worked example — Female Medical Ward

```
fac-a / dep-nursing / unit-fmw
  pos-fmw-ic     Ward In-Charge       ← EMP-00045, reports to pos-nsg-mgr
  pos-fmw-aic    Assistant In-Charge  ← EMP-00088, reports to pos-fmw-ic
  pos-fmw-sn     Senior Staff Nurse   ← EMP-00102, EMP-00119
  pos-fmw-rn     Staff Nurse          ← EMP-00131, EMP-00144, EMP-00150, EMP-00163
  pos-fmw-na     Nursing Assistant    ← EMP-00172, EMP-00178
  pos-fmw-att    Ward Attendant       ← EMP-00185
  pos-fmw-clerk  Ward Clerk           ← EMP-00190
```

Bed `FMW-001` belongs to `unit-fmw`, not to a text label. A patient admitted to
that bed is linked to the encounter, the responsible clinician and the on-duty
assignment — so the roster, the chart and the bed board all agree.

## 3. Six foundations — status and gap

| Foundation | Present today | To build |
|---|---|---|
| **Organisation** | Facility string on users/patients | Hospitals, branches, divisions, departments, units, positions, reporting lines, physical locations |
| **People** | Patients, user accounts, care teams | Employees, qualifications, licences, contracts, multi-assignment |
| **Time & workforce** | Shift handover table and notes only | Shift templates, patterns, rosters, assignments, swaps, leave, attendance, overtime, payroll export |
| **Clinical operations** | Strong: chart, orders, LIMS, pharmacy, nursing, billing | Ward/unit scoping, department routing, theatre, ICU, maternity, imaging depth |
| **Resources & finance** | Charge capture, NHIS claims, stock batches | Procurement, suppliers, general ledger, cost centres, equipment and maintenance registers |
| **Governance & intelligence** | Audit chain, policies, conflict arbiter | Organisational scope in authorization, notifications, executive dashboards, QA/incidents |

## 4. Parallel tracks

Because you chose all domains in parallel, the tracks are separated by **data
ownership**. A track may read another track's IDs but must not write another
track's tables. Cross-track effects go through the event envelope in §5.

| Track | Owns | Reads | Milestone output |
|---|---|---|---|
| **0 — Contracts** | ID scheme, scope object, event envelope, migration v18 skeleton | — | Shared Dart types + schema, before fan-out |
| **A — Organisation & workforce** | hospitals, branches, departments, units, positions, employees, assignments, reporting, shifts, leave, attendance | Users, facilities | Org tree screen, ward staffing screen, published roster |
| **B — Clinical** | Patients, encounters, units' clinical behaviour, orders, nursing, specimens | Org IDs, assignments, employees | Encounters and beds keyed to `unit_id`; ward-scoped worklists |
| **C — Finance & supply** | Tariffs, charges, claims, ledger, requisitions, suppliers, stock movements | Employee IDs, department/unit IDs, clinical events as charge sources | Automatic charge capture by department; procurement workflow |
| **D — Facilities & operations** | Buildings, floors, rooms, beds as resources, equipment, maintenance, cleaning, security, catering | Unit IDs, assignments | Bed state machine, equipment register, maintenance workflow |

**Integration rule:** each milestone ends with one thin vertical slice that
crosses the tracks — e.g. "admit a patient to a configured ward, assign the
bed, show the on-duty team, capture the bed charge, mark the room for cleaning".
A track is not done because its screen renders.

## 5. Shared contracts — what makes parallel work safe

### 5.1 Identifiers

Use prefixed, stable, human-readable IDs. New tables use:
`org_`, `fac_`, `div_`, `dep_`, `unit_`, `pos_`, `emp-`, `shift_`, `roster_`,
`bld_`, `room_`, `eq_`. Existing `p-`, `u-`, `bed-` IDs stay valid; migration
adds columns rather than renaming existing ones.

### 5.2 Tenant scope

Every new table carries `org_id` and `facility_id`. `AppRepository` applies a
mandatory scope predicate on every read and write. A user can only reach
facilities their assignments permit. UI filtering is never the boundary.

### 5.3 Scope object

Add one shared value object used by authorization, queries and UI:

```
ScopeContext { orgId, facilityId, divisionId?, departmentId?, unitId?, patientId? }
```

It replaces ad-hoc string comparisons. Every decision and every list query
takes a scope, so "my ward", "my department" and "my hospital" mean the same
thing in every module.

### 5.4 Event envelope

Cross-track effects use the existing outbox pattern, with a fixed shape:

```
{ eventId, orgId, facilityId, type, entity, entityId, actorId, occurredAt, payload }
```

Examples: `admission.recorded`, `bed.assigned`, `charge.captured`,
`stock.deducted`, `roster.published`, `equipment.faulted`. Consumers are
idempotent by `eventId`; the arbiter stays advisory and never auto-resolves a
clinical or financial conflict.

### 5.5 State machines and audit

Every workflow uses explicit, named states with attributed transitions and
reason-required exits — the same discipline already used for specimens,
medication orders and claims. Nothing is silently overwritten: corrections are
new rows. Every write that matters produces an audit event with actor, patient
(where relevant), scope, policy ID and timestamp.

### 5.6 Authorization extension (critical)

Keep the two-engine model and all existing critical forbids. Extend it, do not
replace it:

- `AuthzUser` gains `department`, `units`, `employeeId` and `positions`.
- `AuthzPatient` and encounters gain `unitId` and `departmentId`.
- `AuthzContext` gains `scope` (§5.3) and `purposeOfUse` already exists.
- Relationship tuples added: `assigned_to(employee, unit)`,
  `holds_position(employee, position)`, `reports_to(position, position)`,
  `supervises(employee, employee)`, `attending(clinician, patient)`.
- Ward In-Charge and delegated in-charge scope come from an active assignment,
  never from a hardcoded role name.
- Break-glass remains scoped to one patient, time-bounded and audited.
- Clinic access still requires legitimate job responsibility, not seniority.
  A system administrator does not automatically read clinical records; an
  accountant sees billable services, not the full clinical history.

## 6. Schema additions — migrations v19–v23 (implemented)

The original plan proposed one v18 migration. It was implemented as a series of
additive, idempotent versions so each track could land independently:

| Version | Group | Tables / changes |
|---|---|---|
| v19 | Organisation spine | `departments`, `units`, `positions`, `employees`, `employee_assignments`, `shift_templates`, `shift_rosters`, `shift_assignments`; `unit_id` added to `encounters` and `beds` |
| v20 | Department routing | `department_id` added to `appointments` and `queue_entries` |
| v21 | Facilities | `buildings`, `floors`, `rooms`, `medical_equipment`, `maintenance_requests`, `cleaning_schedules`, `cleaning_logs`; `room_id` on `beds` |
| v22 | Supply & finance | `suppliers`, `stores`, `cost_centres`, `chart_of_accounts`, `purchase_requisitions`, `requisition_items`, `purchase_orders`, `purchase_order_lines`, `journal_entries`, `journal_entry_lines` |
| v23 | Governance | `notifications`, `incident_reports`, `quality_indicators`, `delegated_permissions` |
| v24 | Ward shift accountability | `ward_shift_sessions` — unit-scoped shift open, named handover and acknowledgement |
| v25 | Automatic bed-day capture | `bed_day_captures` marker + `unit_id`, `cost_centre_id`, `service_date` on `charges` |

The original proposed table list is retained below as the forward scope. Items
not yet present — leave, attendance, payroll, budgets, payments, bank
reconciliation, security, catering and utilities — remain planned, not built.

Add these table groups in one versioned migration with an explicit up/down path
and a backup taken first:

| Group | Tables |
|---|---|
| Organisation | `hospitals`, `branches`, `organisational_divisions`, `departments`, `units`, `positions`, `reporting_relationships`, `department_units` |
| Workforce | `employees`, `employee_contacts`, `employee_qualifications`, `professional_licences`, `employment_records`, `employee_assignments`, `employee_supervisors`, `staff_transfers`, `leave_requests`, `attendance_records` |
| Shifts | `shift_templates`, `shift_patterns`, `shift_rosters`, `shift_assignments`, `shift_swap_requests`, `overtime_records`, `on_call_assignments`, `staff_availability` (reuse existing `shift_handovers`) |
| Facilities | `buildings`, `floors`, `rooms`, `facility_assets`, `medical_equipment`, `maintenance_requests`, `maintenance_schedules`, `maintenance_logs`, `cleaning_schedules`, `cleaning_logs`, `utility_records` |
| Supply | `suppliers`, `purchase_requisitions`, `purchase_orders`, `goods_receipt_lines`, `stores`, `stock_transfers`, `stock_adjustments` (reuse `stock_batches`, `goods_receipts`, `stock_events`) |
| Finance depth | `chart_of_accounts`, `journal_entries`, `journal_entry_lines`, `cost_centres`, `budgets`, `payments`, `payment_allocations`, `bank_accounts`, `bank_reconciliations` |
| Platform | `notifications`, `delegated_permissions`, `incident_reports`, `quality_indicators` |

Migration must also convert the text fields listed in §1 and add `unit_id`,
`department_id`, `employee_id` and `assignment_id` to `users`, `encounters`,
`beds`, `appointments` and `queue_entries`.

## 7. Milestones

| Milestone | Track 0 + A | B | C | D | Integrated slice |
|---|---|---|---|---|---|
| **M1 — Structure** | v18 migration, org tree, employees, positions, assignments | Encounters/beds keyed to units | Chart of accounts skeleton | Buildings/floors/rooms skeleton | Configure a hospital, its departments and one ward; create its staff |
| **M2 — Time & patient flow** | Shift templates, rosters, leave, attendance | Admission → bed → discharge scoped to unit | Automatic bed/consultation charges | Bed state machine + cleaning | Admit patient to configured bed with on-duty team and charge |
| **M3 — Departments** | Delegation, supervisor scope | Theatre/ICU/maternity/imaging routing | Procurement, stores, supplier payment | Equipment register and maintenance | Schedule a procedure with staff, equipment, stock and cost centre |
| **M4 — Enterprise** | Cross-facility permissions | Multi-branch patient journey | Ledger, NHIS reconciliation, budgets | Security, catering, utilities, waste | Executive dashboard over all facilities with audit and alerts |

## 8. Definition of done

Unchanged from the production plan: a capability is finished only when **data,
workflow, authorization, audit and tests** all exist. `flutter analyze` must be
clean, `flutter test` green, and the navigation smoke test must open every new
module without crashing. Screens backed by seeded sample data are not done.

## 9. Immediate next steps

1. Snapshot the current database and open a migration branch.
2. Add the shared types in `lib/domain/` — `ScopeContext`, `OrgIds`, the event
   envelope — and the v18 migration in `lib/data/app_database.dart`.
3. Add organisation and employee models in `lib/domain/models.dart` and
   repository methods in `lib/data/app_repository.dart`, with mandatory
   `org_id`/`facility_id` scoping.
4. Extend `lib/authz/authz_models.dart` and `lib/authz/authz_engine.dart` with
   the scope and relationship tuples in §5.6; add test vectors alongside the
   existing 18.
5. Add one `Organisation` destination and one `Workforce` destination to
   `lib/models/nav_catalog.dart`, using the existing `KDataTable`/`KPanel`
   components and the established calm design language.
6. Convert `encounters`, `beds`, `appointments` and `queue_entries` to IDs —
   this unlocks every downstream track.

## 10. Guardrails

- Do not hardcode positions, wards, departments or shift times.
- Do not attach permissions to job titles; attach them to positions and
  assignments, and keep them separate from login roles.
- Do not let a commercial entitlement state remove a clinical capability.
- Do not rely on frontend filtering for tenant separation.
- Do not make a bed available immediately on discharge; it passes through
  awaiting-cleaning → cleaning → inspected → ready.
- Do not merge patients automatically; flagged duplicates stay separate until
  a named reviewer records a justified merge.
- Do not start a second hospital until the repository-level tenant boundary
  has been tested with two real facilities.

## 11. Current build status

Landed and integration-tested:

- Organisation spine: seed data, CRUD for departments/units, ward staffing
  view, `ScopeContext` in authorization, unit-mismatch forbid, ward backfill.
- Workforce: duty roster editor with in-charge/delegation gating.
- Facilities: building → floor → room tree, bed readiness state machine,
  cleaning logs, maintenance requests.
- Supply & finance: requisition → approval → purchase order → GRN, with
  balanced journal posting and reuse of existing pharmacy stock tables.
- Governance schema (v23) plus four parallel build tracks: sync transport,
  finance ledger, governance workflows and executive intelligence.
- Ward shift accountability (v24): live assignment hydration into the
  authorization engine, unit-scoped `open → handover → acknowledgement` state
  machine and real Ward Board shift operations.
- Ward → finance vertical slice (v25): aligned legacy bed backfill to the
  staffed flagship ward, automatic bed-day charge capture by cost centre with
  idempotent marker and audit, finance-gated capture in the ledger and live
  capture status on the Ward Board.
- Live-assignment-driven navigation: `navForAssignment()` derives rail menu
  items from the hydrated employee assignment and configured unit types, so
  transfers and delegations change the visible service line as well as the
  authorization decision.

In progress: the remaining vertical slices listed in §12.3, then running
`flutter analyze`, the full test suite and a Windows build. Nothing counts as
done until that integration is green.

---

## 12. UI-layer alignment review and the ward-context slice

The organisational spine is in place, but a system is only usable in a real
facility when the *interface* also reflects how a hospital is run. This review
compared the shell against the standard structure (governing board → chief
executive → medical departments and nursing → wards/units → positions held by
employees → shifts) and against the project's own enterprise specification.

### 12.1 What a standard hospital requires of the interface

| Hospital reality | Interface consequence | Klonn before this slice |
|---|---|---|
| A ward is an operational unit with its own census, beds and team | A ward-scoped work surface, not a global list | No ward board; ward was only a backfilled field |
| Job responsibility is narrower than the building | Each role opens only its service line | All five roles saw almost every module, including CPOE, ledger and system setup |
| Administrative and clinical authority are separate lines | Unit work context is visible, but assignment decides authority | Neither line was visible in the shell |
| Staff work a shift in a named unit | Roster, handover and bed state meet on one screen | Roster, ADT and nursing were separate unrelated pages |
| Facility status must be honest | No invented sync timers or licence countdowns | Header showed a fixed "LAN sync · 12s ago" and "Licensed · 214 days" |
| Patient lookup is a daily task | Real search from any module | Search button raised a toast only |

### 12.2 What changed

- `lib/models/nav_catalog.dart`: navigation is grouped into **Care Delivery**,
  **Workforce & Facilities**, **Finance** and **Governance & System**. Roles
  are narrowed to their service line; a new **Ward In-Charge** preview was
  added. The laboratory role no longer maps to a nurse identity in another
  facility (`u-nurse-b` → `u-lab-a`).
- `lib/state/app_state.dart`: an active `unitId`/`departmentId` work context is
  persisted and exposed as `ScopeContext`. It is attached to every
  authorization decision and audit event. It is still a work context, not a
  permission — authority remains the active assignment.
- `lib/screens/klonn_shell.dart`: a facility → department → ward strip is
  visible in every module; header chips are now honest; search opens a real
  patient lookup backed by the repository.
- `lib/features/ward/ward_board_screen.dart`: a unit-scoped ward board with
  census, bed state, on-duty team, roster status and shift operations.
  Switching the ward changes the scope for the rest of the session.
- `lib/data/app_repository.dart`: `bedsForUnit(unitId)` reads beds by the
  configured unit key rather than by a legacy text ward label.
- `AppState` roles are injectable, so the navigation smoke test can open all
  modules even though production roles are intentionally narrow.

### 12.3 Still open — next component work

1. **Role-driven navigation from live assignments.** Done: `navForAssignment()`
   in `lib/models/nav_entitlement.dart` derives the rail's visible menu from
   the incumbent's live assignment (job title, configured `units.unit_type`,
   held position, acting-in-charge delegation, directorship). `AppState` loads
   unit types alongside live users in `syncLiveAssignments()`, exposes
   `visibleNav`/`liveNavActive`, and uses `visibleNav` in `go()`, `setRole()`
   and `canSee()`; `KlonnRail` renders that set and marks the user card
   "Live assignment". A transfer or delegation now changes both authority and
   the menu without editing a role profile. Menu visibility is job
   responsibility, not a permission grant — every action still goes through
   `AuthzEngine.evaluate`.
2. **Ward shift open/close.** Done in schema v24: `ward_shift_sessions` and
   `WardShiftRepository` implement `open → closing → closed` with a named
   opener, a named receiving colleague, a required handover summary and
   acknowledgement by that colleague only. Each transition is written to the
   hash-chained audit log and gated by the `writeShiftRoster` decision from
   the live in-charge assignment. The Ward Board's Shift operations panel now
   performs these transitions instead of showing toast placeholders.
3. **Automatic charge capture.** Bed days are done in schema v25:
   `BedChargeRepository` captures one `bed` charge per occupied encounter per
   service day, attributed to the unit's cost centre, with a durable
   `bed_day_captures` idempotency marker and an audit event. The Finance Ledger
   exposes a finance-gated capture action; the Ward Board shows live capture
   status, so census, team, shift and charges meet on one configured ward.
   (The finance ledger itself was fixed so `unpostedCharges()`,
   `postCapturedCharges()` and `dailySummary()` all use the durable
   `charge_postings` marker.) Remaining: admission/consultation charges
   triggered directly from the ADT/CPOE workflows.
4. **Department routing.** Theatre, ICU, maternity and imaging still need
   their own queues and staff/equipment scheduling.
5. **Remaining placeholder screens.** Legacy files under `lib/screens/` are
   superseded by `lib/features/`; retire them once imports are confirmed clean.
6. **Facility onboarding.** Tenant boundary is enforced in repositories but
   only one facility is seeded; add a second facility before claiming
   multi-tenant readiness.

*Status: agreed direction, implementation in progress. `docs/PRODUCTION_PLAN.md`
remains the capability contract; `research/reports/FEATURE_GAP_ANALYSIS.html`
remains the definitive capability audit.*

# Hospital Information System (HIS)
# Master Product, Architecture and AI-Agent Implementation Specification

**Document status:** Master build brief / implementation baseline  
**Target market:** Ghana-first, designed for international deployment  
**Client technology:** Flutter (desktop and mobile)  
**Architecture:** Offline-first, LAN-first, multi-tenant, cloud-synchronised  
**Backend:** NestJS modular monolith (initial recommendation)  
**Databases:** PostgreSQL at hospital edge and in cloud; SQLite on each device  
**Version:** 1.0 — 21 December 2026

---

# 0. Instructions to the AI coding agent

You are building an enterprise Hospital Information System (HIS), not a simple CRUD application or a collection of unrelated dashboards.

Read this document completely before writing application code. Treat it as the product and architecture baseline. Do not skip architectural decisions and start generating screens prematurely.

## 0.1 Required working behaviour

1. Inspect the existing repository before changing anything. Identify its framework, package manager, existing conventions, current features, tests, environment variables and deployment approach.
2. Produce a concise repository assessment and an implementation plan before major changes.
3. Create and maintain:
   - `docs/PRODUCT_SPECIFICATION.md`
   - `docs/ARCHITECTURE.md`
   - `docs/DATA_MODEL.md`
   - `docs/OFFLINE_SYNC_SPECIFICATION.md`
   - `docs/AUTHORIZATION_SPECIFICATION.md`
   - `docs/WORKFLOW_ENGINE_SPECIFICATION.md`
   - `docs/SECURITY_THREAT_MODEL.md`
   - `docs/ADR/` for architecture decision records
   - `docs/IMPLEMENTATION_STATUS.md`
   - `docs/OPERATIONS_RUNBOOK.md`
4. Build in vertical slices. Each slice must include database migrations, backend validation, authorization, Flutter UI, offline behaviour, sync behaviour, audit events and automated tests.
5. Do not create fake production data, hardcoded permissions, hardcoded department assumptions or UI-only security.
6. Never expose database credentials, service-role keys, signing keys or privileged tokens in Flutter.
7. Never assume internet connectivity. A successful LAN connection is not the same as internet access.
8. Do not silently discard failed writes, failed sync operations, conflicts, attachments or audit events.
9. Use migrations and versioned APIs. Do not make untracked schema changes.
10. Before declaring a feature complete, demonstrate it in online, internet-disconnected, LAN-disconnected and restart/recovery test scenarios as applicable.
11. Use synthetic patient data during development. Do not use real patient records in screenshots, fixtures, tests or AI prompts.
12. If a requirement is ambiguous or clinically unsafe, document the ambiguity and request domain review. Do not invent clinical protocols, dosages, diagnostic thresholds or professional scopes of practice.

## 0.2 Build discipline

- Start with a working vertical slice, not all modules at once.
- Prefer a modular monolith over premature microservices.
- Keep domain logic independent from Flutter widgets and database implementation.
- Keep clinical, financial, inventory and audit records properly separated.
- Use explicit domain commands and state transitions.
- Use UUIDs generated before persistence so records can be created offline.
- Every mutating command must be validated and authorised by the server when accepted by the hospital edge server.
- Device-side checks improve UX but do not replace server-side enforcement.
- All data changes must have provenance: actor, device, facility, time, source, reason and correlation identifiers.
- Do not claim “zero data loss” as an absolute guarantee. Engineer durable local commits, replicated backups, recovery tests and visible unsynchronised-state reporting with defined recovery objectives.

---

# 1. Product vision

Build a configurable, offline-first Hospital Information System that can operate in a small clinic, district hospital, regional hospital, teaching hospital, specialist facility or multi-branch hospital.

The same core platform should support different organisational structures, staff roles, permissions, approval chains, shifts, payment arrangements, clinical workflows, departments and operational rules without requiring developers to rewrite the application for each hospital.

The product should connect:

- Patient registration and medical records.
- Outpatient, emergency and inpatient care.
- Clinical documentation and orders.
- Nursing and ward operations.
- Pharmacy and medication management.
- Laboratory Information Management System (LIMS).
- Radiology and diagnostic services.
- Billing, cashiering, payments and accounting.
- Procurement, inventory and stores.
- Human resources, rosters, shifts and attendance.
- Facilities, equipment and maintenance.
- Medical records and health information management.
- Management reporting, quality, audit and compliance.
- Interoperability with approved external systems.

## 1.1 Core product principles

1. One patient identity, many encounters.
2. One employee identity, multiple time-bounded assignments.
3. Job title, position, application role and permission are different concepts.
4. Every permission has a scope and contextual conditions.
5. Each hospital configures its own organisational structure and workflows.
6. Clinical authority, financial authority and administrative authority are separate.
7. A prescription, dispensing event and medication administration are separate records.
8. An invoice, payment attempt, confirmed payment, allocation, refund and journal entry are separate records.
9. Clinical records, payments, stock movements, approvals and audit records must not be silently overwritten.
10. The hospital LAN must continue working when the public internet is unavailable.
11. Devices must be able to retain authorised local work when the edge server is unreachable.
12. Cloud synchronisation must resume after outages without duplicate transactions or lost acknowledged writes.
13. Security, patient confidentiality, safety and auditability are foundational, not optional add-ons.
14. Configuration should be versioned, testable, reviewable and reversible.
15. The platform must support graceful downtime and paper-to-digital reconciliation.

---

# 2. Critical infrastructure architecture

## 2.1 Three-tier deployment model

The system has three operational tiers.

### Tier A — Flutter device application

Each desktop or mobile device has:

- Flutter application.
- Encrypted local SQLite database.
- Local command/write queue.
- Cached authorised reference data.
- Cached user session and limited offline credentials.
- Local audit journal for user actions and device events.
- Attachment staging area.
- Sync state and retry manager.
- Device identity and registered installation key.

The UI reads from the local database first. A user should not need a cloud API request just to open a previously synchronised patient list, view a ward board or see the current local task queue.

### Tier B — Hospital edge server

Each hospital/site has an on-premises Linux server connected to the hospital LAN.

Core services:

- NestJS edge API.
- PostgreSQL edge database.
- Authentication and local session service.
- Authorization and policy decision service.
- Workflow execution service.
- Device sync gateway.
- Edge-to-cloud sync worker.
- Local file/object storage.
- LAN event delivery service.
- Backup and restore agent.
- Health monitoring and diagnostics.
- Optional local printing, barcode, label and instrument adapters.

All workstations connect to the edge server over Ethernet or hospital Wi-Fi. The server must not require the public internet for normal LAN operations.

### Tier C — Cloud platform

The cloud platform provides:

- Central PostgreSQL database.
- Multi-tenant management.
- Off-site encrypted backups.
- Remote access when authorised.
- Cross-site reporting and consolidation.
- Central configuration distribution.
- Software updates and deployment management.
- Cloud file/object storage.
- Remote monitoring and support.
- Integration endpoints.
- Disaster recovery.

The cloud is not the live operational dependency for a hospital. A cloud outage must not stop local hospital operations.

## 2.2 Network behaviour matrix

| Condition | Expected behaviour |
|---|---|
| Internet and LAN available | Devices use edge server; edge synchronises with cloud. |
| Internet unavailable, LAN available | All connected devices continue using edge services; cloud sync pauses and queues. |
| Edge server unavailable, LAN available | Devices enter isolated-device mode; local work is queued and clearly marked provisional where necessary. |
| Wi-Fi unavailable, Ethernet available | Ethernet-connected devices continue normally. |
| One device loses network | That device uses its local database and queue; other devices remain operational. |
| Cloud database unavailable | Edge server continues locally; cloud sync retries later. |
| Device restarts during offline work | Committed local transactions and queue survive restart. |
| Edge server restarts | PostgreSQL recovers; clients reconnect; queued operations resume idempotently. |
| Power interruption | UPS protects edge server; database recovery and backup procedures apply. |
| Long internet outage | Local queue grows safely; operators see backlog, age and disk capacity warnings. |
| Device lost or stolen | Revoke device credentials when reachable; encrypted local data and short-lived credentials limit exposure. |

## 2.3 Important SQLite rule

Do not place a SQLite database file on a network share and let multiple computers open it as the shared hospital database. SQLite WAL is designed for processes on the same host and is not a multi-computer network database.

Each device has its own SQLite database. The shared hospital database is PostgreSQL on the edge server. Devices exchange data through authenticated APIs or a validated sync service.

## 2.4 Edge server hardware and deployment

Do not hardcode a single server size. Establish a sizing exercise based on:

- Number of concurrent users.
- Number of registered patients and daily encounters.
- Number of beds and wards.
- Lab and imaging volume.
- Attachment and scan volume.
- Retention requirements.
- Number of sites and expected growth.

Recommended production characteristics:

- Business-grade server hardware.
- ECC memory where practical.
- Mirrored enterprise SSD storage for the database.
- Separate or protected backup storage.
- UPS with controlled shutdown.
- RAID is not a backup.
- At least one independent encrypted backup target.
- Secure rack/locked room and controlled physical access.
- Redundant network interfaces where feasible.
- Monitoring for disk, CPU, RAM, database health, temperature and UPS state.
- Documented replacement and recovery procedure.

For a high-availability hospital, design a second edge node or warm standby. Do not imply that one physical server is highly available.

## 2.5 LAN requirements

- Wired Ethernet is preferred for fixed clinical workstations and servers.
- Wi-Fi is supported for mobile devices and tablets.
- Use managed switches and business-grade access points.
- Segment networks where appropriate: servers, workstations, medical devices, guest Wi-Fi and administration.
- Do not expose PostgreSQL directly to workstation networks.
- Only the edge API and explicitly required services should be reachable by clients.
- Use TLS on LAN connections too; a LAN is not automatically trusted.
- Support local DNS and stable service discovery, with a documented fallback IP/hostname.
- Provide a network-health dashboard and a printable downtime procedure.

---

# 3. Offline-first data and synchronisation design

This is the most important technical subsystem in the entire product.

Offline-first does not mean “cache some API responses”. Every module must be designed around local persistence, explicit commands, durable queues, replay safety, data ownership and conflict handling.

## 3.1 Source of truth by operating state

- While connected to the hospital edge server, the edge PostgreSQL database is the authoritative shared operational database for that hospital.
- Each device's SQLite database is the authoritative store for that device's locally committed work that has not yet been accepted by the edge server.
- The cloud database is the central consolidated authority for cloud-level functions and cross-site reporting, but it must not block local site operations.
- A cloud acknowledgement does not replace an edge acknowledgement.
- A local device acknowledgement must distinguish “saved on this device” from “accepted by hospital server” and “replicated to cloud”.

Display these states clearly:
- Saved on this device.
- Accepted by hospital server.
- Synchronised to cloud.
- Conflict requires review.
- Rejected and requires action.
- Attachment pending.
- Sync paused.
- Device in isolated mode.

## 3.2 Two separate synchronisation hops

### Hop 1: Device ↔ Hospital edge

The device:
1. Commits the user's operation to local SQLite.
2. Creates a durable sync command in the same local transaction.
3. Displays the local result immediately.
4. Attempts upload to the edge API.
5. The edge authenticates the device and actor.
6. The edge revalidates permission, scope, workflow state and domain rules.
7. The edge processes the command idempotently in one PostgreSQL transaction.
8. The edge records the accepted event and audit record.
9. The edge returns a durable acknowledgement and server version.
10. The device marks the command accepted and downloads resulting changes.

### Hop 2: Hospital edge ↔ Cloud

The edge:
1. Records accepted business changes and an outbox event in the same database transaction.
2. A separate sync worker reads unprocessed outbox events.
3. The worker sends events in batches to the cloud.
4. Cloud validates tenant/site identity, schema version, event identity and sequence.
5. Cloud processes each event idempotently.
6. Cloud returns durable acknowledgements.
7. Edge marks events delivered only after acknowledgement.
8. Failed batches remain queued and retry with exponential backoff and jitter.
9. Permanent failures move to a dead-letter/review queue with alerts; they are never silently deleted.

Do not implement this as uncontrolled table copying or direct bidirectional SQL replication.

## 3.3 Transactional outbox and inbox

Every accepted business command should be processed transactionally with:
- Business state change.
- Audit event.
- Outbox event.
- Idempotency receipt.
- Relevant aggregate version update.

The cloud receiver should use an inbox/deduplication table with a unique event ID.

Suggested tables:

```text
sync_devices
sync_sessions
sync_cursors
sync_commands
sync_command_receipts
sync_outbox
sync_inbox
sync_conflicts
sync_dead_letters
sync_checkpoints
sync_schema_versions
sync_attachment_jobs
sync_device_revocations
```

Every command/event should include:

```text
event_id              UUID
command_id            UUID
tenant_id             UUID
facility_id           UUID
origin_device_id      UUID
origin_user_id        UUID
aggregate_type        TEXT
aggregate_id          UUID
aggregate_version     BIGINT
event_type            TEXT
schema_version        INTEGER
occurred_at_device    TIMESTAMPTZ
received_at_edge      TIMESTAMPTZ
accepted_at_edge      TIMESTAMPTZ
cloud_received_at     TIMESTAMPTZ NULL
correlation_id        UUID
causation_id          UUID NULL
idempotency_key       TEXT
payload               JSONB
payload_hash          TEXT
```

Never trust a device clock as the only ordering mechanism. Keep device occurrence time for provenance, but use server receipt/acceptance times and per-aggregate sequence/version for authoritative ordering.

## 3.4 Idempotency

Every mutating command has a stable idempotency key generated before the first upload.

If the client times out after the edge has committed a command, it retries with the same key. The server returns the original receipt instead of creating a second payment, admission, stock movement, prescription or lab request.

Unique constraints must enforce idempotency at the database layer.

## 3.5 Conflict strategy

Do not use generic last-write-wins for all hospital data.

| Data type | Strategy |
|---|---|
| Patient demographic fields | Field-level merge where safe; conflicting edits enter review. |
| Patient identity / duplicate records | Duplicate detection and controlled merge workflow. |
| Clinical notes | Append-only amendments; preserve original author and content. |
| Observations/vitals | Append-only observations with correction provenance. |
| Diagnoses | Versioned additions/removals with author and encounter context. |
| Prescriptions | Explicit state machine; conflicting changes require clinician review. |
| Medication dispensing | Append-only transaction; never silently overwrite. |
| Medication administration | Append-only administration/refusal/omission records. |
| Inventory | Append-only stock ledger; server validates available stock and reservations. |
| Cash payments | Append-only receipt/payment ledger; duplicate protection. |
| Refunds | Separate request, approval and execution events. |
| Bed occupancy | Edge-authoritative reservation; disconnected device actions are provisional. |
| Staff rosters | Versioned schedule; overlapping changes require review. |
| Workflow tasks | Compare-and-set state transitions; stale transitions rejected. |
| Policy configuration | Versioned, approved configuration; no automatic merging of active policy versions. |
| Lab results | Versioned result/amendment; release and verification states preserved. |
| Attachments | Content hash and immutable identity; resumable upload. |
| Reference catalogues | Versioned master data distributed from edge/cloud. |

## 3.6 Offline operating modes

### Mode 1 — Connected to edge

Full permitted operational functionality subject to role, scope and workflow rules.

### Mode 2 — Isolated device

The device can:
- Read locally cached records within the user's authorised offline scope.
- Create local notes, observations and draft requests.
- Capture triage information.
- Register a provisional patient identity using an offline-safe identifier.
- Queue tasks and documents.
- Capture cash receipt details as provisional if policy allows.
- Stage lab collection events.
- Save scanned documents and images locally.

The device must not claim to have:
- Reserved a shared bed.
- Confirmed shared pharmacy stock.
- Verified an external electronic payment.
- Approved a refund centrally.
- Checked a live interaction or allergy update from another device.
- Published a final result to every clinical user.

Where safe, it may record an explicitly provisional operation for later validation.

### Mode 3 — Edge recovered

The device uploads queued commands in dependency order. The edge validates them, accepts/rejects/conflicts each command, and returns receipts. Users receive a reconciliation queue for any items requiring action.

## 3.7 Offline identifiers and patient registration

- Generate UUIDs on device.
- Support temporary offline patient identifiers with a device/site namespace.
- Avoid using a simple sequential number that can collide across devices.
- When edge connectivity returns, assign or reconcile the official hospital number.
- Run duplicate detection using configurable demographic matching.
- Do not auto-merge records based only on name or date of birth.
- Provide a controlled patient-merge workflow with audit and rollback/reversal strategy.
- Show temporary identity status clearly in all screens and printed documents.

## 3.8 Financial offline behaviour

- Cash received offline can be recorded as a provisional receipt only if the hospital approves the procedure.
- Receipt numbers must be generated from a collision-safe device/site sequence or preallocated range.
- Card/mobile money payments that require an external provider cannot be confirmed while the provider is unreachable.
- Record external payment as pending verification, not successful.
- Refunds and reversals require explicit server-side approval and ledger entries.
- Reconciliation must compare cash drawer, device receipts, edge ledger and external provider settlement.
- Never silently delete or edit a receipt to fix a mistake; use reversal/correction records.

## 3.9 Inventory and pharmacy offline behaviour

- Edge server is authoritative for shared stock when reachable.
- A device disconnected from edge can record a draft or provisional dispensing event based on last-known stock, but cannot guarantee the current shared stock balance.
- Do not let two disconnected terminals both claim the same last unit as confirmed.
- On reconnection, validate stock movement sequence and reservations.
- Conflicts enter a pharmacy reconciliation queue.
- High-risk medication workflows must have stricter offline rules defined by clinical governance.

## 3.10 Attachment synchronisation

Attachments include scans, referral letters, images, lab documents and other files.

- Store attachment metadata in PostgreSQL and binary data in local/object storage.
- Generate UUID and SHA-256 content hash.
- Stage the file locally before acknowledging local save.
- Use resumable chunked upload.
- Encrypt data at rest and in transit.
- Verify content hash after transfer.
- Do not mark an attachment cloud-synced until cloud confirms it.
- Apply retention and access rules to attachment copies.
- Support interrupted upload recovery.
- Do not store large files as base64 in JSONB.

## 3.11 Sync dashboard

Create an operations dashboard showing:
- Device online/offline state.
- Last successful edge contact.
- Last successful cloud contact.
- Pending command count.
- Oldest pending command age.
- Failed command count.
- Conflict count.
- Attachment queue size.
- Edge-to-cloud backlog.
- Disk space and queue capacity.
- Current schema version.
- Last successful backup.
- Last restore test.
- Manual retry and reviewed retry actions with audit.

---

# 4. Flutter application architecture

## 4.1 Supported clients

Prioritise:
- Windows desktop for reception, finance, pharmacy, laboratory and office workstations.
- Linux desktop where hospital deployments require it.
- Android tablets and phones for ward rounds, nursing, mobile clinical work and management.
- iOS only where required by deployment.
- Web should not be the primary offline-critical workstation client unless all required persistence, printing, device and sync capabilities are proven.

## 4.2 Flutter structure

Use feature-first modular organisation with clean boundaries.

Example:

```text
apps/
  hospital_app/
packages/
  design_system/
  core/
  auth/
  local_database/
  sync_engine/
  api_client/
  permissions/
  workflow/
  audit/
  patient_domain/
  encounter_domain/
  nursing_domain/
  pharmacy_domain/
  laboratory_domain/
  billing_domain/
  inventory_domain/
  workforce_domain/
  reporting_domain/
```

Suggested app structure:

```text
lib/
  app/
    app.dart
    bootstrap.dart
    router/
    theme/
  core/
    config/
    errors/
    logging/
    network/
    security/
    device/
    localization/
  data/
    local/
    remote/
    repositories/
    sync/
  domain/
    entities/
    value_objects/
    commands/
    policies/
    repositories/
  features/
    dashboard/
    patients/
    registration/
    encounters/
    emergency/
    opd/
    inpatient/
    nursing/
    pharmacy/
    laboratory/
    radiology/
    billing/
    cashier/
    accounting/
    inventory/
    procurement/
    workforce/
    reports/
    configuration/
    administration/
  shared/
    widgets/
    forms/
    tables/
    printing/
```

## 4.3 Flutter package choices to evaluate

Do not blindly install all packages. Check current maintenance, platform support, licensing, security and compatibility before selecting versions.

- State management: Riverpod.
- Routing: go_router.
- Local relational persistence: Drift/SQLite, or PowerSync SDK where validated.
- HTTP: Dio.
- Models/serialization: freezed and json_serializable.
- Secure secrets: platform secure storage.
- Connectivity signal: connectivity_plus, but never treat connectivity status as proof that a server is reachable.
- Background tasks: platform-specific scheduling where supported; also sync on app startup, foreground/resume, network recovery and user action.
- Logging: structured logging with PHI redaction.
- Forms: typed validation and reusable field components.
- Printing: platform-aware print service and local printer adapters.
- Barcode/QR: validated scanner package or hardware keyboard scanner support.

## 4.4 UI architecture rules

- UI reads repository streams backed by local storage.
- Widgets must not call raw HTTP or SQL directly.
- Repositories are the only application data access boundary.
- Domain commands express user intent.
- Local transaction and queue insertion must be atomic.
- Every form shows save state and sync state.
- Prevent accidental duplicate submission.
- Support keyboard-first desktop operation and touch-friendly mobile operation.
- Use responsive layouts, accessibility, clear focus states and large clinical touch targets.
- Provide clear warnings for stale data and isolated mode.
- Do not block every screen with a global loading spinner when a local snapshot exists.

## 4.5 Design system

Build a premium, calm, professional clinical interface:
- Clear information hierarchy.
- Neutral backgrounds and restrained colour.
- Status colours used consistently.
- High readability and contrast.
- Dense desktop tables with filtering and keyboard navigation.
- Responsive tablet/mobile layouts.
- Consistent patient identity header.
- Clear allergy and safety indicators.
- No decorative clutter.
- Avoid relying on colour alone for clinical status.
- Support light and dark modes if usability testing validates both.
- Localise date, time, currency and language formats.

---

# 5. Backend architecture

## 5.1 Backend recommendation

Use a NestJS modular monolith initially. It offers a clear module structure, validation, dependency injection, OpenAPI generation and TypeScript ecosystem compatibility.

The backend must run in two deployment profiles:
- Edge profile: hospital LAN, local PostgreSQL, local services and no internet dependency for normal operations.
- Cloud profile: central multi-tenant services, cloud PostgreSQL, object storage, reporting and integrations.

Share domain contracts and business rules where appropriate, but do not make the edge call the cloud to validate ordinary local operations.

## 5.2 Backend modules

```text
identity
tenancy
organisation
workforce
devices
authorization
policy_engine
workflow_engine
audit
patients
medical_records
appointments
encounters
triage
clinical_documentation
orders
nursing
wards
beds
pharmacy
medication
laboratory
radiology
billing
payments
cashier
accounting
inventory
procurement
suppliers
facilities
equipment
maintenance
medical_records_management
notifications
reporting
interoperability
sync
attachments
system_configuration
```

## 5.3 API rules

- Version public APIs.
- Validate DTOs and domain commands.
- Enforce tenant/facility boundaries in backend services and database access.
- Use idempotency keys for mutations.
- Use cursor pagination for large lists.
- Use optimistic concurrency/version checks for mutable aggregates.
- Use explicit state transition endpoints/commands.
- Return structured error codes suitable for offline queues.
- Avoid returning sensitive data fields unless required by the user's scope.
- Use correlation IDs and trace IDs.
- Provide health and readiness endpoints.
- Do not expose raw SQL, database errors or stack traces to clients.

---

# 6. Multi-tenancy and organisation model

## 6.1 Tenant model

A tenant represents a hospital organisation or contracted healthcare group. A tenant can have multiple facilities/sites.

All tenant-owned data must have `tenant_id`. Facility-scoped records must also have `facility_id` where applicable.

Use PostgreSQL Row Level Security as defence in depth, not as a substitute for correct backend authorisation. Edge deployments must have clear tenant context and cannot trust a client-supplied tenant ID.

## 6.2 Configurable hierarchy

Support flexible parent-child organisational units:

```text
Hospital / Organisation
  └── Facility / Campus
       └── Directorate / Division
            └── Department
                 └── Unit / Service
                      └── Ward / Room / Operational area
```

Not every hospital uses every level. Avoid fixed assumptions such as every laboratory belonging to one directorate or every ward being under one nursing structure.

Core entities:
- organisations
- facilities
- buildings
- floors
- organisational_units
- organisational_unit_types
- departments
- wards
- rooms
- beds
- service_points
- payment_points
- pharmacies
- laboratories
- imaging_units
- cost_centres

Each unit can have a parent unit, unit type, facility, active dates and configuration.

## 6.3 Workforce model

Separate:
- Person/employee.
- User account.
- Professional registration/credential.
- Job title.
- Position.
- Application role.
- Department membership.
- Time-bounded assignment.
- Shift assignment.
- Temporary acting appointment.
- Delegation.

One staff member can have multiple assignments with different scopes and effective dates.

---

# 7. Configurable authorization architecture

Do not hardcode hospital job titles as the permission model.

Implement a combination of:
- RBAC: role-based permission bundles.
- ABAC: attributes of user, resource, action and environment.
- Policy-based authorization: configurable conditions and decisions.
- Workflow approvals: required authorisation stages.
- Scope controls: tenant, facility, department, ward, service point and assigned-record scope.

## 7.1 Permission model

A permission is an atomic capability:

```text
resource.action
patient.record.view
patient.record.create
patient.record.amend
encounter.open
encounter.close
medication.prescription.create
medication.dispense
medication.administer.record
lab.order.create
lab.result.enter
lab.result.verify
lab.result.release
invoice.create
payment.collect
refund.request
refund.approve
inventory.adjust.request
inventory.adjust.approve
staff.assignment.manage
policy.publish
```

Do not grant broad `admin` or `manage_all` permissions by default.

## 7.2 Roles

Roles are reusable permission bundles, not job titles. Hospitals can create, clone, version and assign role templates.

A staff member can have multiple roles with explicit scope and effective dates. Avoid accidental privilege escalation through broad role inheritance.

## 7.3 Policy context

A policy evaluation can use:

```text
subject:
  user_id
  employment_status
  professional_credentials
  role_assignments
  department_assignments
  facility_assignments
  active_shift
  care_team_assignments

action:
  resource
  operation
  requested_fields

resource:
  tenant_id
  facility_id
  department_id
  ward_id
  patient_id
  owner_id
  status
  sensitivity
  current_version

environment:
  current_server_time
  device_id
  device_trust_state
  network_mode
  emergency_context
  authentication_strength
```

Only expose validated, typed attributes to the policy engine. Do not let administrators write arbitrary SQL, JavaScript or executable code.

## 7.4 Visual IF/ELSE builder

Administrators should configure:
- IF / ELSE IF / ELSE.
- AND / OR / NOT.
- Nested condition groups.
- Equals, not equals, greater than, less than, contains, in list, exists.
- User, role, department, facility, shift, resource, status and time attributes.
- Approval requirements.
- Decision effects: allow, deny, require approval, allow with restrictions.
- Field-level restrictions where needed.
- Policy priority and conflict handling.
- Effective start/end dates.
- Version, draft, review, approval, publish, suspend and rollback.
- Test cases and simulation results.

The builder produces a typed JSON expression tree. The server validates the schema and allowed attributes before activation.

Example:

```json
{
  "schemaVersion": 1,
  "policyId": "policy-example",
  "effect": "allow",
  "when": {
    "all": [
      {
        "attribute": "subject.departmentId",
        "operator": "equals",
        "value": "pharmacy-department"
      },
      {
        "attribute": "environment.activeShift",
        "operator": "equals",
        "value": true
      },
      {
        "attribute": "resource.facilityId",
        "operator": "equals",
        "attributeValue": "subject.activeFacilityId"
      }
    ]
  }
}
```

This is a data representation, not executable source code.

## 7.5 Evaluation rules

- Deny by default.
- Explicit deny takes precedence over ordinary allow.
- Clinical hard constraints cannot be overridden by a tenant policy.
- No policy match means deny.
- Stale policy versions must be visible.
- Policy publication requires appropriate approval.
- Cache policy bundles locally with version and signature.
- Offline decisions must use a known policy version and be labelled with that version.
- High-risk actions may be unavailable in isolated-device mode.
- The edge re-evaluates all commands when they arrive.
- Log decision ID, policy version, actor, resource, action, scope and result.
- Do not expose sensitive policy internals to unauthorised users.

## 7.6 Emergency break-glass access

Implement controlled emergency access:
- Strong authentication.
- Explicit reason.
- Narrow patient/resource scope.
- Time-limited access.
- Prominent UI state.
- Immediate local audit.
- Alert/notification when connected.
- Retrospective review queue.
- Automatic expiry.
- Cannot bypass hard clinical or legal restrictions.

---

# 8. Workflow and approvals engine

Authorization answers “may this actor perform this action?” Workflow answers “what happens next?”

Support configurable workflows with:
- Trigger.
- Initial state.
- Tasks.
- Conditions.
- Transitions.
- Approvals.
- Assignment rules.
- Timers and due dates.
- Escalations.
- Notifications.
- Rejection paths.
- Cancellation.
- Reassignment.
- Handover.
- Completion criteria.
- Audit history.

Use a typed workflow definition and explicit state machine. Do not allow administrators to upload arbitrary code.

Workflow examples:
- Patient registration and duplicate review.
- OPD visit.
- Emergency triage.
- Admission and bed allocation.
- Discharge.
- Laboratory request and result release.
- Prescription and dispensing.
- Purchase requisition and purchase order.
- Stock adjustment.
- Refund request.
- Staff leave approval.
- Equipment maintenance request.

Workflow task assignment does not automatically grant permission to complete every action within that task.

All state transitions must be validated server-side and protected against stale versions and duplicate submissions.

---

# 9. Functional modules and scope

Build the following modules as connected parts of one HIS.

## 9.1 Patient registration and master patient index

Features:
- Patient registration.
- Unique hospital number.
- Temporary offline registration ID.
- Demographic details.
- Contact and next-of-kin.
- Emergency contact.
- Address and location.
- Identification details where appropriate.
- Duplicate detection.
- Patient merge review.
- Consent and communication preferences.
- Patient alerts.
- Deceased status with controlled workflow.
- Patient search with privacy-aware access.
- Patient identity history.

Avoid exposing patient search results to users who do not have a valid operational need.

## 9.2 Appointments and reception

- Appointment scheduling.
- Walk-in queue.
- Department/service routing.
- Check-in.
- Waiting list.
- No-show and cancellation.
- Referral source.
- Visit reason.
- Queue display.
- Patient flow dashboard.
- Offline appointment capture.
- Local printing of queue slips and labels.

## 9.3 Emergency and triage

- Emergency registration.
- Triage assessment.
- Configurable triage categories and local protocol references.
- Presenting complaint.
- Observations.
- Allergy and risk alerts.
- Time-stamped reassessments.
- Escalation.
- Emergency encounter.
- Transfer/admission/discharge workflow.

Clinical thresholds and triage protocols must be configured and approved by qualified clinical governance stakeholders. Do not invent them.

## 9.4 OPD and clinical encounters

- Encounter lifecycle.
- Clinician assignment.
- History.
- Examination.
- Observations.
- Diagnosis.
- Clinical notes.
- Orders.
- Prescriptions.
- Referrals.
- Follow-up.
- Clinical coding.
- Encounter closure.
- Amendments and addenda.
- Encounter timeline.

## 9.5 Inpatient and bed management

- Admission.
- Bed request.
- Bed availability.
- Bed allocation.
- Transfer.
- Ward round.
- Daily progress.
- Nursing plan.
- Discharge planning.
- Discharge summary.
- Bed cleaning/turnover status.
- Occupancy dashboards.
- Isolation and special bed attributes.
- Temporary bed holds.

Bed allocation must be an edge-authoritative operation when connected. Disconnected device entries remain provisional until validated.

## 9.6 Nursing and ward operations

- Nursing assessment.
- Care plans.
- Vital signs.
- Fluid balance.
- Intake/output.
- Medication administration record.
- Wound care.
- Nursing notes.
- Shift handover.
- Patient assignment.
- Ward task list.
- Incident reporting.
- Escalation.
- Ward supplies.
- Staffing and occupancy dashboard.

Ward In-Charge capabilities are configurable and scoped to assigned wards. They do not automatically include access to all clinical, financial or pharmacy operations.

## 9.7 Pharmacy

Submodules:
- Outpatient pharmacy.
- Inpatient pharmacy.
- Central medical store.
- Satellite pharmacies.
- Medication catalogue.
- Formulary.
- Prescription queue.
- Clinical verification.
- Dispensing.
- Partial dispensing.
- Substitution under authorised policy.
- Batch/lot tracking.
- Expiry tracking.
- FEFO stock picking.
- Returns.
- Quarantine.
- Recall.
- Stock transfer.
- Requisition.
- Stock count.
- Adjustment request/approval.
- Controlled medicines register where applicable.
- Medication administration interface.
- Dispensing labels and receipts.
- Pharmacy reports.

Maintain distinct states:
- Prescribed.
- Reviewed.
- Approved where required.
- Dispensed.
- Partially dispensed.
- Cancelled.
- Administered.
- Refused.
- Omitted.
- Returned.

A pharmacist's clinical authority must be validated through professional and hospital governance rules. The application must not invent medication doses or treatment recommendations.

## 9.8 Laboratory Information Management System

- Test catalogue.
- Test panels.
- Specimen types.
- Collection instructions.
- Lab orders.
- Collection.
- Accessioning.
- Barcode labels.
- Specimen receipt.
- Rejection reasons.
- Aliquoting.
- Worklists.
- Bench assignment.
- Processing.
- Result entry.
- Result validation.
- Result verification.
- Result release.
- Corrected/amended result.
- Critical result notification.
- Quality control.
- Reagent inventory.
- Equipment maintenance/calibration.
- Sample traceability.
- Instrument integration adapters.
- Turnaround-time reporting.

Maintain specimen, test, result and report as distinct related records. Result verification and release must be permission-controlled.

## 9.9 Radiology and imaging

- Imaging orders.
- Scheduling.
- Modality worklists.
- Procedure status.
- Report entry.
- Report verification.
- Report release.
- Image metadata.
- PACS/DICOM integration adapter.
- Critical finding notification.
- Equipment maintenance.
- Radiation safety documentation where applicable.

Do not store large imaging studies directly in relational database rows.

## 9.10 Billing and cashiering

- Service catalogue.
- Price lists.
- Payer categories.
- Insurance/payer configuration.
- Estimates.
- Invoices.
- Invoice lines.
- Discounts.
- Waivers.
- Deposits.
- Payment allocations.
- Receipts.
- Refund requests.
- Refund approvals.
- Reversals.
- Cash drawers.
- Payment points.
- Shift opening/closing.
- Reconciliation.
- Outstanding balances.
- Credit management.
- Financial audit.

A bill is not a payment. Payment status must be based on confirmed ledger/provider evidence.

## 9.11 Accounting

- Chart of accounts.
- Journal entries.
- General ledger.
- Accounts receivable.
- Accounts payable.
- Cash and bank accounts.
- Cost centres.
- Revenue categories.
- Expense categories.
- Reconciliation.
- Period close.
- Financial statements.
- Audit exports.

Use double-entry accounting where the accounting module is in scope. Financial ledger entries must be immutable; corrections use reversing/adjusting entries.

## 9.12 Inventory and procurement

- Item catalogue.
- Units of measure.
- Warehouses and stores.
- Requisitions.
- Purchase requests.
- Approval matrix.
- Supplier management.
- Quotations.
- Purchase orders.
- Goods received notes.
- Batch/lot and expiry.
- Stock ledger.
- Transfers.
- Returns.
- Stock counts.
- Adjustments.
- Reorder thresholds.
- Procurement reporting.

## 9.13 Human resources and shifts

- Employee profile.
- Credentials and licences.
- Contracts.
- Job titles.
- Positions.
- Assignments.
- Departments.
- Shift templates.
- Shift rosters.
- Leave.
- Attendance.
- Overtime.
- Handover.
- Training.
- Performance records where approved.
- Payroll integration boundary.

Shift patterns and times must be configurable per facility and unit. Do not assume only morning, afternoon and night shifts.

## 9.14 Facilities and biomedical engineering

- Buildings and rooms.
- Equipment register.
- Asset identifiers.
- Preventive maintenance.
- Repair requests.
- Work orders.
- Vendor/service history.
- Calibration.
- Downtime.
- Safety checks.
- Utilities and facility incidents.
- Maintenance inventory.

## 9.15 Medical records and health information management

- Record completeness.
- Coding.
- Document scanning.
- Release of information.
- Record correction.
- Retention.
- Archiving.
- Record access requests.
- Disclosure tracking.
- Data quality checks.
- Downtime reconciliation.
- Patient record merge review.

## 9.16 Management and reporting

Dashboards:
- Executive.
- Medical director.
- Nursing director.
- Department head.
- Ward In-Charge.
- Pharmacy manager.
- Lab manager.
- Finance manager.
- HR manager.
- Procurement.
- Medical records.
- IT/edge operations.

Reports must respect row-level scope and field-level confidentiality. Aggregate reports should minimise patient-identifiable data.

---

# 10. Core data model

The full schema must be designed in migrations and documented with an ERD. The following is the domain map, not a complete SQL migration.

## 10.1 Shared core tables

```text
organizations
facilities
buildings
floors
organisational_units
wards
rooms
beds
service_points
payment_points
users
employees
professional_credentials
job_titles
positions
staff_assignments
shift_templates
shifts
shift_assignments
devices
```

## 10.2 Patient and clinical tables

```text
patients
patient_identifiers
patient_contacts
patient_addresses
patient_relationships
patient_consents
patient_alerts
patient_merge_requests
appointments
queues
encounters
encounter_participants
clinical_notes
clinical_note_amendments
observations
vital_signs
conditions
diagnoses
allergies
procedures
clinical_orders
referrals
admissions
bed_assignments
care_plans
nursing_assessments
nursing_notes
medication_administration_records
discharge_summaries
```

## 10.3 Pharmacy and inventory tables

```text
medications
medication_ingredients
formulary_items
prescriptions
prescription_items
dispensing_events
dispensing_items
medication_returns
pharmacies
warehouses
inventory_items
inventory_batches
stock_ledger
stock_reservations
stock_transfers
stock_counts
stock_adjustment_requests
suppliers
purchase_requisitions
purchase_orders
goods_received_notes
```

## 10.4 Laboratory and radiology tables

```text
lab_tests
lab_panels
lab_orders
specimens
specimen_events
lab_worklists
lab_results
lab_result_versions
lab_verifications
lab_releases
lab_quality_controls
lab_reagents
lab_instruments
instrument_messages
imaging_orders
imaging_procedures
imaging_reports
imaging_report_versions
imaging_studies
```

## 10.5 Finance tables

```text
service_catalogue
price_lists
price_list_items
payers
invoices
invoice_lines
payment_attempts
payments
payment_allocations
receipts
cash_drawers
cashier_shifts
refund_requests
refund_approvals
refunds
ledger_accounts
journal_entries
journal_lines
reconciliation_batches
```

## 10.6 Configuration and governance tables

```text
roles
permissions
role_permissions
user_role_assignments
permission_scopes
policy_definitions
policy_versions
policy_assignments
policy_test_cases
policy_approvals
workflow_definitions
workflow_versions
workflow_steps
workflow_transitions
workflow_instances
workflow_tasks
workflow_approvals
audit_events
configuration_changes
notification_rules
notification_deliveries
```

## 10.7 Data modelling rules

- Use UUID primary keys.
- Include tenant and facility scope consistently.
- Use UTC timestamps in storage; render local time based on facility timezone.
- Store currency with explicit ISO currency code and minor-unit precision.
- Use explicit enums/reference tables for lifecycle state.
- Use foreign keys and unique constraints.
- Use soft deletion only for records where legally and operationally appropriate.
- Prefer append-only events for clinical, stock, payment, audit and approval histories.
- Keep created_by, created_at, updated_by, updated_at and version where appropriate.
- Store source device and source facility.
- Avoid unbounded JSON blobs for core clinical/financial structures.
- JSONB is appropriate for validated policy trees, extension metadata and integration payloads.
- Never put binary attachments in JSONB.
- Define retention and archival rules with legal review.

---

# 11. Security and privacy requirements

## 11.1 Identity and authentication

- Unique user identity.
- Strong password hashing through a proven identity provider.
- MFA for privileged and remote access.
- Device registration and revocation.
- Session expiry and reauthentication.
- Role and assignment effective dates.
- Local authentication fallback for internet outages.
- No shared staff accounts.
- No hardcoded default production credentials.
- Secure password reset and account recovery.
- Privileged actions require stronger authentication where appropriate.

## 11.2 Offline authentication

Offline login is a major threat surface.

- A user must have authenticated successfully and provisioned an offline-capable credential before losing connectivity.
- Store only a securely protected verifier/token, not a plaintext password.
- Use device-bound credentials where feasible.
- Apply a configurable offline session lifetime.
- Apply local lockout and device trust checks.
- Do not allow new users or newly granted privileges to appear offline without a signed policy/configuration update.
- Revalidate against the edge on reconnection.
- Privileged actions can require edge connectivity or stronger offline controls.
- Provide revocation handling and a documented lost-device procedure.

## 11.3 Data protection

- TLS for all client/server communication, including LAN.
- Encryption at rest for edge disks, backups and local device storage.
- Platform-backed key storage.
- Key rotation and revocation.
- PHI redaction from logs.
- Screen lock and session timeout.
- Least-privilege database accounts.
- Secrets management.
- Backup encryption.
- Secure file permissions.
- No PHI in crash analytics unless explicitly approved and protected.

## 11.4 Audit

Audit events should be append-only and include:
- Actor.
- User role/assignment context.
- Device.
- Tenant/facility.
- Patient/resource reference.
- Action.
- Before/after reference or structured diff where appropriate.
- Reason.
- Timestamp at source and server receipt.
- Policy version and decision.
- Correlation and causation IDs.
- Offline/online mode.
- Sync status.

Audit records must not be editable by ordinary administrators. Any legally required correction must be another auditable event.

## 11.5 Security testing

- Tenant isolation tests.
- Broken object-level authorisation tests.
- Privilege escalation tests.
- Offline token theft tests.
- Device revocation tests.
- Replay/idempotency tests.
- SQL injection and input validation tests.
- File upload validation.
- Backup confidentiality tests.
- Audit tampering tests.
- Penetration test before production.
- Dependency and container image scanning.

---

# 12. Interoperability and standards

Design the internal model so it can map to relevant standards rather than making the product impossible to integrate later.

Evaluate:
- HL7 FHIR resources and REST patterns for interoperability.
- DICOM/DICOMweb for imaging.
- LOINC for laboratory observations/tests where applicable.
- SNOMED CT and ICD coding according to licensing and local requirements.
- Local Ghana Health Service reporting and approved data exchange requirements.
- National patient identifiers and health information exchange interfaces where officially available.

Do not claim conformance merely because the application uses similar field names. Implement, validate and test actual profiles and exchange requirements.

Use version-aware APIs and conditional updates where appropriate. FHIR's HTTP specification describes version identifiers and ETags for resource versioning.

---

# 13. Reliability, backup and disaster recovery

## 13.1 Reliability goals

Agree service-level objectives with each hospital. Initial engineering targets to validate:
- Local read operations should feel immediate from device storage.
- LAN operations should remain usable during public internet outages.
- Every locally acknowledged write must survive application restart and ordinary device restart, subject to storage hardware failure.
- Every edge-accepted transaction must be recoverable from durable database storage and backups.
- Cloud sync must resume automatically after connectivity returns.
- Sync retries must not duplicate business transactions.
- All unsynchronised work must be visible.

## 13.2 Backup strategy

Use:
- Continuous or frequent PostgreSQL WAL archiving where appropriate.
- Scheduled full/base backups.
- Encrypted off-site backups.
- Local backup copy for recovery during internet outage.
- Separate backup credentials.
- Immutable or protected backup retention where available.
- Attachment/object storage backups.
- Policy/configuration backups.
- Device data recovery guidance.
- Regular restore drills.

RAID is not backup. Replication is not backup. A successful backup job is not proof that restore works.

## 13.3 Recovery objectives

Define per deployment:
- RPO: maximum acceptable data loss window.
- RTO: maximum acceptable service restoration time.
- Local edge recovery procedure.
- Full site disaster recovery procedure.
- Lost device procedure.
- Corrupt local database procedure.
- Cloud region failure procedure.

Test restoration, not just backup creation.

---

# 14. Notifications and operational communications

Support:
- In-app notifications.
- Local LAN alerts.
- Email/SMS/WhatsApp integrations where configured and legally appropriate.
- Escalations.
- Critical result notifications.
- Pending approval reminders.
- Stock expiry/reorder alerts.
- Overdue task alerts.
- Sync health alerts.
- Edge server and backup alerts.

During internet outages, use local in-app notifications and local dashboards. External messaging is best-effort and cannot be a required dependency for critical local workflows.

---

# 15. Printing, devices and integrations

Plan adapters for:
- Patient wristband printers.
- Prescription printers.
- Receipt printers.
- Barcode/QR scanners.
- Label printers.
- Document scanners.
- Laboratory instruments.
- Radiology/PACS.
- Payment providers.
- SMS gateways.
- Accounting systems.
- National or insurer systems.

Build an adapter boundary. Do not couple core domain logic to one printer, scanner, lab analyser or payment provider.

Printing should work over the LAN without cloud access. Store print job status and reprint audit events.

---

# 16. Configuration centre

Provide a dedicated configuration centre for authorised hospital administrators.

Sections:
1. Organisation and facilities.
2. Departments, units, wards and beds.
3. Staff, positions and assignments.
4. Roles and permission catalogue.
5. Visual policy builder.
6. Workflow designer.
7. Shift templates and rosters.
8. Service catalogue and price lists.
9. Payment points and cashier rules.
10. Pharmacy configuration.
11. Laboratory configuration.
12. Inventory and procurement.
13. Notifications and escalation.
14. Data retention and privacy settings.
15. Devices and offline policies.
16. Integration settings.
17. Reports and dashboards.
18. Audit and configuration history.

Configuration lifecycle:
- Draft.
- Validate.
- Simulate/test.
- Review.
- Approve.
- Publish.
- Effective date.
- Rollback/suspend.

Never allow a tenant to configure away mandatory platform security safeguards or professional/legal constraints.

---

# 17. Roles and default templates

Ship starter templates, but allow hospitals to clone and configure them.

Potential templates:
- Hospital executive.
- Medical director.
- Clinical department head.
- Doctor/consultant.
- Medical officer.
- House officer.
- Nursing director.
- Ward In-Charge.
- Registered nurse.
- Enrolled nurse.
- Midwife.
- Pharmacist.
- Pharmacy technician.
- Pharmacy storekeeper.
- Laboratory manager.
- Laboratory scientist/technologist.
- Phlebotomist.
- Radiographer.
- Cashier.
- Finance officer.
- Accountant.
- HR officer.
- Procurement officer.
- Storekeeper.
- Medical records officer.
- Receptionist.
- IT administrator.
- System security administrator.
- Auditor.
- Facilities/biomedical technician.

Templates are examples, not universal job descriptions. Professional scope and actual hospital responsibilities must be validated locally.

---

# 18. Testing strategy

Testing must be designed from the beginning.

## 18.1 Unit tests

- Policy evaluator.
- Workflow transitions.
- Domain validation.
- Financial calculations.
- Stock ledger.
- Medication state transitions.
- Sync event serialization.
- Idempotency.
- Conflict detection.
- Patient identifier generation.

## 18.2 Integration tests

- Flutter local database transaction and outbox.
- Device upload to edge.
- Edge acceptance and receipt.
- Edge outbox to cloud.
- Cloud inbox deduplication.
- Attachment resume.
- Policy evaluation on edge.
- Workflow task creation.
- Audit event atomicity.

## 18.3 Offline and failure tests

Simulate:
- Internet disconnected for 24 hours.
- Edge unreachable.
- LAN switch/AP interruption.
- Device loses power immediately after local commit.
- Device restarts during upload.
- Edge restarts after commit but before response.
- Duplicate upload.
- Out-of-order upload.
- Cloud accepts event but acknowledgement is lost.
- Disk nearly full.
- Attachment transfer interruption.
- Device clock drift.
- Two devices edit same patient demographics.
- Two isolated terminals attempt same bed.
- Two isolated pharmacy devices attempt last stock item.
- Stale policy version.
- Revoked device reconnects.
- User's shift ends while offline.
- Cloud schema is newer than edge schema.

## 18.4 Clinical safety tests

- Unauthorized patient record access.
- Wrong-patient selection prevention.
- Allergy alert visibility.
- Prescription change after dispensing.
- Duplicate lab result release.
- Corrected result notification.
- Patient merge with linked encounters.
- Break-glass access and review.
- Medication administration duplicate prevention.
- Discharge while required tasks remain open.

## 18.5 Financial tests

- Duplicate payment request.
- Timeout after payment commit.
- Cash drawer close with outstanding receipts.
- Refund initiated by one user and approved by another.
- Offline receipt reconciliation.
- Provider callback replay.
- Partial payment allocation.
- Reversal and adjustment.
- Currency precision.

---

# 19. Delivery roadmap

Do not attempt to build every module simultaneously. Build the platform foundations, prove offline reliability, then add clinical and operational modules in controlled slices.

## Phase 0 — Discovery and repository foundation

Deliver:
- Repository assessment.
- Domain glossary.
- Hospital stakeholder validation plan.
- Architecture decision records.
- Threat model.
- Product backlog.
- Development environments.
- CI pipeline.
- Coding standards.
- Test strategy.

Exit criteria:
- Team understands the edge/cloud/device topology.
- No unresolved architectural ambiguity around data ownership and offline behaviour.

## Phase 1 — Platform foundation

Build:
- Flutter app shell.
- Design system.
- NestJS backend shell.
- PostgreSQL migrations.
- Tenant and facility model.
- User and device identity.
- Local SQLite database.
- Local repositories.
- API contracts.
- Structured logging.
- Audit foundation.

Exit criteria:
- User can sign in, see a local dashboard, create a test record offline, restart the app and retain the record.

## Phase 2 — Edge server and LAN

Build:
- Docker Compose edge deployment.
- Edge PostgreSQL.
- Edge API.
- Local authentication.
- LAN service discovery.
- TLS certificates.
- Device registration.
- Health monitoring.
- Local backup.

Exit criteria:
- Multiple Flutter devices on LAN can read and write shared edge data while internet is disconnected.

## Phase 3 — Device-to-edge sync

Build:
- Durable local command queue.
- Idempotency.
- Edge receipts.
- Incremental downloads.
- Cursor/checkpoint.
- Conflict inbox.
- Retry/backoff.
- Sync dashboard.
- Attachment transfer.

Exit criteria:
- Devices survive disconnection/restart and synchronise without duplicate commands.

## Phase 4 — Edge-to-cloud sync

Build:
- Transactional outbox.
- Cloud inbox/deduplication.
- Site identity and credentials.
- Schema version negotiation.
- Retry/dead-letter handling.
- Cloud backup.
- Cloud monitoring.

Exit criteria:
- Disconnect internet for a long test window, continue hospital operations, reconnect and prove all accepted edge events reach cloud exactly once in business effect.

## Phase 5 — Identity, roles, policies and workflow

Build:
- Permission catalogue.
- Role templates.
- Scope assignments.
- ABAC context.
- Policy evaluator.
- IF/ELSE visual editor.
- Policy simulation.
- Policy approval/versioning.
- Workflow definitions and runtime.
- Audit and break-glass.

Exit criteria:
- Hospital administrator can create a scoped role and policy without code changes; backend enforcement and tests prove it.

## Phase 6 — Patient administration and core clinical

Build:
- Patient registration.
- Patient master index.
- Appointment/reception.
- OPD encounters.
- Emergency/triage.
- Clinical documentation.
- Diagnoses and orders.
- Referral and follow-up.

Exit criteria:
- Full outpatient journey works offline on LAN and reconciles to cloud.

## Phase 7 — Inpatient and nursing

Build:
- Admissions.
- Wards/beds.
- Nursing assessments.
- Vitals.
- Care plans.
- Shift handover.
- Ward dashboards.
- Discharge.

Exit criteria:
- Inpatient journey and handover tested across roles and offline conditions.

## Phase 8 — Pharmacy and inventory

Build:
- Medication catalogue.
- Prescriptions.
- Pharmacy verification.
- Dispensing.
- Stock ledger.
- Batch/expiry.
- Requisitions.
- Returns.
- Controlled approvals.

Exit criteria:
- Stock and dispensing integrity holds under concurrent LAN activity and isolated-device conflict tests.

## Phase 9 — Laboratory and radiology

Build:
- Lab orders/specimens/worklists/results/verification/release.
- QC and reagent stock.
- Instrument adapters.
- Imaging orders/reports.
- DICOM/PACS integration boundary.

Exit criteria:
- Sample traceability, result amendment and release audit are demonstrated.

## Phase 10 — Finance and procurement

Build:
- Billing.
- Payment points.
- Cashier shifts.
- Receipts.
- Refund approvals.
- Accounting ledger.
- Procurement and supplier workflows.

Exit criteria:
- Financial reconciliation and idempotency tests pass, including offline cash capture.

## Phase 11 — Workforce, facilities and reporting

Build:
- HR.
- Shift scheduling.
- Leave.
- Attendance.
- Equipment.
- Maintenance.
- Management dashboards.
- Reporting and exports.

## Phase 12 — Pilot, hardening and rollout

- Deploy to a test hospital environment.
- Validate all workflows with actual departments.
- Conduct privacy/security review.
- Perform penetration test.
- Perform disaster recovery drill.
- Train administrators and staff.
- Pilot with limited departments.
- Monitor sync backlog and data quality.
- Expand in stages.
- Establish support and upgrade procedures.

---

# 20. First vertical slice the AI agent must build

Do not start by building a full patient chart or every dashboard.

Build a demonstrable platform slice:

1. Hospital tenant and facility.
2. One edge server running PostgreSQL and NestJS.
3. Flutter desktop client with SQLite.
4. Device registration.
5. Local login/session.
6. A simple configurable resource called `operational_notes`.
7. Permission: `operational_note.create` and `operational_note.view`.
8. A role assigned to a department and facility.
9. A policy requiring active assignment to that facility.
10. Create note while connected to edge.
11. Disconnect internet; create note from multiple LAN clients.
12. Verify all clients connected to edge can see accepted notes.
13. Disconnect one client from LAN; create a local note.
14. Restart that client; verify the note remains.
15. Reconnect; upload and receive an edge acknowledgement.
16. Disconnect cloud; continue edge operations.
17. Reconnect cloud; edge outbox drains.
18. Verify duplicate retries do not duplicate records.
19. Verify audit history and policy decision.
20. Demonstrate conflict handling and a visible sync dashboard.

Only after this slice passes should the agent scale the architecture to patient, clinical, pharmacy and finance modules.

---

# 21. Acceptance criteria for the complete system

The system is not production-ready until all of these are true:

- A hospital can configure its own organisation structure.
- A hospital can create custom roles and atomic permissions.
- A hospital can build, test, approve and publish IF/ELSE policies.
- Access is enforced on backend APIs and data access paths.
- Users are restricted by tenant, facility, department, ward and assignment scope.
- Workflows and approval chains can be configured without code.
- Flutter clients persist work locally.
- The hospital can operate across its LAN with public internet disconnected.
- Local server and cloud synchronisation are separate and independently monitored.
- Device writes are durable and idempotent.
- Edge-to-cloud sync uses transactional outbox/inbox patterns.
- Conflicts are visible and resolved through domain-specific workflows.
- Patient identity and clinical histories are not silently merged or overwritten.
- Financial and inventory ledgers preserve correction history.
- Attachments resume after interruption.
- User/device revocation and offline session policies are implemented.
- Backup restoration has been tested.
- Disaster recovery objectives are documented.
- Clinical stakeholders have approved relevant workflows.
- Security, privacy and legal reviews have been completed.
- The pilot hospital has signed off operational acceptance.

---

# 22. Key architecture decisions to record

Create ADRs for:

1. Flutter desktop/mobile as the primary application client.
2. SQLite per device; PostgreSQL at edge and cloud.
3. Hospital edge server is the LAN operational authority.
4. Cloud outage must not block local hospital operations.
5. Two-hop synchronisation: device-to-edge and edge-to-cloud.
6. Transactional outbox/inbox and idempotent command handling.
7. Domain-specific conflict resolution; no blanket last-write-wins.
8. NestJS modular monolith as initial backend.
9. Configurable RBAC + ABAC + policy engine.
10. Separate workflow engine.
11. Append-only audit, clinical amendment and financial correction patterns.
12. Versioned configuration and policy publishing.
13. PowerSync evaluation for device-to-edge sync, with proof-of-concept before adoption.
14. No direct multi-device SQLite network-share database.
15. No direct uncontrolled bidirectional PostgreSQL replication as the application sync model.

---

# 23. Research and reference material

The following references informed this architecture. The agent should re-check current documentation and package compatibility before implementation.

## Flutter and local persistence

- Flutter offline-first architecture: https://docs.flutter.dev/app-architecture/design-patterns/offline-first
- Flutter database selection: https://docs.flutter.dev/data-and-backend/persistence/choose-a-database
- Flutter SQLite persistence: https://docs.flutter.dev/cookbook/persistence/sqlite
- SQLite Write-Ahead Logging: https://www.sqlite.org/wal.html

## Sync and PostgreSQL

- PowerSync Supabase integration overview: https://supabase.com/partners/catalog/powersync
- PowerSync Flutter SDK: https://pub.dev/packages/powersync
- PowerSync self-hosted service: https://docs.powersync.com/configuration/powersync-service/self-hosted-instances
- PowerSync setup guide: https://docs.powersync.com/intro/setup-guide
- PowerSync client integration and mutation uploader: https://docs.powersync.com/configuration/app-backend/client-side-integration
- PostgreSQL logical replication conflicts: https://www.postgresql.org/docs/current/logical-replication-conflicts.html

## Healthcare platforms and interoperability

- OpenMRS: https://openmrs.org/
- Bahmni: https://www.bahmni.org/
- OpenELIS Global: https://openelis-global.org/
- GNU Health: https://www.gnuhealth.org/
- HL7 FHIR: https://hl7.org/fhir/
- FHIR HTTP and resource versioning: https://hl7.org/fhir/R4/http.html
- WHO Laboratory Quality Stepwise Implementation: https://extranet.who.int/lqsi/

## Ghana context

- Ghana Health Service and Ministry of Health policies and official guidance must be checked against current approved versions before production.
- Confirm applicable Data Protection Act, health records, professional practice, pharmacy, laboratory, electronic transactions, cybersecurity and national health information exchange obligations with qualified Ghanaian legal and clinical stakeholders.
- Do not claim regulatory compliance until the exact deployment and operating procedures have been assessed.

---

# 24. Final instruction to the AI agent

Build the platform in the order specified.

The most important product differentiator is not the number of screens. It is the combination of:

1. Hospital-configurable operations and permissions.
2. A reliable local LAN operating environment.
3. Durable device-level offline work.
4. Safe, auditable synchronisation to the hospital edge and then to cloud.
5. Integrated clinical, pharmacy, laboratory, financial and administrative workflows.

Do not compromise these foundations to ship screens faster.

Start by inspecting the repository, creating the architecture decision records and implementing the first vertical slice in Section 20. Keep `docs/IMPLEMENTATION_STATUS.md` updated with completed work, tests, known limitations and the next task. Do not mark a phase complete until its acceptance criteria are demonstrated.

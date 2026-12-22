# Hospital Enterprise Management System (HEMS)

## Detailed role, permission, workflow and department specification

**Target:** Ghana-first \| Single-hospital deployment initially \|
Configurable from district to teaching-hospital scale\
**Document type:** Product requirements and operational design
reference\
**Status:** Discovery baseline --- validate with hospital leadership,
clinicians, pharmacists, laboratory professionals, finance officers, HR
and Ghanaian regulatory stakeholders before implementation.

------------------------------------------------------------------------

## 1. Purpose and design principles

This document translates a hospital's organisational structure into
concrete software behaviour: what each user can see, create, edit,
approve, dispense, reconcile, assign, transfer, close and audit.

The system should be an integrated hospital enterprise platform, not a
collection of disconnected CRUD screens. Patient care, pharmacy,
laboratory, billing, workforce, procurement, facilities and accounting
must exchange trusted information while retaining clear ownership of
each record.

### 1.1 Core principles

1.  **One patient identity, many encounters.** A patient has a
    longitudinal record; each OPD visit, emergency visit, admission,
    procedure or follow-up is a separate encounter or episode.
2.  **One employee identity, many assignments.** An employee may have a
    substantive department, temporary ward rotation, acting position and
    several shift assignments over time.
3.  **Separate job title, position, application role and permission.**
    "Staff Nurse" is a job title; "Ward In-Charge" is a
    position/assignment; `ward.incharge` is an application role;
    view/approve/assign are individual privileges.
4.  **Scope every permission.** A user may have permission to manage
    rosters only for their ward, not every ward in the hospital.
5.  **Clinical authority is not financial authority.** A clinician may
    order a service but cannot collect or reconcile payment unless
    separately authorised.
6.  **A prescription is not dispensing; dispensing is not
    administration.** Record each event separately.
7.  **A bill is not a payment.** An invoice, payment attempt, confirmed
    payment, allocation, refund and accounting journal are distinct
    records.
8.  **No silent overwrites.** Clinical notes, results, payments, stock
    movements and approvals need versioning or append-only corrections.
9.  **Configuration before custom code.** Hospitals differ in
    departments, shift times, fee schedules, approval chains, ward types
    and service availability.
10. **Safe downtime is part of the product.** The hospital needs
    controlled paper/ offline procedures and later reconciliation when
    the system is unavailable.

### 1.2 Important terminology

  -----------------------------------------------------------------------
  Term                                Meaning
  ----------------------------------- -----------------------------------
  Hospital                            The legal/operational health
                                      facility

  Branch/site                         A physically separate campus or
                                      satellite facility

  Division/directorate                A top-level organisational grouping

  Department                          A functional service such as
                                      Nursing, Pharmacy or Finance

  Unit                                A sub-unit such as OPD, Laboratory
                                      or Female Medical Ward

  Ward                                An inpatient clinical unit

  Room                                A physical space inside a
                                      building/floor/unit

  Bed                                 A patient accommodation resource

  Employee                            The human being employed or engaged
                                      by the hospital

  Position                            A post in the organisational
                                      structure

  Assignment                          An employee's time-bounded
                                      placement in a
                                      department/unit/position

  Application role                    A bundle of system privileges

  Encounter                           A specific episode of care

  Admission                           An inpatient episode

  Order                               A request for a service, test,
                                      medicine or procedure

  Dispense                            Pharmacy issues medicine to a
                                      patient or authorised ward stock

  Administration                      A clinician gives a medication dose
                                      to a patient

  Invoice                             A financial request for payment

  Receipt                             Evidence of payment received

  Cost centre                         The accounting unit to which
                                      income/cost is attributed
  -----------------------------------------------------------------------

------------------------------------------------------------------------

# 2. User identity, role and permission model

## 2.1 Do not model a user as one fixed role

A user account should link to an employee or other person record. An
employee may hold multiple roles and assignments, but the system must
require the user to select or operate within an authorised context when
needed.

Recommended entities:

-   `users`: login identity, authentication status, MFA and session
    controls.
-   `employees`: employment/personnel profile.
-   `professional_credentials`: licence, registration body, registration
    number, expiry, verification status.
-   `employment_contracts`: employer, contract type, start/end dates and
    status.
-   `positions`: defined posts in the hospital.
-   `organisational_units`: directorates, departments, wards and units.
-   `employee_assignments`: employee, position, unit, supervisor,
    start/end dates, FTE and assignment type.
-   `roles`: named privilege bundles.
-   `permissions`: atomic actions such as `pharmacy.dispense`.
-   `role_permissions`: role-to-permission mapping.
-   `user_role_assignments`: user, role, scope, effective dates and
    grantor.
-   `delegations`: temporary authority granted to another user.
-   `audit_events`: actor, action, resource, timestamp, reason,
    before/after reference and source device.

## 2.2 Permission dimensions

Every permission decision should consider:

-   **Action:** view, create, edit, submit, approve, reject, dispense,
    administer, refund, reverse, export, configure.
-   **Resource:** patient, encounter, prescription, invoice, stock
    batch, roster, room, asset, employee.
-   **Scope:** hospital, branch, department, unit, ward, assigned
    patients, own transactions.
-   **Context:** active assignment, current shift, care relationship,
    emergency access, transaction status.
-   **Sensitivity:** ordinary, restricted, highly sensitive clinical,
    financial, HR or safeguarding information.
-   **Time:** effective from/until; temporary acting assignment;
    shift-based access if required.

A role should not automatically grant access to every record in the
hospital. Use least privilege and explicit scope.

## 2.3 Standard action vocabulary

  Permission   Meaning
  ------------ -----------------------------------------------
  View         Read permitted information
  Create       Add a new record
  Edit         Modify a record while editable
  Submit       Send a record into a workflow
  Verify       Check completeness/identity/quality
  Approve      Authorise a controlled action
  Reject       Return with reason
  Sign         Apply an attributable professional sign-off
  Dispense     Issue prescribed medication
  Administer   Record a medication dose given
  Post         Commit a financial or inventory transaction
  Reverse      Create a controlled correcting transaction
  Void         Cancel an uncompleted transaction with reason
  Export       Produce a controlled extract
  Configure    Change master data or rules
  Audit        Review history without altering it

Deletion of signed clinical records, posted payments, posted journals
and completed stock movements should generally be prohibited.
Corrections should be new linked records with reason, author and
timestamp.

------------------------------------------------------------------------

# 3. Hospital leadership and governance users

## 3.1 Governing board / governing authority

**Purpose:** Strategic oversight, policy approval and accountability.
This is not normally a day-to-day operational account.

**Can see:** - High-level performance indicators. - Approved strategic
plans and budgets. - Aggregated patient service volumes. - Financial
statements and audit findings. - Quality, safety and risk summaries. -
Major capital projects and procurement summaries. - Compliance and
accreditation status.

**Can do:** - Review board packs. - Record meeting decisions and
resolutions. - Approve matters explicitly delegated to the board. -
Track action owners and deadlines. - Review risk registers and audit
responses.

**Must not ordinarily see:** identifiable patient clinical notes,
routine medication records, individual staff disciplinary files or
detailed cashier transactions unless a lawful, documented oversight need
exists.

## 3.2 Medical Director / Chief Executive

**Purpose:** Overall hospital performance and clinical/organisational
leadership.

**Dashboard:** - Current admissions, discharges and transfers. - Bed
occupancy by ward and facility. - Emergency and OPD activity. - Theatre
utilisation and cancellations. - Laboratory turnaround-time
indicators. - Critical incident and patient safety summaries. - Staff
coverage and high-level absence indicators. - Revenue, expenditure, cash
position and budget variance. - Pharmacy and critical supply
stock-outs. - Facility downtime and unresolved high-priority
maintenance.

**Can do:** - Review and approve delegated hospital-wide policies. -
Assign accountable owners to operational actions. - Review department
performance. - Approve selected staffing, expenditure and service
changes according to delegated authority. - Escalate clinical risk and
operational failures. - Request investigations and management reports. -
Monitor corrective-action completion.

**Controls:** Do not provide unrestricted editing of clinical notes,
laboratory results, prescriptions, receipts or journals. Executive
oversight should be read-oriented with explicit approval actions.

## 3.3 Hospital Administrator / Operations Administrator

**Purpose:** Coordinate daily non-clinical operations and
cross-department dependencies.

**Can see:** department operational status, queues, facility issues,
staff coverage summaries, patient flow bottlenecks, visitor/security
issues, procurement status and service disruptions.

**Can do:** coordinate daily operations, assign administrative actions,
manage approved operational schedules, review facility requests,
coordinate interdepartmental escalations and prepare management reports.

**Cannot:** independently change clinical decisions, sign laboratory
results, prescribe, dispense, or post/reverse financial entries without
a separate role.

## 3.4 Director of Clinical Services

**Can see:** clinical activity across authorised services, clinician
coverage, patient flow, referrals, clinical documentation completion,
safety events and quality indicators.

**Can do:** oversee clinical service configuration, assign clinical
leadership, review clinical service performance, coordinate referrals
and approve clinical policies within delegated authority.

**Cannot:** alter another clinician's signed note or release a
laboratory result unless professionally authorised and explicitly
assigned.

## 3.5 Director of Nursing Services

**Can see:** all nursing units, nurse staffing, roster coverage,
leave/absence summaries, ward census, nursing documentation completion,
medication administration exceptions, handover completion,
falls/pressure injury indicators and nursing incidents.

**Can do:** approve nursing rosters within authority, allocate nursing
supervisors, manage nursing assignments, review ward performance,
escalate unsafe staffing, approve nursing policies and review
competency/training status.

**Cannot:** modify a doctor's order, change a pharmacy stock transaction
or authorise a finance refund merely because the patient is under
nursing care.

## 3.6 Finance Director / Chief Accountant

**Can see:** revenue, expenses, receivables, payables, cash/bank
balances, budgets, cost centres, payroll summaries, claims status,
reconciliations, journals and audit exceptions.

**Can do:** oversee financial controls, approve transactions within
limits, review and post authorised journals, approve reconciliations,
manage chart-of-accounts configuration and produce statutory/management
reports.

**Segregation:** the person who creates a supplier or payment should not
be the sole approver and reconciler of that same transaction.

## 3.7 HR Director

**Can see:** workforce establishment, vacancies, headcount, contracts,
qualifications/licences, leave balances, attendance summaries, roster
coverage, training and performance-review completion.

**Can do:** manage employee lifecycle, approve HR actions within
authority, maintain job/position structures, process recruitment and
transfers, manage leave rules and send verified payroll inputs to
finance.

**Restricted:** clinical patient data is not part of ordinary HR access.

------------------------------------------------------------------------

# 4. Front desk, patient registration and patient-flow roles

## 4.1 Receptionist / Registration Clerk

**Purpose:** Establish or retrieve the correct patient identity and
start the service journey.

**Dashboard:** - Appointment arrivals. - Walk-in queue. - Patients
awaiting registration completion. - Possible duplicate records. -
Missing demographic/insurance fields. - Patients awaiting directions or
service routing.

**Can view:** - Demographic identity and contact details. - Medical
record number and identifiers. - Appointment information. - Basic visit
status. - Insurance/benefit details necessary for registration. - Alerts
that affect safe identification, where authorised.

**Can do:** - Search before creating a patient. - Register a new
patient. - Update permitted demographic fields. - Capture
next-of-kin/guardian details. - Capture consent and communication
preferences. - Record insurance/NHIS identifiers and attach evidence. -
Print patient ID card, queue ticket or encounter slip. - Open an OPD
encounter or arrival record. - Direct patient to triage, cashier or
service point. - Record arrival, cancellation or no-show. - Flag a
possible duplicate for medical-records review.

**Must not:** - Diagnose or prescribe. - Edit clinical notes. - Change
verified laboratory results. - Alter posted bills or payments. - Merge
patient records without authorised duplicate-resolution workflow.

**Important workflow:** Search by multiple identifiers before creating a
new record. A possible duplicate should be flagged, not silently merged.

## 4.2 Patient Records / Health Information Clerk

**Can see:** patient identity, encounter index, record completion
status, document metadata, authorised clinical documents and
record-location tracking.

**Can do:** retrieve/scan/index documents, reconcile paper files, track
file movement, code records under approved coding rules, flag incomplete
records, manage authorised release-of-information requests and prepare
approved statistics.

**Must not:** change clinical content or sign on behalf of clinicians.
Corrections to a clinical document must be returned to its author or
handled through an approved addendum process.

## 4.3 Triage Nurse

**Dashboard:** waiting patients, acuity/priority queue, vital-sign
tasks, reassessment due, escalation alerts and patients awaiting
clinician review.

**Can view:** patient identity, relevant allergies, alerts, prior
relevant observations, current encounter and triage history.

**Can do:** record presenting complaint, vital signs, pain score, triage
category, time of assessment, reassessment and escalation; route the
patient to the appropriate clinical queue; mark immediate clinical
escalation.

**Must not:** change the patient's identity, collect payment, prescribe
outside professional scope or downgrade a triage priority without
documented reason and audit.

**Safety:** emergency treatment must not be delayed for payment or
routine registration. The facility's approved emergency policy governs
later administrative completion.

## 4.4 Queue / Patient Flow Coordinator

**Can see:** waiting lists and operational status for authorised service
points.

**Can do:** call the next patient, redirect queues, record delays,
manage appointment slots and escalate bottlenecks.

**Cannot:** change clinical priority or bypass triage rules without
authorised clinical override.

------------------------------------------------------------------------

# 5. Clinical roles

## 5.1 Consultant / Specialist Doctor

**Dashboard:** own clinic, assigned inpatient list, new referrals,
results awaiting review, pending orders, patients requiring review and
follow-up tasks.

**Can view:** longitudinal patient history relevant to care, allergies,
medication list, observations, previous diagnoses, investigation
results, referrals and authorised documents.

**Can do:** - Assess and document clinical history/examination. - Enter
diagnosis and differential diagnosis. - Create treatment and care
plans. - Prescribe within professional scope. - Order laboratory,
imaging and procedures. - Refer to another specialty. - Request
admission or transfer. - Document consent discussions and clinical
decisions. - Review and acknowledge results. - Write discharge summaries
and follow-up plans. - Sign clinical notes and orders. - Create addenda
to signed notes with reason.

**Must not:** edit another clinician's signed note as if it were their
own, dispense medicines as a pharmacy transaction, alter cashier
receipts or change verified lab results.

## 5.2 Medical Officer / House Officer / Intern

Permissions depend on credential, training level, supervision and
facility policy.

**Can do:** document assessments, propose diagnoses, create draft orders
and prescriptions, request supervisor review, and perform authorised
clinical tasks.

**Approval controls:** configurable co-signature or countersignature for
specified orders, discharge decisions, controlled medications and
high-risk procedures. Do not assume all interns have identical
authority.

## 5.3 Ward Doctor / Attending Team

**Can see:** admitted patients under their care/team, ward census,
observations, medication chart, pending results, consult requests,
procedure schedule and discharge barriers.

**Can do:** daily review, progress notes, diagnosis updates, orders,
referrals, treatment plans, transfer/discharge decisions and handover to
another team.

**Must not:** assign nursing shifts or release medicines from pharmacy
stock unless separately authorised.

## 5.4 Nurse

**Dashboard:** assigned ward/area, assigned patients, due observations,
medication administration schedule, pending nursing tasks, new orders,
handover tasks and escalation alerts.

**Can view:** assigned patients' care-relevant record, allergies, active
orders, medication chart, observations, nursing care plan, relevant
diagnoses and escalation instructions.

**Can do:** - Record admission nursing assessment. - Record vital signs
and observations. - Maintain nursing notes and care plans. - Record
pain, fluid balance, intake/output and wound care. - Record medication
administration or omission with reason. - Record specimen collection
where trained/authorised. - Record patient education. - Record falls,
pressure injury and other incidents. - Complete transfer and discharge
nursing checklist. - Escalate deterioration. - Acknowledge handover.

**Must not:** create an independent prescription unless
legally/professionally authorised; change the prescriber's order; record
a dose as administered if it was not given; edit another nurse's signed
record.

## 5.5 Nursing Assistant / Healthcare Assistant

**Can see:** assigned patient tasks and only the minimum patient
information needed for the task.

**Can do:** record delegated basic care activities, hygiene, mobility
assistance, meal assistance, basic observations if trained and
authorised, and report concerns to a nurse.

**Must not:** independently assess/diagnose, prescribe, administer
medicines unless the facility's lawful scope explicitly allows it, or
sign professional nursing assessments.

## 5.6 Ward Clerk

**Can see:** ward census, admission/discharge/transfer status, bed
allocation status, patient administrative details, appointment/transport
arrangements and document completion status.

**Can do:** prepare ward lists, update non-clinical administrative
fields, print forms, coordinate records and communicate bed/transfer
requests.

**Must not:** read all clinical notes by default, change care plans,
administer medicines or authorise discharge.

## 5.7 Allied Health Professionals

Examples: physiotherapists, dietitians, occupational therapists, speech
therapists, social workers and psychologists.

**Can see:** patients referred to their service and relevant clinical
information.

**Can do:** assess, document discipline-specific findings, create
therapy plans, record sessions, recommend equipment/diet/support and
send reports to the referring team.

**Scope:** restrict each professional to their discipline and assigned
patients, with referral-based access where possible.

------------------------------------------------------------------------

# 6. Ward In-Charge / Ward Manager --- detailed specification

This role deserves a dedicated module and dashboard. The Ward In-Charge
is accountable for coordinating ward operations, not for personally
performing every task or overriding every professional decision.

## 6.1 Ward In-Charge dashboard

The landing page should show:

1.  **Ward snapshot:** ward name, date, current shift, beds total,
    occupied, available, reserved, cleaning and out-of-service.
2.  **Patient census:** patient name/identifier, bed, admission date,
    attending team, acuity/priority indicator and care status.
3.  **Admissions:** expected, newly arrived, awaiting bed, admission
    checklist incomplete.
4.  **Transfers:** incoming/outgoing, accepted/pending, transport/porter
    status.
5.  **Discharges:** planned today, clinically authorised,
    pharmacy/finance/admin steps pending, discharge documentation
    incomplete.
6.  **Staffing:** rostered, clocked in, absent, late, on break, overtime
    and uncovered positions.
7.  **Clinical task overview:** observations due/overdue, medication
    rounds due, pending nursing tasks, unacknowledged orders and
    escalation alerts.
8.  **Safety:** falls, pressure injury risk, infection/isolation alerts,
    patient complaints and incident reports.
9.  **Ward resources:** stock requests, linen, equipment faults,
    cleaning requests and environmental issues.
10. **Handover:** outgoing handover status, incoming acknowledgement and
    unresolved tasks.

Do not expose unnecessary sensitive details on a ward overview screen.
Use a minimum-information list and require opening the patient chart for
deeper clinical details.

## 6.2 What the Ward In-Charge can view

-   All patients currently admitted to their ward.
-   Patients awaiting admission into the ward.
-   Patients awaiting transfer out.
-   Bed and room status.
-   Current and upcoming ward rosters.
-   Staff attendance for the ward.
-   Leave/absence information relevant to safe staffing.
-   Nursing task completion.
-   Observation overdue indicators.
-   Medication administration exceptions.
-   Patient care-plan completion.
-   Discharge readiness and outstanding steps.
-   Ward stock and consumables.
-   Equipment and maintenance tickets.
-   Cleaning/linen status.
-   Ward incidents and complaints.
-   Ward-level operational and quality reports.

The Ward In-Charge should not automatically see every patient's full
record across the hospital or every HR disciplinary document.

## 6.3 What the Ward In-Charge can manage

### A. Ward configuration and operational status

-   View ward profile, capacity and bed categories.
-   Set ward operating status (open, restricted, temporarily closed) if
    authorised.
-   Request capacity changes.
-   Report unavailable rooms/beds.
-   Track ward cleaning and maintenance.
-   Request equipment and supplies.

### B. Bed management

-   View all ward beds on a visual bed board.
-   Allocate an available bed to an authorised admission.
-   Reserve a bed for an accepted incoming patient.
-   Initiate bed transfer within the ward.
-   Request transfer to another ward.
-   Mark a bed awaiting cleaning after discharge.
-   Confirm inspection/ready status if this responsibility is assigned.
-   Mark a bed out of service only with reason and appropriate approval.
-   View bed history and occupancy.

**Rules:** - One active patient assignment per bed at a time. - A bed
cannot be allocated if out of service or not ready. -
Isolation/sex/age/specialty constraints should be configurable. - A bed
reservation must expire or be released under defined rules. - A transfer
must preserve the patient's admission and clinical continuity.

### C. Admissions

-   View expected admissions.
-   Confirm physical arrival.
-   Assign a bed within approved rules.
-   Assign a responsible nursing team.
-   Complete ward admission checklist.
-   Record belongings and valuables under policy.
-   Confirm patient/guardian orientation.
-   Notify the responsible clinical team.
-   Escalate unavailable beds or unsafe admission conditions.

The Ward In-Charge must not independently create a medical indication
for admission or override a clinician's decision.

### D. Patient transfers

-   Initiate a transfer request.
-   Confirm receiving ward acceptance.
-   Check bed readiness.
-   Coordinate nurse-to-nurse handover.
-   Confirm patient departure and arrival.
-   Record transfer time, reason, responsible staff and equipment/escort
    requirements.
-   Track delayed or rejected transfers.

### E. Nursing workforce and duty rosters

-   View the ward's approved staffing establishment.
-   Create draft rosters for the ward.
-   Assign eligible staff to shifts.
-   Check professional category and competence.
-   Check leave, rest periods and overlapping shifts.
-   Check minimum staffing rules.
-   Request replacement for absence.
-   Submit rosters to the authorised approver.
-   Publish approved rosters.
-   Request shift swaps.
-   Record shift handover.
-   Review attendance exceptions.
-   Request overtime approval.

**Controls:** A Ward In-Charge should not approve their own overtime or
bypass a professional credential expiry restriction. Roster approval may
sit with the Nursing Supervisor or Director of Nursing depending on
policy.

### F. Daily nursing operations

-   Allocate patient assignments to nurses.
-   Rebalance workloads during the shift.
-   Monitor due/overdue observations.
-   Monitor nursing care-plan completion.
-   Check medication administration exceptions.
-   Review missed/omitted medication reasons.
-   Ensure high-risk patients have appropriate monitoring.
-   Escalate deterioration and unsafe workload.
-   Ensure documentation is completed before shift closure.

The In-Charge may review completion status but must not falsify or
retrospectively sign another nurse's care.

### G. Medication coordination

-   View ward medication rounds and pending administrations.
-   See medication supply requests and shortages.
-   Request patient-specific medicines from pharmacy.
-   Request approved ward stock replenishment.
-   Track medicines returned to pharmacy.
-   Escalate omitted or unavailable medication.
-   Review medication incident reports.

The Ward In-Charge should not alter prescriptions or make pharmacy
dispensing decisions unless separately credentialed and assigned as a
pharmacist.

### H. Discharge coordination

-   View patients marked as potential discharge.
-   Track clinician discharge authorisation.
-   Track discharge summary completion.
-   Track medication reconciliation and take-home prescriptions.
-   Track patient education and follow-up instructions.
-   Coordinate patient transport and belongings.
-   Confirm ward discharge checklist.
-   Trigger bed cleaning workflow.

**Important:** A nurse may coordinate discharge but cannot independently
authorise medical discharge unless legally/professionally authorised
under a specific protocol.

### I. Incidents, complaints and safety

-   Record or review falls, medication errors, pressure injuries,
    patient deterioration and other incidents.
-   Assign immediate containment actions.
-   Notify relevant clinical/safety officers.
-   Track incident investigation status.
-   Record corrective actions.
-   Escalate serious events.
-   Review ward safety checklist.

Do not allow the In-Charge to erase an incident or close a serious
investigation without the required independent review.

### J. Ward stock and equipment

-   Request consumables and linen.
-   Review par levels and shortages.
-   Record stock received.
-   Request equipment repair.
-   Confirm equipment availability.
-   Track cleaning and maintenance.
-   Record equipment handover between shifts.

### K. Reports

-   Daily ward census.
-   Admission/discharge/transfer report.
-   Bed occupancy and turnaround.
-   Staffing and shift coverage.
-   Nursing task completion.
-   Observation compliance.
-   Medication omission/exception report.
-   Falls/pressure injury/incident report.
-   Ward stock consumption.
-   Equipment downtime.
-   Discharge delay reasons.

## 6.4 What the Ward In-Charge must not do by default

-   Prescribe or change a doctor's prescription.
-   Validate laboratory results.
-   Dispense from the pharmacy.
-   Post or reverse patient payments.
-   Change accounting journals.
-   View unrelated HR disciplinary files.
-   Delete signed clinical records.
-   Allocate staff to another ward without authority.
-   Approve their own leave, overtime or roster exceptions.
-   Close a serious safety incident without required review.

## 6.5 Ward shift opening checklist

At shift start, the system should prompt the In-Charge or designated
nurse to:

-   Review previous handover.
-   Confirm incoming staff attendance.
-   Check patient census and acuity.
-   Review critical patients and escalation plans.
-   Review medication rounds and pending doses.
-   Review outstanding laboratory/imaging results.
-   Check emergency equipment and crash trolley according to policy.
-   Check oxygen, suction and essential utilities.
-   Review isolation precautions.
-   Confirm staffing and patient assignments.
-   Record unresolved maintenance/stock issues.

## 6.6 Ward shift closing checklist

-   Confirm handover notes completed.
-   Confirm incoming team acknowledged handover.
-   Identify uncompleted clinical tasks and assign owners.
-   Review medication omissions and incidents.
-   Confirm transfers and discharges are accurately recorded.
-   Confirm controlled ward stock reconciliation where applicable.
-   Record equipment faults.
-   Confirm patient observations and required documentation.
-   Escalate unresolved safety issues.

------------------------------------------------------------------------

# 7. Pharmacy department --- detailed specification

Pharmacy is a clinical and supply-chain service. It must not be
implemented as a simple medicine shop or inventory table.

The pharmacy module should distinguish: - Prescription/order. - Clinical
validation. - Stock reservation. - Billing/financial clearance where
applicable. - Dispensing. - Patient counselling. - Administration by
nursing/clinical staff. - Returns, wastage and stock reconciliation.

## 7.1 Pharmacy organisational structure

Possible structure:

-   Head of Pharmacy Services / Chief Pharmacist.
-   Deputy Chief Pharmacist.
-   Outpatient Pharmacy Manager.
-   Inpatient Pharmacy Manager.
-   Emergency Pharmacy Lead.
-   Theatre Pharmacy Lead.
-   Pharmacy Stores/Inventory Manager.
-   Clinical Pharmacy / Medication Safety Lead.
-   Pharmacists.
-   Pharmacy Technicians.
-   Dispensing Technicians.
-   Pharmacy Assistants.
-   Storekeepers and inventory officers.

A smaller hospital may combine several of these responsibilities.

## 7.2 Pharmacy service points

### A. Outpatient Pharmacy

Dispenses prescriptions for patients who are not admitted.

**Dashboard:** waiting prescriptions, prescriptions awaiting validation,
payment-cleared prescriptions, items being prepared, items ready for
collection, stock shortages, rejected prescriptions and uncollected
medicines.

**Can do:** - Retrieve electronic prescriptions. - Verify patient
identity. - Review prescription completeness. - Check allergies, dose,
route, frequency, duration and duplication. - Check
interactions/contraindications where decision support is available. -
Clarify ambiguous orders with prescriber. - Select appropriate batch
using FEFO where clinically and operationally suitable. - Record
quantities dispensed. - Record partial supply and outstanding balance. -
Print or send patient instructions. - Counsel patient and record
counselling where required. - Record collection/hand-over. - Process
permitted returns and corrections.

### B. Inpatient Pharmacy

Supplies medicines to admitted patients and wards.

**Features:** - Patient-specific medication orders. - Unit-dose or
patient-specific supply where supported. - Scheduled ward
replenishment. - Emergency/STAT medication workflow. - Discharge
medication supply. - Medication reconciliation support. - Ward stock
replenishment. - Returns from wards. - Patient transfer medication
reconciliation.

**Important:** A ward stock issue is not the same as a patient-specific
dispense. Track both separately.

### C. Emergency Pharmacy

Supports urgent medicines and emergency kits.

Features: - STAT prescription queue. - Emergency stock locations. -
Emergency kit contents and expiry. - Restocking after use. - Controlled
access. - Emergency issue reason and authorising clinician. - Post-event
reconciliation.

Emergency treatment should not be delayed by routine billing steps. The
facility's emergency medication policy must define how financial and
stock records are completed afterward.

### D. Theatre Pharmacy

Supports surgery and anaesthesia.

Features: - Theatre case medication list. - Procedure-specific kits. -
Anaesthesia-related medicines. - Sterile/non-sterile product handling
where applicable. - Batch traceability. - Issue to theatre. - Return of
unopened items. - Wastage recording. - Controlled medicine
reconciliation. - Case-level consumption and costing.

### E. Pharmacy Main Store

Receives, stores and distributes pharmaceutical products.

Features: - Purchase order receipt. - Supplier and invoice reference. -
Batch/lot number. - Expiry date. - Manufacturer. - Storage conditions. -
Quantity and unit of measure. - Quarantine status. - Recall status. -
FEFO picking. - Stock transfer. - Reorder levels. - Cycle counting. -
Stock adjustment with approval. - Expiry and near-expiry alerts.

## 7.3 Pharmacy staff roles and permissions

### Chief Pharmacist

**Can see:** all pharmacy outlets, stock, prescriptions, dispensing,
controlled stock registers, expiry, procurement requests, staff
coverage, medication incidents and performance.

**Can do:** configure pharmacy operations, approve formulary changes,
approve selected stock adjustments/write-offs, oversee controlled
medicines, review medication safety, manage pharmacy staff and approve
pharmacy policies.

### Pharmacy Manager / Superintendent

**Can see:** assigned outlet, prescription queue, stock, staff,
dispensing performance and unresolved exceptions.

**Can do:** allocate staff, manage daily workload, approve routine
pharmacy transactions within limits, review stock, supervise dispensing
and escalate clinical concerns.

### Clinical Pharmacist

**Can see:** medication history and clinical information needed for
medication review, assigned patient list, allergies, diagnoses,
renal/hepatic indicators if recorded, current orders and relevant
results.

**Can do:** perform medication reconciliation, identify
interactions/duplication/dosing concerns, document interventions,
recommend changes to prescriber, review high-risk medicines and counsel
patients.

**Cannot:** silently alter the prescriber's order. Recommendations and
authorised order changes must be attributable.

### Dispensing Pharmacist

**Can see:** prescription, relevant patient safety information, stock
availability, batch/expiry and payment/coverage status where applicable.

**Can do:** clinically validate, clarify, approve for dispensing, select
product/batch, dispense, partially dispense, record substitution where
permitted, counsel and document the outcome.

**Cannot:** collect cash and reconcile their own till unless separately
authorised with controls; change a posted invoice; dispense against a
cancelled or invalid order.

### Pharmacy Technician / Dispensing Technician

Scope depends on local law and facility policy.

**Can see:** dispensing work queue, validated prescriptions, product and
stock details needed for assigned work.

**Can do:** prepare/label/assemble authorised items, perform stock
picking, record preparation and pass work for pharmacist verification
where required.

**Restrictions:** final clinical validation and professional sign-off
must remain with an appropriately authorised pharmacist when required.

### Pharmacy Storekeeper

**Can see:** assigned store, stock balances, batch/expiry, purchase
receipts, transfer requests and approved requisitions.

**Can do:** receive and inspect stock, record batch details, store
items, issue approved stock, transfer stock, perform counts and report
discrepancies.

**Cannot:** approve their own stock adjustments or create fictitious
supplier receipts.

### Pharmacy Cashier (if cashiering is physically located at pharmacy)

Prefer a separate cashier role. The cashier can see the amount due,
invoice and payment status, but not the full clinical record or modify
prescription content.

## 7.4 End-to-end outpatient pharmacy workflow

1.  Clinician creates and signs prescription.
2.  Prescription enters pharmacy queue.
3.  Pharmacist verifies patient identity and prescription.
4.  Pharmacist checks allergy, dosage, route, duration, interactions and
    duplication.
5.  If clarification is needed, prescription is placed on hold and
    prescriber is contacted.
6.  System checks formulary and stock.
7.  Pharmacy creates a draft dispense/issue record and a charge item.
8.  Financial clearance is checked according to facility policy.
9.  Cashier/payment service records payment or authorised coverage.
10. Pharmacy picks correct medicine and batch.
11. Pharmacist performs final verification.
12. Dispensing is posted.
13. Patient receives medicine and instructions.
14. Collection is acknowledged.
15. Prescription status becomes fully or partially dispensed.
16. Inventory ledger and billing records update.

**Do not make payment status a universal clinical gate.** Emergency and
other approved care pathways may dispense/issue under an authorised
exception. Insurance, credit, exempt and emergency workflows must be
configurable.

## 7.5 Pharmacy prescription states

Suggested state machine:

`Draft → Signed → Sent to Pharmacy → Received → Clinical Review → On Hold / Approved → Awaiting Financial Clearance (if applicable) → Preparing → Final Check → Partially Dispensed / Dispensed → Collected → Closed`

Other states: rejected, cancelled, expired, returned, discontinued.

Every transition should record user, timestamp and reason. A
prescription can have multiple dispense events if partial supply is
allowed.

## 7.6 Pharmacy stock model

Track at minimum:

-   Product/medicine master.
-   Generic name and brand.
-   Strength and dosage form.
-   Route.
-   Pack size and dispensing unit.
-   Formulary status.
-   Storage condition.
-   Supplier.
-   Batch/lot.
-   Expiry.
-   Manufacturer.
-   Purchase cost and approved selling price.
-   Reorder threshold.
-   Stock location/bin.
-   Quarantine/recall state.
-   Movement ledger.
-   Stock count.
-   Adjustment reason and approval.

Use **FEFO (first-expiry, first-out)** for appropriate products, not
simply FIFO. FEFO should be overridden only through a recorded reason.

## 7.7 Pharmacy advanced safety features

-   Allergy and interaction alerts.
-   Duplicate therapy alerts.
-   Dose-range and age/weight checks where reliable data exists.
-   Renal/hepatic dose review support where clinically validated.
-   High-alert medicine warnings.
-   Look-alike/sound-alike medicine warnings.
-   Tall-man lettering where configured.
-   Barcode verification of patient, product and batch.
-   Recall management.
-   Cold-chain temperature logs.
-   Controlled medicine registers and dual sign-off where policy
    requires.
-   Pharmacovigilance/adverse drug reaction reporting.
-   Medication error and near-miss reporting.
-   Medication reconciliation at admission, transfer and discharge.
-   Antimicrobial stewardship review.
-   Uncollected prescription monitoring.
-   Expiry and wastage reports.

Clinical decision support must be validated and maintained by qualified
professionals. Alerts should be prioritised to avoid alert fatigue.

------------------------------------------------------------------------

# 8. Where and how patients pay

A hospital should have a **central patient billing and cashiering
service**, even if cashiers are physically located at several points.

Possible payment points: - Main cashier/revenue office. - OPD cashier. -
Laboratory cashier, if the hospital uses a local collection point. -
Radiology cashier. - Pharmacy cashier. - Admission/inpatient cashier. -
Online/mobile payment portal. - Insurance/NHIS claims desk (not a cash
collection point in the same sense).

The system must use one central billing ledger so a patient does not
receive unrelated bills that cannot be reconciled.

## 8.1 Recommended payment journey

### OPD example

1.  Patient registers at reception.
2.  Triage/consultation is performed according to the facility workflow.
3.  A service order or charge is generated.
4.  The patient is directed to a cashier/payment channel if payment is
    required before the service under policy.
5.  Cashier searches the patient/encounter or scans a bill reference.
6.  Cashier confirms bill items and amount.
7.  Patient pays by cash, card, mobile money or approved channel.
8.  System records payment and issues a receipt.
9.  Payment is allocated to the invoice.
10. The service point sees a confirmed financial clearance or approved
    exception.
11. Service is delivered and recorded.
12. Additional services create further charges.

### Laboratory example

1.  Doctor orders tests.
2.  Lab order is received.
3.  System calculates charge from the approved tariff/coverage rules.
4.  Patient is directed to the designated cashier or online payment.
5.  Payment/coverage is confirmed, or an authorised exception is
    recorded.
6.  Lab accepts the order and collects/receives specimen.
7.  Sample is processed.
8.  Verified result is released to the clinical record.
9.  Any extra test or referral is handled through an additional
    authorised charge workflow.

### Pharmacy example

1.  Prescription is signed.
2.  Pharmacy validates it and confirms available quantity.
3.  Draft bill is generated.
4.  Patient pays at pharmacy cashier or central cashier/online channel.
5.  Confirmed payment or approved exemption/credit/insurance
    authorisation appears in pharmacy.
6.  Pharmacy dispenses.
7.  Receipt and dispensing label/instructions are provided.

### Inpatient example

Inpatient billing is usually a running account during admission.

1.  Admission opens an inpatient account/financial episode.
2.  Bed charges accrue according to policy.
3.  Medicines, tests, procedures and other billable services are added.
4.  Payments/deposits may be made during the stay.
5.  Insurance/NHIS coverage and exclusions are tracked.
6.  At discharge, final charges are reviewed.
7.  The account is settled, covered, placed on approved credit or
    handled under an authorised exception.
8.  Discharge clinical authorisation remains a clinical decision;
    financial clearance is a separate workflow.
9.  Bed cleaning/turnover begins after physical discharge.

## 8.2 Cashier role

**Dashboard:** - Bills awaiting payment. - Partially paid invoices. -
Payment attempts pending confirmation. - Cash drawer opening balance. -
Current cashier session. - Receipts issued. - Refund requests awaiting
approval. - Reconciliation exceptions.

**Can see:** - Patient identifier and name needed to identify the
bill. - Invoice number, items, amount, discounts/coverage and
outstanding balance. - Payment methods. - Their own cashier session and
permitted outlet totals.

**Can do:** - Search/scan invoice. - Accept authorised payment
methods. - Record cash received and change. - Initiate payment
gateway/mobile money transaction. - Confirm only verified payment status
from the payment provider. - Allocate payment to invoice. -
Issue/reprint receipt with audit trail. - Record approved deposits. -
Close cashier session and submit reconciliation. - Escalate
failed/uncertain transactions.

**Cannot:** - Change clinical service price ad hoc. - Delete a
receipt. - Mark an unconfirmed mobile-money transaction as paid. -
Approve their own refund. - Post general-ledger journals unless
separately assigned. - View unrelated clinical notes.

## 8.3 Cashier outlets and cashier sessions

Each physical payment point should have: - Outlet ID. - Cashier user. -
Till/drawer or terminal. - Opening float. - Payment methods enabled. -
Start/end time. - Receipt sequence. - Transactions. - Cash counted. -
Expected cash. - Variance. - Supervisor review.

At close: 1. System totals cash, card, mobile money and other methods.
2. Cashier counts physical cash. 3. Cashier submits session. 4.
Supervisor reviews variances. 5. Finance reconciles
bank/payment-provider settlements. 6. Differences are investigated and
documented.

## 8.4 Payment methods

Configure by hospital policy: - Cash. - Bank card/POS. - Mobile money. -
Bank transfer. - Online payment gateway. - Insurance/NHIS coverage. -
Approved institutional credit. - Exemption/waiver. - Deposit/prepayment.

A payment gateway callback must be verified server-side. Do not trust a
browser redirect or a cashier screenshot as proof of a successful
transaction.

## 8.5 Discounts, waivers and credit

-   Define who can request, recommend and approve each type.
-   Use percentage/amount limits.
-   Require a reason and supporting evidence where appropriate.
-   Prevent self-approval.
-   Record the original amount, approved adjustment and approver.
-   Route exceptional cases to social welfare or management where
    relevant.
-   Keep a full audit trail.

## 8.6 Refunds and reversals

Never delete the original payment. Create a refund/reversal transaction
linked to it.

Workflow: - Request raised with reason. - Supporting documents
attached. - Independent approval. - Payment method and original
transaction verified. - Refund processed through original or permitted
channel. - Receipt/credit note issued. - Finance ledger updated. -
Reconciliation completed.

## 8.7 Billing versus accounting

Billing records what the patient or payer owes. Accounting records the
hospital's financial position.

A posted payment should create the appropriate accounting entries
through a controlled posting process. Do not let a cashier manually
write arbitrary debit/credit journal lines.

Recommended finance functions: - Chart of accounts. - General ledger. -
Accounts receivable. - Accounts payable. - Cash and bank. - Revenue by
service/department. - Insurance/NHIS claims receivable. - Supplier
liabilities. - Payroll liabilities. - Fixed assets. - Budget and cost
centres. - Bank and payment-provider reconciliation. - Period close and
financial statements.

------------------------------------------------------------------------

# 9. Laboratory Information Management System (LIMS)

The laboratory needs a proper LIMS workflow, not just a screen where
staff type results.

## 9.1 Laboratory roles

### Head of Laboratory / Laboratory Director

-   Oversees laboratory services, quality, staffing, test menu,
    equipment and performance.
-   Reviews quality indicators, turnaround times, critical incidents and
    external referrals.
-   Approves laboratory policies and authorised result-release rules.

### Laboratory Manager / Section Lead

-   Manages daily workload and staff.
-   Assigns samples and benches.
-   Monitors pending tests, rejected specimens, QC status and equipment.
-   Reviews operational exceptions.
-   Escalates critical delays.

### Laboratory Reception / Specimen Receptionist

-   Receives orders and specimens.
-   Verifies identifiers and labels.
-   Records collection/receipt times.
-   Checks container, volume, condition and request details.
-   Accepts or rejects specimens using documented criteria.
-   Records rejection reason and redraw request.

### Phlebotomist / Specimen Collector

-   Views collection tasks.
-   Confirms patient identity using approved identifiers.
-   Collects specimen.
-   Records collector, time, site and collection details.
-   Labels specimen at the point of collection.
-   Records failed collection or recollection.

### Medical Laboratory Scientist / Technologist

-   Views assigned worklist and specimen details.
-   Performs tests within competency.
-   Records manual results or imports analyser results.
-   Reviews flags and quality controls.
-   Requests repeat/dilution/confirmatory test when needed.
-   Saves results as preliminary pending authorised validation.

### Laboratory Validator / Senior Scientist

-   Reviews completeness, QC status, reference ranges, flags and
    plausibility.
-   Accepts, rejects or returns results.
-   Releases authorised results.
-   Documents corrected/amended results with reason.

### Laboratory Quality Officer

-   Manages SOPs, QC, proficiency testing, nonconformities,
    corrective/preventive actions, audits, staff competency and
    equipment calibration evidence.

### LIMS Administrator

-   Configures test catalogue, panels, specimen types, workflows,
    instruments, result fields and user access.
-   Cannot clinically validate results solely by virtue of being a
    technical administrator.

## 9.2 LIMS workflow

`Order → Collection → Accession/Receipt → Acceptance or Rejection → Barcode/Accession Number → Worklist → Processing → Result Entry/Instrument Import → Technical Review → Authorised Validation → Release → Clinician Acknowledgement → Archive`

## 9.3 LIMS functions

-   Test catalogue and panels.
-   Specimen catalogue and container rules.
-   Barcode labels.
-   Collection tracking.
-   Accession numbers.
-   Sample location and movement.
-   Aliquot/parent-child sample tracking.
-   Rejection and recollection.
-   Batch/worksheet management.
-   Instrument interface.
-   Result entry and calculated results.
-   Reference ranges by age/sex/method where appropriate.
-   Critical limits and alerts.
-   Result validation.
-   Corrected/amended results.
-   External reference laboratory referral.
-   QC materials and control results.
-   Levey-Jennings charts and Westgard rules where appropriate.
-   Equipment calibration and maintenance.
-   Reagent and consumable inventory.
-   SOP/document control.
-   Staff competency.
-   Nonconformity and corrective action.
-   Turnaround time monitoring.
-   Sample retention and disposal.
-   Audit trails.

## 9.4 Sample traceability

At any time the system should answer: - Who ordered the test? - Who
collected the sample? - When and where was it collected? - Who received
it? - Was it accepted or rejected? - What container and specimen type
were used? - Where is the sample now? - Was it aliquoted? - Which
instrument/method processed it? - Which staff member entered and
validated the result? - Was QC acceptable? - Was it referred
elsewhere? - When was the result released? - Was it amended? - When and
how was the sample disposed of or archived?

## 9.5 LIMS safety rules

-   Never release patient results when required QC is failed or
    unresolved.
-   Flag critical results and require acknowledgement/escalation
    according to policy.
-   Do not overwrite a released result; create a corrected result with
    reason and traceability.
-   Use two identifiers for patient/specimen matching.
-   Prevent specimen label reuse.
-   Preserve analyser source and import metadata.
-   Distinguish preliminary, verified and final results.
-   Make reference ranges method- and population-aware.
-   Record rejected samples and reasons rather than silently deleting
    them.

------------------------------------------------------------------------

# 10. Radiology and imaging roles

## Radiology receptionist

-   Register imaging arrival.
-   Check request completeness and appointment.
-   Track waiting list and patient preparation instructions.

## Radiographer

-   View authorised imaging orders.
-   Confirm patient identity and procedure.
-   Record protocol, operator, equipment and acquisition details.
-   Mark study completed.
-   Upload/send images to PACS.
-   Record technical limitations or repeat reason.

## Radiologist

-   View assigned studies and relevant clinical indication.
-   Review images.
-   Produce and sign report.
-   Mark urgent/critical findings.
-   Communicate urgent findings and record acknowledgement.

## Radiology manager

-   Manage modality schedules, staff, equipment availability, reporting
    backlog, contrast/consumables and turnaround times.

**Integrations:** DICOM modalities, PACS, RIS, EMR, billing and referral
workflow. The image archive should not be replaced by large image blobs
in ordinary patient tables.

------------------------------------------------------------------------

# 11. HR, staff scheduling, attendance and payroll

## 11.1 HR Officer

**Can see:** employee profiles, contracts, job history, qualifications,
leave, training, attendance exceptions and vacancies according to HR
scope.

**Can do:** onboard employees, maintain records, process
transfers/promotions, manage leave workflows, verify licences, track
expiry, record training and prepare payroll inputs.

**Cannot:** edit clinical patient records or change a staff member's
clock event without an audited correction process.

## 11.2 Department Head

**Can see:** employees assigned to their department, approved roster,
attendance summaries, leave requests, training/credential status and
departmental staffing gaps.

**Can do:** recommend recruitment, approve leave at their level, request
transfers, review departmental performance, create duty requirements and
approve rosters where delegated.

## 11.3 Shift Supervisor

**Can see:** current shift team, attendance, assignment list, handover
and outstanding work.

**Can do:** confirm team attendance, allocate tasks, record operational
handover, report shortages and request cover.

## 11.4 Employee self-service

Employees should be able to: - View personal profile and employment
information. - View published roster. - Request leave. - Request shift
swap. - Submit attendance correction. - View payslips if enabled. -
Update permitted contact details. - Upload renewed
credentials/certificates. - Complete training. - Acknowledge policies
and handovers. - Report safety/maintenance concerns.

They should not be able to approve their own requests.

## 11.5 Shift engine requirements

-   Configurable shift templates per unit.
-   Cross-midnight shifts.
-   Rotating patterns.
-   Split shifts where used.
-   On-call and standby.
-   Breaks.
-   Public holiday rules.
-   Overtime.
-   Rest-period checks.
-   Credential/skill matching.
-   Minimum staffing and skill mix.
-   Leave and absence conflict checks.
-   Shift swaps with approval.
-   Temporary cover.
-   Roster publication and versioning.
-   Attendance integration.
-   Payroll export.

Never hardcode 06:00--14:00 etc. The hospital configures times,
timezone, grace periods, overtime and policy.

------------------------------------------------------------------------

# 12. Procurement, stores and inventory roles

## Department Requisitioner

-   Views own unit's stock catalogue and balances.
-   Creates a requisition.
-   States quantity, need-by date, purpose and cost centre.
-   Tracks approval and fulfilment.
-   Confirms receipt where appropriate.

## Department Head Approver

-   Reviews need, budget and available stock.
-   Approves/rejects with reason.
-   Cannot approve beyond delegated value/authority.

## Procurement Officer

-   Reviews approved requisitions.
-   Requests quotations/tenders according to policy.
-   Evaluates suppliers.
-   Creates purchase orders.
-   Tracks delivery and supplier performance.
-   Maintains procurement documents.

## Receiving Officer

-   Checks goods against purchase order and delivery note.
-   Records quantities, batch/serial, expiry and condition.
-   Records short/over/damaged delivery.
-   Sends discrepancy for resolution.
-   Does not approve supplier invoice payment.

## Storekeeper

-   Manages assigned store.
-   Receives approved goods.
-   Issues stock against authorised requests.
-   Transfers stock between locations.
-   Performs cycle counts.
-   Reports expiry, damage and discrepancy.

## Inventory Controller

-   Reviews stock accuracy, reorder points, consumption, expiry and
    variances.
-   Approves or recommends adjustments within delegated authority.

## Accounts Payable Officer

-   Matches purchase order, goods receipt and supplier invoice.
-   Records liability.
-   Prepares payment batch.
-   Routes for approval.

**Core controls:** requisition → approval → purchase order → goods
receipt → invoice matching → payment approval. Separate duties wherever
possible.

------------------------------------------------------------------------

# 13. Facilities, biomedical engineering and support roles

## Facilities Manager

-   Sees buildings, rooms, utility status, open work orders, service
    contracts and maintenance schedule.
-   Assigns technicians and contractors.
-   Prioritises critical failures.
-   Approves work completion and planned shutdowns.

## Maintenance Technician

-   Sees assigned work orders, location, asset, safety notes and
    required parts.
-   Records diagnosis, work performed, parts used, downtime and
    completion.
-   Escalates unsafe conditions.
-   Cannot close another technician's work without authority.

## Biomedical Engineer

-   Manages medical equipment register, preventive maintenance,
    calibration, repair, safety testing and equipment history.
-   Can mark equipment unavailable pending inspection.
-   Records certification and return-to-service approval.

## Housekeeping Supervisor

-   Sees room/bed cleaning queue, priority, infection-control category
    and assigned cleaners.
-   Assigns tasks and inspects completion.
-   Marks a bed/room ready only after required checks.

## Cleaner / Environmental Services Worker

-   Sees assigned cleaning tasks and safe handling instructions.
-   Records start/completion and issue.
-   Does not see full clinical record.

## Security Officer

-   Manages visitor/access events, incident reports and assigned patrol
    tasks.
-   Sees minimum information needed for access control.
-   Does not access clinical records.

## Porter / Patient Transporter

-   Sees authorised transport requests, pickup/drop-off location,
    mobility/equipment needs and priority.
-   Records acceptance, pickup and arrival.
-   Receives minimum necessary patient details.

## Ambulance Coordinator / Driver

-   Manages vehicle availability, dispatch, crew, destination, mileage,
    fuel and vehicle checks.
-   Clinical observations are entered only by appropriately authorised
    clinical crew.

------------------------------------------------------------------------

# 14. Quality, infection prevention, patient relations and other roles

## Quality Assurance Officer

-   Reviews incidents, complaints, audit findings, indicators, policies
    and corrective actions.
-   Assigns investigation owners.
-   Tracks deadlines and evidence.
-   Produces quality dashboards.
-   Does not rewrite the original clinical record.

## Infection Prevention and Control Officer

-   Monitors isolation flags, infection surveillance, outbreaks,
    cleaning compliance, exposure incidents and relevant ward
    indicators.
-   Uses minimum necessary patient details.
-   Records investigations and interventions.

## Patient Relations / Complaints Officer

-   Logs complaint, channel, category, priority and consent.
-   Routes to responsible department.
-   Tracks response deadline and resolution.
-   Protects complainant confidentiality.
-   Does not edit clinical records or promise a clinical outcome.

## Social Welfare Officer

-   Views authorised social assessment and financial assistance
    requests.
-   Records eligibility evidence and recommendations.
-   Routes waiver/assistance requests to authorised approver.
-   Does not directly alter invoices or approve their own
    recommendations.

## Mortuary Officer

-   Manages authorised deceased-person intake, identity verification,
    location, custody, release documentation and authorised contacts.
-   Restricts access to sensitive details.
-   Requires documented authorisation for release.

## Internal Auditor

-   Read-only access to approved financial/operational evidence and
    audit trails.
-   Can request supporting documents and record findings.
-   Cannot initiate or alter the transactions being audited.

## ICT/System Administrator

-   Manages accounts, infrastructure, configuration, integrations,
    backups and system monitoring.
-   Does not automatically gain permission to read clinical content.
-   All privileged access must be logged; emergency technical access
    should be controlled and reviewed.

------------------------------------------------------------------------

# 15. End-to-end patient payment and service workflows

## 15.1 Recommended service/payment architecture

Use one central billing service with multiple cashier outlets. Clinical
departments create chargeable service events; the billing engine applies
tariffs, payer rules, coverage, exemptions and approval rules; payment
services record actual funds; finance posts accounting entries.

**Do not let every department maintain its own independent patient
balance.**

## 15.2 Patient account structure

A patient may have: - A patient identity. - Multiple encounters. - One
or more admissions. - One or more payer/insurance coverages. - Multiple
invoices. - Deposits/prepayments. - Multiple payments. - Credit
notes/refunds. - Outstanding balances.

The patient account is a view over these linked records, not one mutable
`balance` field.

## 15.3 Charge generation

Charge events may originate from: - Consultation. - Procedure. -
Laboratory test. - Imaging. - Medicine dispensed. - Bed/accommodation. -
Theatre. - Medical supplies. - Ambulance. - Other approved services.

Each charge should include source department, source order/service,
patient, encounter/admission, tariff code, quantity, unit price, payer
allocation, tax/discount/waiver treatment and status.

## 15.4 Financial clearance states

Suggested states: - Not billable. - Draft charge. - Awaiting review. -
Invoice issued. - Awaiting payment. - Partially paid. - Paid. -
Covered/authorised by payer. - Approved credit. - Exempt/waived. -
Disputed. - Reversed/credited. - Written off under approval.

A service should know whether financial clearance is required, but
clinical emergency overrides must be supported and audited.

## 15.5 NHIS and insurance desk

Features: - Member/policy verification. - Eligibility and validity
dates. - Benefit/package configuration. - Tariff mapping. -
Covered/non-covered item logic. - Referral/pre-authorisation where
applicable. - Claim batch preparation. - Claim submission tracking. -
Rejection and resubmission. - Remittance advice. - Reconciliation. -
Patient co-payment. - Claim ageing and outstanding receivable.

Do not assume that an insurance card alone guarantees coverage. Capture
verification source, date, response and applicable benefit rules.
Confirm current NHIA technical and operational requirements with NHIA
and the hospital's claims team before implementation.

------------------------------------------------------------------------

# 16. Department-to-department notifications and work queues

Use event-driven workflows. A department should receive a task when an
event creates work for it.

Examples:

  Event                                    Recipient/task
  ---------------------------------------- -----------------------------------
  Patient registered and triage required   Triage queue
  Doctor signs lab order                   Lab worklist
  Specimen rejected                        Ordering unit and collector task
  Critical result validated                Responsible clinician escalation
  Prescription signed                      Pharmacy queue
  Prescription ready for collection        Patient/collection queue
  Patient admitted                         Ward admission queue
  Transfer requested                       Receiving ward acceptance queue
  Discharge planned                        Ward discharge coordination queue
  Bed needs cleaning                       Housekeeping queue
  Equipment breakdown reported             Biomedical/facilities work queue
  Stock below reorder level                Store/procurement queue
  Leave request submitted                  Supervisor/HR approval queue
  Roster published                         Assigned employees notified
  Supplier invoice matched                 AP payment approval queue

Notifications are not the source of truth. The underlying
task/order/status is. A missed notification must not lose the work item.

------------------------------------------------------------------------

# 17. Master data and configuration

Hospital administrators should configure these without developer
intervention:

-   Hospital identity, branches and sites.
-   Buildings, floors, rooms, beds and locations.
-   Divisions, departments, units and wards.
-   Positions and reporting relationships.
-   Staff categories and professional credentials.
-   Roles, permissions and scopes.
-   Encounter types and service points.
-   Appointment types and queues.
-   Clinical forms and templates.
-   Diagnoses and procedure terminology.
-   Medicine catalogue and formulary.
-   Laboratory tests, panels and specimen rules.
-   Imaging modalities and procedures.
-   Service catalogue and tariffs.
-   Payer/insurance rules.
-   Payment methods and cashier outlets.
-   Shift templates and staffing rules.
-   Leave types and approval chains.
-   Stock locations and reorder rules.
-   Supplier categories.
-   Asset categories and maintenance plans.
-   Incident categories and escalation rules.
-   Document templates and retention rules.
-   Notification templates and channels.

Master-data changes should be versioned and effective-dated. A price
change must not rewrite historical invoices.

------------------------------------------------------------------------

# 18. Reporting and dashboards by role

  -----------------------------------------------------------------------
  Role                                Essential reports
  ----------------------------------- -----------------------------------
  Medical Director                    Hospital activity, bed occupancy,
                                      outcomes, quality, finance summary,
                                      risk

  Hospital Administrator              Service availability, queues,
                                      staffing gaps, facility incidents

  Department Head                     Department volume, backlog,
                                      turnaround, staff, incidents

  Ward In-Charge                      Census, beds, admissions,
                                      discharges, staffing, tasks,
                                      incidents

  Nurse                               Assigned patients, observations
                                      due, medication schedule, care
                                      tasks

  Pharmacy Manager                    Prescription queue, dispensing,
                                      stock, expiry, shortages,
                                      interventions

  Pharmacist                          Work queue, clinical checks,
                                      pending clarification, partial
                                      supply

  Lab Manager                         Workload, TAT, sample rejection,
                                      QC, instrument uptime

  Lab Scientist                       Assigned samples, worksheets,
                                      pending results, QC status

  Cashier                             Till totals, receipts, payment
                                      methods, variances

  Accountant                          Ledger, AR/AP, cash/bank, budgets,
                                      claims, reconciliation

  HR                                  Headcount, contracts, leave,
                                      attendance, vacancies, licence
                                      expiry

  Procurement                         Requisitions, POs, supplier
                                      performance, delivery delays

  Storekeeper                         Stock balances, movements, expiry,
                                      counts, reorder

  Facilities                          Work orders, downtime, preventive
                                      maintenance, asset status

  Quality Officer                     Incidents, complaints, CAPA, audit
                                      findings, indicators

  Internal Auditor                    Exceptions, approval evidence,
                                      transaction history
  -----------------------------------------------------------------------

Reports should show definitions, time period, source and last refresh
time. Do not use an ambiguous KPI label such as "occupancy" without
defining its numerator, denominator and exclusions.

------------------------------------------------------------------------

# 19. Audit, privacy, safety and compliance requirements

## 19.1 Audit events

Capture: - Who performed the action. - What record was affected. - What
action occurred. - When it occurred. - Which hospital/unit context was
active. - Source device/session. - Reason for override/correction. -
Previous and new values or immutable version reference. - Approval and
sign-off references.

High-risk audit events include: - Patient merge. - Clinical record
amendment. - Result release/amendment. - Prescription
change/cancellation. - Dispensing reversal. - Controlled medicine
movement. - Stock adjustment/write-off. - Invoice discount/waiver. -
Payment reversal/refund. - Journal posting/reversal. - User privilege
change. - Emergency break-glass access. - Export of sensitive data.

## 19.2 Ghana-first considerations

Design the product to be reviewed against: - Ghana Data Protection Act,
2012 (Act 843). - Applicable Electronic Transactions Act requirements. -
Ghana Health Service medical records policies and current operational
guidelines. - NHIA/NHIS claims, tariff and eligibility processes. -
Relevant professional practice and licensing rules. - Hospital-specific
clinical, pharmacy, laboratory and records policies. - Applicable public
procurement and financial control requirements for public facilities.

The Ghana Health Service Medical Records Policy describes
role/responsibility-based access, encrypted backups, interoperability, a
Master Patient Index, disease/procedure indexing,
admission-transfer-discharge, record tracking, completion and
discharge-summary functions. The policy and newer revisions should be
reviewed with the facility before finalising requirements.

**Current policy watch:** Ghana Health Service reported in July 2026
that it was validating revised medical-records strategy and operational
guidelines covering digital health, data governance, interoperability,
cybersecurity and AI. WHO reported further validation activity in
November 2026 and described stronger provisions for patient access,
secondary use of identifiable data, breaches, hybrid records and
migration. Confirm the final approved documents and effective dates
before production deployment.

## 19.3 Clinical safety governance

-   Clinical forms and order sets require clinical owner approval.
-   Medication catalogues and alerts require pharmacist/clinical
    governance.
-   Laboratory reference ranges and critical limits require laboratory
    approval.
-   Clinical decision support must be validated and monitored.
-   Staff credentials and scope of practice must be enforced.
-   Downtime procedures and reconciliation must be tested.
-   System changes require testing and release governance.
-   AI-generated summaries or recommendations must be labelled, reviewed
    and never silently inserted as signed clinical facts.

------------------------------------------------------------------------

# 20. Interoperability and integration design

Use standards rather than inventing proprietary data exchange formats
wherever practical.

## 20.1 HL7 FHIR

FHIR is a healthcare information exchange specification. Relevant
resource concepts include: - Patient. - Practitioner and
PractitionerRole. - Organization and HealthcareService. - Location. -
Encounter. - Appointment. - Condition. - Observation. -
AllergyIntolerance. - Medication, MedicationRequest, MedicationDispense
and MedicationAdministration. - ServiceRequest. - Specimen. -
DiagnosticReport. - ImagingStudy. - Procedure. - CarePlan. - Task. -
Claim, Account, Invoice and PaymentNotice where supported by the
implementation/version.

Define a FHIR implementation guide/profile and terminology mapping
rather than assuming that exposing a generic FHIR endpoint automatically
makes the product interoperable.

## 20.2 Imaging

Use DICOM for image acquisition and exchange, with PACS/RIS integration.
Store study identifiers and references in the patient record.

## 20.3 Laboratory instruments

Use validated instrument interfaces, message queues or vendor protocols.
Keep raw instrument messages, mapping version, import time and
validation state for traceability.

## 20.4 Finance and payment integrations

Payment providers must support signed/verified callbacks, idempotency,
transaction reference matching, refunds and reconciliation. Maintain a
provider settlement ledger.

------------------------------------------------------------------------

# 21. Technical architecture and core domain boundaries

A modular monolith is a sensible first deployment for one hospital,
provided the module boundaries and data ownership are clear.

Suggested modules: 1. Identity and access. 2. Organisation and
workforce. 3. Patient identity and records. 4. Scheduling and patient
flow. 5. Clinical encounters and orders. 6. Inpatient and bed
management. 7. Nursing and medication administration. 8. Pharmacy and
medication supply. 9. LIMS. 10. Radiology/RIS and PACS integration. 11.
Billing and payer management. 12. Cashiering and payment integrations.
13. General ledger and finance. 14. Procurement and inventory. 15.
Facilities and asset management. 16. Quality, safety and incidents. 17.
Notifications and workflow. 18. Reporting and interoperability.

### Data ownership rules

-   Patient identity owns demographic identity and identifiers.
-   Clinical module owns clinical notes, diagnoses and care plans.
-   Ordering module owns orders and their lifecycle.
-   LIMS owns specimens, laboratory processing and validated results.
-   Pharmacy owns dispense records and pharmaceutical stock.
-   Nursing module owns observations and medication administration
    records.
-   Billing owns invoices and charge allocation.
-   Payment service owns payment transactions and provider references.
-   Accounting owns journal posting and financial statements.
-   HR owns employee and employment records.
-   Rostering owns schedules and attendance workflow.
-   Facilities owns rooms, assets and maintenance.

Avoid allowing one module to update another module's tables directly.
Use domain services/events and controlled APIs.

------------------------------------------------------------------------

# 22. Suggested API/resource examples

These are illustrative resource groupings, not a final endpoint
contract.

  -------------------------------------------------------------------------
  Domain                              Example endpoints
  ----------------------------------- -------------------------------------
  Identity                            `POST /auth/login`, `GET /users/me`,
                                      `GET /roles`

  Organisation                        `GET /departments`, `GET /units`,
                                      `GET /positions`

  Workforce                           `GET /employees`,
                                      `POST /assignments`,
                                      `GET /employees/{id}/credentials`

  Rostering                           `GET /rosters`,
                                      `POST /shift-assignments`,
                                      `POST /shift-swaps`

  Patients                            `POST /patients`,
                                      `GET /patients/{id}`

  Encounters                          `POST /encounters`,
                                      `GET /encounters/{id}`

  Admissions                          `POST /admissions`,
                                      `POST /admissions/{id}/transfers`

  Beds                                `GET /wards/{id}/beds`,
                                      `POST /bed-assignments`

  Clinical orders                     `POST /service-requests`,
                                      `GET /orders/{id}`

  Pharmacy                            `GET /pharmacy/queue`,
                                      `POST /dispenses`,
                                      `POST /stock-transfers`

  LIMS                                `POST /lab/accessions`,
                                      `POST /lab/specimens/{id}/receive`,
                                      `POST /lab/results/{id}/validate`

  Billing                             `POST /invoices`,
                                      `GET /accounts/{id}/statement`

  Payments                            `POST /payments/intents`,
                                      `POST /payments/{id}/confirm`,
                                      `POST /refund-requests`

  Accounting                          `POST /journals`,
                                      `POST /journals/{id}/post`

  Procurement                         `POST /requisitions`,
                                      `POST /purchase-orders`

  Facilities                          `POST /maintenance-requests`,
                                      `POST /work-orders/{id}/complete`

  Audit                               `GET /audit-events`
  -------------------------------------------------------------------------

All endpoints need authentication, scope checks, validation, idempotency
for financial operations and audit logging.

------------------------------------------------------------------------

# 23. Acceptance criteria for the most important workflows

## 23.1 Ward bed allocation

-   Cannot assign one bed to two active patients.
-   Cannot assign a bed marked out of service.
-   Bed must be ready/cleaned.
-   Transfer history is preserved.
-   Ward census updates immediately.
-   User and time are recorded.

## 23.2 Prescription and dispensing

-   Only authorised prescribers can sign orders.
-   Pharmacy sees a signed, active prescription.
-   Allergy and clinical checks are available.
-   Partial dispensing is supported.
-   Batch and expiry are recorded.
-   Dispense cannot exceed prescribed/authorised quantity without a
    valid change.
-   Dispense updates stock and billing exactly once.
-   Reversal is linked to original dispense and requires
    reason/authority.

## 23.3 Payment

-   Payment is recorded once despite duplicate callbacks.
-   Unverified provider response cannot mark an invoice paid.
-   Receipt number is unique.
-   Payment allocation is traceable.
-   Refund requires approval.
-   Cashier session reconciles by payment method.
-   Financial posting is reproducible and auditable.

## 23.4 Laboratory result

-   Specimen is linked to the correct patient/order.
-   Rejected specimen has reason and recollection workflow.
-   QC rules are enforced.
-   Result validator is authorised.
-   Critical result triggers acknowledgement workflow.
-   Amended result preserves previous result and reason.
-   Clinician can see final result and provenance.

## 23.5 Shift roster

-   Conflicting shifts are blocked or explicitly escalated.
-   Expired credentials prevent assignment to restricted duties.
-   Leave and availability are checked.
-   Staffing shortfall is visible.
-   Approval and publication are recorded.
-   Shift crossing midnight is handled correctly.

------------------------------------------------------------------------

# 24. Recommended build order

## Phase 0 --- Discovery and governance

-   Interview each department.
-   Observe real workflows at the facility.
-   Collect forms, registers, fee schedules, SOPs and approval matrices.
-   Map clinical and financial exceptions.
-   Define data protection and clinical safety governance.
-   Agree integration and downtime requirements.

## Phase 1 --- Organisational foundation

-   Hospital, buildings and departments.
-   Units, wards and positions.
-   Employee records and assignments.
-   User accounts, permissions and audit.
-   Master data and configuration.

## Phase 2 --- Patient identity and front desk

-   Master Patient Index.
-   Registration and duplicate management.
-   Appointments and queues.
-   Encounters and service points.
-   Medical records.

## Phase 3 --- OPD, emergency and inpatient

-   Triage.
-   Clinical notes and diagnoses.
-   Orders.
-   Admissions, transfers, discharge.
-   Bed board and ward operations.
-   Nursing documentation and handover.

## Phase 4 --- Pharmacy and LIMS

-   Medicine catalogue and formulary.
-   Prescription validation and dispensing.
-   Pharmacy inventory.
-   Specimen tracking.
-   Laboratory worklists, results and QC.
-   Instrument integrations.

## Phase 5 --- Billing and finance

-   Service catalogue and tariffs.
-   Central patient accounts.
-   Cashier outlets and sessions.
-   Mobile money/card/cash.
-   Insurance/NHIS workflow.
-   General ledger and reconciliation.

## Phase 6 --- Workforce and enterprise operations

-   Rostering, attendance and leave.
-   Payroll integration.
-   Procurement and inventory.
-   Facilities, assets and maintenance.
-   Security, cleaning, transport and catering.

## Phase 7 --- Advanced integration and intelligence

-   FHIR interoperability.
-   DICOM/PACS.
-   DHIMS2/national reporting integrations as authorised.
-   Advanced analytics.
-   Quality/accreditation dashboards.
-   Multi-site capability.

Do not deploy all modules at once. Pilot a complete patient journey and
one or two wards, then expand after staff acceptance, safety testing and
reconciliation checks.

------------------------------------------------------------------------

# 25. Research references and product benchmarking

The following products and standards are useful references. They are not
a substitute for hospital workflow discovery, and feature availability
varies by version and implementation.

## OpenMRS

Useful for patient identity, encounters, clinical forms, orders,
role/privilege management, APIs and configurable clinical workflows.

-   Product and feature overview: https://openmrs.org/product/
-   User management and access control:
    https://guide.openmrs.org/administering-openmrs/user-management-and-access-control/
-   Information model:
    https://guide.openmrs.org/getting-started/openmrs-information-model/

**Design lessons:** distinguish person/patient/provider/user; use
granular privileges grouped into roles; support configurable clinical
forms and encounter-based records.

## Bahmni

An integrated open-source hospital solution combining patient
registration, clinical services, laboratory, inpatient management,
stock, billing/accounting and reporting.

-   Feature list: https://www.bahmni.org/feature-list/
-   Laboratory workflow: https://www.bahmni.org/laboratory
-   Billing and accounting:
    https://www.bahmni.org/billing-and-accounting/

**Design lessons:** orders can flow from clinical services into
laboratory and pharmacy; inpatient bed allocation and stock must be
integrated; clinical orders can create draft bills; local implementation
choices and workflow configuration matter.

## OpenELIS Global

A specialist LIMS reference for end-to-end sample tracking, analyser
interfaces, results, quality control, referrals and auditability.

-   Capabilities:
    https://openelis-global.org/features-and-functionality/

**Design lessons:** barcode sample tracking, aliquots, storage
locations, nonconformity workflows, instrument interfaces, QC
checkpoints, Westgard rules, Levey-Jennings charts and corrective
actions.

## GNU Health

An integrated health and hospital information system covering patient
management, hospitalisation, finance, billing, stock, pharmacy, staff,
suppliers, beds, operating rooms, laboratory and imaging.

-   HIS features: https://docs.gnuhealth.org/his/features.html

**Design lessons:** the hospital is a multidisciplinary organisation;
clinical, administrative, financial and supply-chain domains need
coordinated data.

## WHO Laboratory Quality Management System

WHO guidance for laboratory quality management, including the
pre-analytical, analytical and post-analytical phases, quality control,
documentation, equipment, personnel competency and continual
improvement.

-   WHO handbook: https://www.who.int/publications/i/item/9789241548274
-   WHO Laboratory Quality Stepwise Implementation tool:
    https://extranet.who.int/lqsi/content/focus-phases-lqsi-tool

**Design lessons:** LIMS must support quality management, not just test
entry. Traceability, SOPs, equipment maintenance, staff competency, QC
and corrective action are first-class workflows.

## HL7 FHIR

A standard for exchanging structured healthcare information, including
administrative, clinical, medication, diagnostic, workflow and financial
resources.

-   FHIR overview: https://hl7.org/fhir/overview.html

**Design lessons:** design interoperable resource mappings and
terminology governance early; do not assume a custom REST API is
automatically interoperable.

## Ghana Health Service medical records and digital health guidance

-   GHS Medical Records Policy:
    https://ghs.gov.gh/wp-content/uploads/2022/10/MEDICAL-RECORDS-POLICY-.pdf
-   Ghana e-Health Strategy:
    https://ghs.gov.gh/wp-content/uploads/2022/10/Ghana-E-Health-120504121543.pdf
-   GHS Health Sector ICT Policy and Strategy:
    https://ghs.gov.gh/wp-content/uploads/2022/10/Health-Sector-ICT-Policy-and-Strategy.pdf
-   GHS July 2026 update on review of medical records strategy:
    https://www.ghs.gov.gh/news-and-events/ghs-begins-validation-of-revised-medical-records-strategy-and-operational-guidelines
-   WHO Ghana November 2026 report on validation of updated health
    records strategy:
    https://www.afro.who.int/countries/ghana/news/ghana-validates-new-health-data-and-health-records-strategy-and-operational-guidelines-strengthen

**Design lessons:** Ghana-specific patient identifiers, record tracking,
admission/transfer/discharge, discharge summaries, reporting, role-based
access, encrypted backups and interoperability must be considered.
Verify the latest approved policy version and implementation guidance
before go-live.

------------------------------------------------------------------------

# 26. Decisions that must be validated with the hospital before implementation

This document is a broad baseline, not a claim that every hospital
follows the same structure. Conduct structured discovery and obtain
written approval for:

1.  Actual organisational chart and delegated authority.
2.  Departments, wards, clinics and service points.
3.  Professional categories and scope of practice.
4.  Who may prescribe, validate, dispense and administer each medicine
    category.
5.  Emergency treatment and payment exception rules.
6.  Cashier locations, payment channels and close-of-day process.
7.  NHIS/private insurance claim process and current tariffs.
8.  Laboratory test catalogue, specimen rules, reference ranges and
    critical limits.
9.  Pharmacy formulary, controlled medicines and stock policies.
10. Bed allocation, isolation and transfer rules.
11. Staffing ratios, shift patterns, overtime and rest requirements.
12. Clinical documentation and signature policy.
13. Medical records retention and release policy.
14. Data sharing, consent and patient access rules.
15. Procurement thresholds and approval matrix.
16. Public/private hospital accounting and audit requirements.
17. Downtime, backup, disaster recovery and business continuity.
18. Integration with existing systems and national reporting.

------------------------------------------------------------------------

## Final product direction

Build the system around the real work of the hospital:

-   Every patient has a continuous, properly governed health record.
-   Every employee has a verified identity, position, assignment and
    authorised scope.
-   Every department has its own work queues, resources, supervisors and
    reports.
-   Every ward can manage beds, staff, patient flow, handover and
    operational readiness.
-   Every prescription is traceable from order through validation,
    dispensing and administration.
-   Every specimen is traceable from collection through processing,
    validation and result release.
-   Every service charge flows into a central patient account.
-   Every payment is independently verifiable and reconcilable.
-   Every stock movement and asset has a traceable history.
-   Every approval and sensitive action is attributable and auditable.

**The defining quality of a strong hospital platform is not the number
of modules. It is whether the right person receives the right
information, can perform the right action, at the right point in the
workflow, with the right safety and financial controls.**

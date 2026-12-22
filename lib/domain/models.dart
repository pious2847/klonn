/// Domain models for the clinical records shown in the UI.
/// These map 1:1 to rows returned by the repository.
library;

import 'dart:convert';
import 'dart:typed_data';

class Patient {
  final String id;
  final String mrn;
  final String firstName;
  final String lastName;
  final String dateOfBirth;
  final String sex;
  final String phone;
  final String address;
  final String sensitivity;
  final String status;
  final String? primaryProviderId;
  final bool isEmergency;
  final String? mergedInto;
  final int version;
  final String updatedAt;

  const Patient({
    required this.id,
    required this.mrn,
    required this.firstName,
    required this.lastName,
    required this.dateOfBirth,
    required this.sex,
    required this.phone,
    required this.address,
    required this.sensitivity,
    required this.status,
    this.primaryProviderId,
    this.isEmergency = false,
    this.mergedInto,
    this.version = 1,
    required this.updatedAt,
  });

  String get fullName => '$firstName $lastName';
  String get initials => '${firstName.isNotEmpty ? firstName[0] : ''}${lastName.isNotEmpty ? lastName[0] : ''}';

  int get age {
    final parts = dateOfBirth.split('-');
    if (parts.length != 3) return 0;
    final birth = DateTime.tryParse(dateOfBirth);
    if (birth == null) return 0;
    final now = DateTime.now();
    var a = now.year - birth.year;
    if (now.month < birth.month ||
        (now.month == birth.month && now.day < birth.day)) {
      a--;
    }
    return a;
  }

  /// Emergency registrations may have an estimated birth date. Their age is
  /// still computed when possible, but display code should avoid treating it
  /// as verified identity data.
  bool get isMerged => mergedInto != null && mergedInto!.isNotEmpty;

  factory Patient.fromMap(Map<String, dynamic> m) => Patient(
        id: m['id'] as String,
        mrn: m['mrn'] as String,
        firstName: m['first_name'] as String,
        lastName: m['last_name'] as String,
        dateOfBirth: m['date_of_birth'] as String,
        sex: m['sex'] as String,
        phone: m['phone'] as String? ?? '',
        address: m['address'] as String? ?? '',
        sensitivity: m['sensitivity'] as String? ?? 'normal',
        status: m['status'] as String? ?? 'active',
        primaryProviderId: m['primary_provider_id'] as String?,
        isEmergency: m['is_emergency'] == 1 || m['is_emergency'] == true,
        mergedInto: m['merged_into'] as String?,
        version: (m['version'] as int?) ?? 1,
        updatedAt: m['updated_at'] as String? ?? '',
      );

  Patient copyWith({
    String? id,
    String? mrn,
    String? firstName,
    String? lastName,
    String? dateOfBirth,
    String? sex,
    String? phone,
    String? address,
    String? sensitivity,
    String? status,
    String? primaryProviderId,
    bool? isEmergency,
    Object? mergedInto = _noChange,
    int? version,
    String? updatedAt,
  }) =>
      Patient(
        id: id ?? this.id,
        mrn: mrn ?? this.mrn,
        firstName: firstName ?? this.firstName,
        lastName: lastName ?? this.lastName,
        dateOfBirth: dateOfBirth ?? this.dateOfBirth,
        sex: sex ?? this.sex,
        phone: phone ?? this.phone,
        address: address ?? this.address,
        sensitivity: sensitivity ?? this.sensitivity,
        status: status ?? this.status,
        primaryProviderId: primaryProviderId ?? this.primaryProviderId,
        isEmergency: isEmergency ?? this.isEmergency,
        mergedInto: identical(mergedInto, _noChange)
            ? this.mergedInto
            : mergedInto as String?,
        version: version ?? this.version,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'mrn': mrn,
        'first_name': firstName,
        'last_name': lastName,
        'date_of_birth': dateOfBirth,
        'sex': sex,
        'phone': phone,
        'address': address,
        'sensitivity': sensitivity,
        'status': status,
        'primary_provider_id': primaryProviderId,
        'is_emergency': isEmergency ? 1 : 0,
        'merged_into': mergedInto,
        'version': version,
        'updated_at': updatedAt,
      };
}

const Object _noChange = Object();

/// Patient directory row with identity-quality and chart-depth indicators.
class PatientRow {
  final Patient patient;
  final int identifierCount;
  final int noteCount;
  final int documentCount;
  final int duplicateCount;

  const PatientRow({
    required this.patient,
    this.identifierCount = 0,
    this.noteCount = 0,
    this.documentCount = 0,
    this.duplicateCount = 0,
  });

  bool get hasDuplicateRisk => duplicateCount > 0;
  bool get needsIdentifier => identifierCount == 0;
  bool get needsDocumentation => noteCount == 0;

  factory PatientRow.fromMap(Map<String, dynamic> m) => PatientRow(
        patient: Patient.fromMap(m),
        identifierCount: (m['identifier_count'] as int?) ?? 0,
        noteCount: (m['note_count'] as int?) ?? 0,
        documentCount: (m['document_count'] as int?) ?? 0,
        duplicateCount: (m['duplicate_count'] as int?) ?? 0,
      );
}

class Allergy {
  final String id;
  final String patientId;
  final String substance;
  final String reaction;
  final String severity;
  final String status;
  final String? verifiedBy;
  final String? verifiedAt;

  const Allergy({
    required this.id,
    required this.patientId,
    required this.substance,
    required this.reaction,
    required this.severity,
    required this.status,
    this.verifiedBy,
    this.verifiedAt,
  });

  factory Allergy.fromMap(Map<String, dynamic> m) => Allergy(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        substance: m['substance'] as String,
        reaction: m['reaction'] as String? ?? '',
        severity: m['severity'] as String,
        status: m['status'] as String? ?? 'active',
        verifiedBy: m['verified_by'] as String?,
        verifiedAt: m['verified_at'] as String?,
      );
}

class Encounter {
  final String id;
  final String patientId;
  final String type;
  final String status;
  final String? ward;
  final String? bed;
  final String admittedAt;

  const Encounter({
    required this.id,
    required this.patientId,
    required this.type,
    required this.status,
    this.ward,
    this.bed,
    required this.admittedAt,
  });

  factory Encounter.fromMap(Map<String, dynamic> m) => Encounter(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        type: m['encounter_type'] as String,
        status: m['status'] as String,
        ward: m['ward'] as String?,
        bed: m['bed'] as String?,
        admittedAt: m['admitted_at'] as String? ?? '',
      );
}

class Bed {
  final String id;
  final String ward;
  final String label;
  final String status; // free | occupied | cleaning | reserved
  final String? patientId;
  final String? encounterId;

  const Bed({
    required this.id,
    required this.ward,
    required this.label,
    required this.status,
    this.patientId,
    this.encounterId,
  });

  factory Bed.fromMap(Map<String, dynamic> m) => Bed(
        id: m['id'] as String,
        ward: m['ward'] as String,
        label: m['label'] as String,
        status: m['status'] as String,
        patientId: m['patient_id'] as String?,
        encounterId: m['encounter_id'] as String?,
      );
}

class BedView {
  final String id;
  final String ward;
  final String label;
  final String status;
  final String? patientId;
  final String? encounterId;
  final String? patientName;
  final String? mrn;
  final String? encounterType;
  final String? admittedAt;

  const BedView({
    required this.id,
    required this.ward,
    required this.label,
    required this.status,
    this.patientId,
    this.encounterId,
    this.patientName,
    this.mrn,
    this.encounterType,
    this.admittedAt,
  });

  factory BedView.fromMap(Map<String, dynamic> m) => BedView(
        id: m['id'] as String,
        ward: m['ward'] as String,
        label: m['label'] as String,
        status: m['status'] as String,
        patientId: m['patient_id'] as String?,
        encounterId: m['encounter_id'] as String?,
        patientName: m['patient_name'] as String?,
        mrn: m['mrn'] as String?,
        encounterType: m['encounter_type'] as String?,
        admittedAt: m['admitted_at'] as String?,
      );
}

/// An encounter joined to patient identity for operational views.
class EncounterView {
  final String id;
  final String patientId;
  final String patientName;
  final String mrn;
  final String type;
  final String status;
  final String? ward;
  final String? bed;
  final String admittedAt;

  const EncounterView({
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.mrn,
    required this.type,
    required this.status,
    this.ward,
    this.bed,
    required this.admittedAt,
  });

  factory EncounterView.fromMap(Map<String, dynamic> m) => EncounterView(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        patientName: m['patient_name'] as String? ?? 'Unknown',
        mrn: m['mrn'] as String? ?? '—',
        type: m['encounter_type'] as String? ?? 'encounter',
        status: m['status'] as String? ?? 'active',
        ward: m['ward'] as String?,
        bed: m['bed'] as String?,
        admittedAt: m['admitted_at'] as String? ?? '',
      );
}

class LabResult {
  final String id;
  final String patientId;
  final String testCode;
  final String testName;
  final String value;
  final String unit;
  final String flag;
  final String status;
  final String resultedAt;

  const LabResult({
    required this.id,
    required this.patientId,
    required this.testCode,
    required this.testName,
    required this.value,
    required this.unit,
    required this.flag,
    required this.status,
    required this.resultedAt,
  });

  factory LabResult.fromMap(Map<String, dynamic> m) => LabResult(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        testCode: m['test_code'] as String,
        testName: m['test_name'] as String,
        value: m['value'] as String,
        unit: m['unit'] as String? ?? '',
        flag: m['flag'] as String? ?? 'normal',
        status: m['status'] as String? ?? 'final',
        resultedAt: m['resulted_at'] as String? ?? '',
      );
}

class LabResultView {
  final String id;
  final String patientId;
  final String patientName;
  final String mrn;
  final String testName;
  final String testCode;
  final String value;
  final String unit;
  final String referenceRange;
  final String flag;
  final String status;
  final String? amendedFrom;
  final String? amendmentReason;
  final String resultedAt;

  const LabResultView({
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.mrn,
    required this.testName,
    required this.testCode,
    required this.value,
    required this.unit,
    required this.referenceRange,
    required this.flag,
    required this.status,
    this.amendedFrom,
    this.amendmentReason,
    required this.resultedAt,
  });

  factory LabResultView.fromMap(Map<String, dynamic> m) => LabResultView(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        patientName: m['patient_name'] as String? ?? 'Unknown',
        mrn: m['mrn'] as String? ?? '',
        testName: m['test_name'] as String,
        testCode: m['test_code'] as String,
        value: m['value'] as String,
        unit: m['unit'] as String? ?? '',
        referenceRange: m['reference_range'] as String? ?? '',
        flag: m['flag'] as String? ?? 'normal',
        status: m['status'] as String? ?? 'final',
        amendedFrom: m['amended_from'] as String?,
        amendmentReason: m['amendment_reason'] as String?,
        resultedAt: m['resulted_at'] as String? ?? '',
      );
}

/// One physical specimen in the laboratory chain of custody. Status is a
/// documented state machine; nothing is inferred from a clock or a result.
class LabSpecimen {
  final String id;
  final String patientId;
  final String? orderId;
  final String testCode;
  final String testName;
  final String specimenType;
  final String container;
  final String priority;
  final String status;
  final String? accessionNumber;
  final String? collectedBy;
  final String? collectedAt;
  final String? receivedAt;
  final String? resultedAt;
  final String? rejectedAt;
  final String? rejectionReason;
  final String? resultId;
  final String notes;

  const LabSpecimen({
    required this.id,
    required this.patientId,
    this.orderId,
    required this.testCode,
    required this.testName,
    required this.specimenType,
    this.container = '',
    this.priority = 'routine',
    this.status = 'requested',
    this.accessionNumber,
    this.collectedBy,
    this.collectedAt,
    this.receivedAt,
    this.resultedAt,
    this.rejectedAt,
    this.rejectionReason,
    this.resultId,
    this.notes = '',
  });

  bool get isTerminal => status == 'resulted' || status == 'rejected';
  bool get isRejected => status == 'rejected';

  factory LabSpecimen.fromMap(Map<String, dynamic> m) => LabSpecimen(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        orderId: m['order_id'] as String?,
        testCode: m['test_code'] as String? ?? '',
        testName: m['test_name'] as String? ?? '',
        specimenType: m['specimen_type'] as String? ?? '',
        container: m['container'] as String? ?? '',
        priority: m['priority'] as String? ?? 'routine',
        status: m['status'] as String? ?? 'requested',
        accessionNumber: m['accession_number'] as String?,
        collectedBy: m['collected_by'] as String?,
        collectedAt: m['collected_at'] as String?,
        receivedAt: m['received_at'] as String?,
        resultedAt: m['resulted_at'] as String?,
        rejectedAt: m['rejected_at'] as String?,
        rejectionReason: m['rejection_reason'] as String?,
        resultId: m['result_id'] as String?,
        notes: m['notes'] as String? ?? '',
      );
}

/// Append-only chain-of-custody entry for one specimen.
class SpecimenEvent {
  final String id;
  final String specimenId;
  final String patientId;
  final String fromStatus;
  final String toStatus;
  final String actor;
  final String reason;
  final String context;
  final String occurredAt;

  const SpecimenEvent({
    required this.id,
    required this.specimenId,
    required this.patientId,
    required this.fromStatus,
    required this.toStatus,
    required this.actor,
    this.reason = '',
    this.context = '{}',
    required this.occurredAt,
  });

  factory SpecimenEvent.fromMap(Map<String, dynamic> m) => SpecimenEvent(
        id: m['id'] as String,
        specimenId: m['specimen_id'] as String,
        patientId: m['patient_id'] as String,
        fromStatus: m['from_status'] as String? ?? '',
        toStatus: m['to_status'] as String? ?? '',
        actor: m['actor'] as String? ?? '',
        reason: m['reason'] as String? ?? '',
        context: m['context'] as String? ?? '{}',
        occurredAt: m['occurred_at'] as String? ?? '',
      );
}

/// Joined worklist row: the screen never has to guess a patient or order name.
class SpecimenView {
  final LabSpecimen specimen;
  final String patientName;
  final String mrn;
  final String? orderName;

  const SpecimenView({
    required this.specimen,
    required this.patientName,
    required this.mrn,
    this.orderName,
  });

  String get patientLabel => '$patientName · $mrn';
}

class Order {
  final String id;
  final String patientId;
  final String name;
  final String type;
  final String priority;
  final String status;
  final String orderedAt;

  const Order({
    required this.id,
    required this.patientId,
    required this.name,
    required this.type,
    required this.priority,
    required this.status,
    required this.orderedAt,
  });

  factory Order.fromMap(Map<String, dynamic> m) => Order(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        name: m['name'] as String,
        type: m['order_type'] as String,
        priority: m['priority'] as String? ?? 'routine',
        status: m['status'] as String? ?? 'pending',
        orderedAt: m['ordered_at'] as String? ?? '',
      );
}

class OrderView {
  final String id;
  final String patientId;
  final String patientName;
  final String mrn;
  final String name;
  final String type;
  final String priority;
  final String status;
  final String orderedAt;
  final String? details;

  const OrderView({
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.mrn,
    required this.name,
    required this.type,
    required this.priority,
    required this.status,
    required this.orderedAt,
    this.details,
  });

  factory OrderView.fromMap(Map<String, dynamic> m) => OrderView(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        patientName: m['patient_name'] as String? ?? 'Unknown',
        mrn: m['mrn'] as String? ?? '',
        name: m['name'] as String,
        type: m['order_type'] as String,
        priority: m['priority'] as String? ?? 'routine',
        status: m['status'] as String? ?? 'pending',
        orderedAt: m['ordered_at'] as String? ?? '',
        details: m['details'] as String?,
      );
}

class MedView {
  final String id;
  final String patientId;
  final String patientName;
  final String mrn;
  final String medication;
  final String dose;
  final String route;
  final String scheduledAt;
  final String? givenAt;
  final String? givenBy;
  final String status;

  const MedView({
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.mrn,
    required this.medication,
    required this.dose,
    required this.route,
    required this.scheduledAt,
    this.givenAt,
    this.givenBy,
    required this.status,
  });

  factory MedView.fromMap(Map<String, dynamic> m) => MedView(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        patientName: m['patient_name'] as String? ?? 'Unknown',
        mrn: m['mrn'] as String? ?? '',
        medication: m['medication'] as String,
        dose: m['dose'] as String,
        route: m['route'] as String,
        scheduledAt: m['scheduled_at'] as String? ?? '',
        givenAt: m['given_at'] as String?,
        givenBy: m['given_by'] as String?,
        status: m['status'] as String? ?? 'due',
      );
}

class Claim {
  final String id;
  final String patientId;
  final String claimNumber;
  final String scheme;
  final String billType;
  final String? payerMemberId;
  final String? providerCode;
  final String? diagnosisCodes;
  final String? serviceCodes;
  final double amount;
  final String currency;
  final String status;
  final String? submittedAt;
  final double? approvedAmount;
  final String? rejectionReason;
  final String? paidAt;
  final int version;

  const Claim({
    required this.id,
    required this.patientId,
    required this.claimNumber,
    required this.scheme,
    this.billType = 'insurance',
    this.payerMemberId,
    this.providerCode,
    this.diagnosisCodes,
    this.serviceCodes,
    required this.amount,
    this.currency = 'GHS',
    required this.status,
    this.submittedAt,
    this.approvedAmount,
    this.rejectionReason,
    this.paidAt,
    this.version = 1,
  });

  factory Claim.fromMap(Map<String, dynamic> m) => Claim(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        claimNumber: m['claim_number'] as String,
        scheme: m['scheme'] as String,
        billType: m['bill_type'] as String? ?? 'insurance',
        payerMemberId: m['payer_member_id'] as String?,
        providerCode: m['provider_code'] as String?,
        diagnosisCodes: m['diagnosis_codes'] as String?,
        serviceCodes: m['service_codes'] as String?,
        amount: (m['amount'] as num?)?.toDouble() ?? 0,
        currency: m['currency'] as String? ?? 'GHS',
        status: m['status'] as String? ?? 'draft',
        submittedAt: m['submitted_at'] as String?,
        approvedAmount: (m['approved_amount'] as num?)?.toDouble(),
        rejectionReason: m['rejection_reason'] as String?,
        paidAt: m['paid_at'] as String?,
        version: (m['version'] as int?) ?? 1,
      );
}

/// One replica's version of a contested fact. `value` may be a scalar, a
/// number or a small map (for status/dose style conflicts).
class ConflictCandidate {
  final Object? value;
  final String? source;
  final int time;
  final int? version;
  final String? op;
  final double? serverReceipt;
  final String? idempotencyKey;

  const ConflictCandidate({
    required this.value,
    this.source,
    this.time = 0,
    this.version,
    this.op,
    this.serverReceipt,
    this.idempotencyKey,
  });

  factory ConflictCandidate.fromMap(Map<String, dynamic> m) => ConflictCandidate(
        value: m['value'],
        source: m['source'] as String?,
        time: (m['time'] as num?)?.toInt() ?? 0,
        version: (m['version'] as num?)?.toInt(),
        op: m['op'] as String?,
        serverReceipt: (m['serverReceipt'] as num?)?.toDouble(),
        idempotencyKey: m['idempotencyKey'] as String?,
      );

  Map<String, dynamic> toMap() => {
        'value': value,
        if (source != null) 'source': source,
        'time': time,
        if (version != null) 'version': version,
        if (op != null) 'op': op,
        if (serverReceipt != null) 'serverReceipt': serverReceipt,
        if (idempotencyKey != null) 'idempotencyKey': idempotencyKey,
      };

  String describe() {
    if (value is Map) {
      return (value as Map).entries
          .map((e) => '${e.key}: ${e.value}')
          .join(' · ');
    }
    return value?.toString() ?? '—';
  }
}

/// A case in the human review queue. The arbiter result is a suggestion only;
/// `resolution` is set by an accountable reviewer with a note.
class ConflictCase {
  final String id;
  final String dataType;
  final String? ruleId;
  final String? mechanism;
  final String? reviewRole;
  final String? patientId;
  final String? patientName;
  final String summary;
  final List<ConflictCandidate> candidates;
  final String status; // open | in_review | resolved
  final String? assignedTo;
  final String? arbiterResult;
  final String? arbiterDetail;
  final String? resolution;
  final String? resolutionNote;
  final String? resolvedBy;
  final String? resolvedAt;
  final int version;
  final String createdAt;
  final String updatedAt;

  const ConflictCase({
    required this.id,
    required this.dataType,
    this.ruleId,
    this.mechanism,
    this.reviewRole,
    this.patientId,
    this.patientName,
    required this.summary,
    required this.candidates,
    required this.status,
    this.assignedTo,
    this.arbiterResult,
    this.arbiterDetail,
    this.resolution,
    this.resolutionNote,
    this.resolvedBy,
    this.resolvedAt,
    this.version = 1,
    required this.createdAt,
    required this.updatedAt,
  });

  factory ConflictCase.fromMap(Map<String, dynamic> m) {
    final raw = m['candidates'];
    List<dynamic> decoded = const [];
    if (raw is String && raw.isNotEmpty) {
      try {
        decoded = jsonDecode(raw) as List<dynamic>;
      } catch (_) {
        decoded = const [];
      }
    } else if (raw is List) {
      decoded = raw;
    }
    return ConflictCase(
      id: m['id'] as String,
      dataType: m['data_type'] as String,
      ruleId: m['rule_id'] as String?,
      mechanism: m['mechanism'] as String?,
      reviewRole: m['review_role'] as String?,
      patientId: m['patient_id'] as String?,
      patientName: m['patient_name'] as String?,
      summary: m['summary'] as String,
      candidates: decoded
          .whereType<Map<String, dynamic>>()
          .map(ConflictCandidate.fromMap)
          .toList(),
      status: m['status'] as String? ?? 'open',
      assignedTo: m['assigned_to'] as String?,
      arbiterResult: m['arbiter_result'] as String?,
      arbiterDetail: m['arbiter_detail'] as String?,
      resolution: m['resolution'] as String?,
      resolutionNote: m['resolution_note'] as String?,
      resolvedBy: m['resolved_by'] as String?,
      resolvedAt: m['resolved_at'] as String?,
      version: (m['version'] as int?) ?? 1,
      createdAt: m['created_at'] as String? ?? '',
      updatedAt: m['updated_at'] as String? ?? '',
    );
  }
}

/// A participant in replication. Workstations keep full local replicas; the
/// cloud node is a bridge, not an authority over clinical facts.
class SyncNode {
  final String id;
  final String name;
  final String role; // workstation | nursing | lab | cloud_bridge
  final String address;
  final String status; // online | offline | quarantined
  final String? lastSyncedAt;
  final int pendingCount;
  final int replicatedCount;
  final String schemaVersion;
  final String policyVersion;
  final String protocolVersion;
  final bool isLocal;

  const SyncNode({
    required this.id,
    required this.name,
    required this.role,
    required this.address,
    required this.status,
    this.lastSyncedAt,
    required this.pendingCount,
    required this.replicatedCount,
    required this.schemaVersion,
    required this.policyVersion,
    required this.protocolVersion,
    this.isLocal = false,
  });

  factory SyncNode.fromMap(Map<String, dynamic> m) => SyncNode(
        id: m['id'] as String,
        name: m['name'] as String,
        role: m['role'] as String,
        address: m['address'] as String,
        status: m['status'] as String? ?? 'online',
        lastSyncedAt: m['last_synced_at'] as String?,
        pendingCount: (m['pending_count'] as int?) ?? 0,
        replicatedCount: (m['replicated_count'] as int?) ?? 0,
        schemaVersion: m['schema_version'] as String? ?? '—',
        policyVersion: m['policy_version'] as String? ?? '—',
        protocolVersion: m['protocol_version'] as String? ?? '—',
        isLocal: (m['is_local'] as int?) == 1,
      );
}

/// One durable outbox record. `syncedAt == null` means still pending.
class OutboxEntry {
  final String id;
  final String entity;
  final String entityId;
  final String operation;
  final String payload;
  final int attempts;
  final String createdAt;
  final String? syncedAt;

  const OutboxEntry({
    required this.id,
    required this.entity,
    required this.entityId,
    required this.operation,
    required this.payload,
    required this.attempts,
    required this.createdAt,
    this.syncedAt,
  });

  bool get pending => syncedAt == null;

  factory OutboxEntry.fromMap(Map<String, dynamic> m) => OutboxEntry(
        id: m['id'] as String,
        entity: m['entity'] as String,
        entityId: m['entity_id'] as String,
        operation: m['operation'] as String,
        payload: m['payload'] as String? ?? '',
        attempts: (m['attempts'] as int?) ?? 0,
        createdAt: m['created_at'] as String? ?? '',
        syncedAt: m['synced_at'] as String?,
      );
}

/// A facility-readable, configurable authorization rule. `policyId` maps to
/// a policy in the engine; critical safety rules can be inspected but never
/// disabled from the facility UI.
class FacilityRule {
  final String id;
  final String policyId;
  final String name;
  final String description;
  final String effect; // forbid | permit
  final String scope;
  final bool critical;
  final bool enabled;
  final String? testUser;
  final String testAction;
  final String? testPatient;
  final String? testFacility;

  /// JSON-encoded AuthzContext overrides for the dry-run vector.
  final String testContext;
  final int version;

  const FacilityRule({
    required this.id,
    required this.policyId,
    required this.name,
    required this.description,
    required this.effect,
    required this.scope,
    required this.critical,
    required this.enabled,
    this.testUser,
    required this.testAction,
    this.testPatient,
    this.testFacility,
    this.testContext = '{}',
    this.version = 1,
  });

  factory FacilityRule.fromMap(Map<String, dynamic> m) => FacilityRule(
        id: m['id'] as String,
        policyId: m['policy_id'] as String,
        name: m['name'] as String,
        description: m['description'] as String? ?? '',
        effect: m['effect'] as String,
        scope: m['scope'] as String,
        critical: (m['critical'] as int?) == 1,
        enabled: (m['enabled'] as int?) == 1,
        testUser: m['test_user'] as String?,
        testAction: m['test_action'] as String,
        testPatient: m['test_patient'] as String?,
        testFacility: m['test_facility'] as String?,
        testContext: m['test_context'] as String? ?? '{}',
        version: (m['version'] as int?) ?? 1,
      );
}

/// Claim joined with patient identity and its line-item count for the worklist.
class ClaimView {
  final String id;
  final String patientId;
  final String patientName;
  final String mrn;
  final String claimNumber;
  final String scheme;
  final String billType;
  final String? payerMemberId;
  final double amount;
  final String currency;
  final String status;
  final String? submittedAt;
  final double? approvedAmount;
  final String? rejectionReason;
  final int itemCount;

  const ClaimView({
    required this.id,
    required this.patientId,
    required this.patientName,
    required this.mrn,
    required this.claimNumber,
    required this.scheme,
    required this.billType,
    this.payerMemberId,
    required this.amount,
    this.currency = 'GHS',
    required this.status,
    this.submittedAt,
    this.approvedAmount,
    this.rejectionReason,
    this.itemCount = 0,
  });

  factory ClaimView.fromMap(Map<String, dynamic> m) => ClaimView(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        patientName: m['patient_name'] as String? ?? 'Unknown',
        mrn: m['mrn'] as String? ?? '',
        claimNumber: m['claim_number'] as String,
        scheme: m['scheme'] as String,
        billType: m['bill_type'] as String? ?? 'insurance',
        payerMemberId: m['payer_member_id'] as String?,
        amount: (m['amount'] as num?)?.toDouble() ?? 0,
        currency: m['currency'] as String? ?? 'GHS',
        status: m['status'] as String? ?? 'draft',
        submittedAt: m['submitted_at'] as String?,
        approvedAmount: (m['approved_amount'] as num?)?.toDouble(),
        rejectionReason: m['rejection_reason'] as String?,
        itemCount: (m['item_count'] as int?) ?? 0,
      );
}

/// A captured charge line. `status` moves captured -> billed when it is
/// attached to a claim; a voided line is retained for audit, never deleted.
class Charge {
  final String id;
  final String patientId;
  final String? encounterId;
  final String? claimId;
  final String serviceCode;
  final String serviceName;
  final String category;
  final double quantity;
  final double unitPrice;
  final double amount;
  final String status;

  const Charge({
    required this.id,
    required this.patientId,
    this.encounterId,
    this.claimId,
    required this.serviceCode,
    required this.serviceName,
    required this.category,
    required this.quantity,
    required this.unitPrice,
    required this.amount,
    required this.status,
  });

  factory Charge.fromMap(Map<String, dynamic> m) => Charge(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        encounterId: m['encounter_id'] as String?,
        claimId: m['claim_id'] as String?,
        serviceCode: m['service_code'] as String,
        serviceName: m['service_name'] as String,
        category: m['category'] as String? ?? 'service',
        quantity: (m['quantity'] as num?)?.toDouble() ?? 1,
        unitPrice: (m['unit_price'] as num?)?.toDouble() ?? 0,
        amount: (m['amount'] as num?)?.toDouble() ?? 0,
        status: m['status'] as String? ?? 'captured',
      );
}

/// Result of inspecting or executing a backup snapshot.
class BackupReport {
  final bool valid;
  final String detail;
  final int tableCount;
  final int rowCount;
  final bool hashMatches;
  final int schemaVersion;

  const BackupReport({
    required this.valid,
    required this.detail,
    this.tableCount = 0,
    this.rowCount = 0,
    this.hashMatches = false,
    this.schemaVersion = 0,
  });
}

/// A real user account. Identity is deliberately separate from the commercial
/// entitlement state and from the role preview used in the shell.
class UserAccount {
  final String id;
  final String username;
  final String fullName;
  final String roleId;
  final String authzUserId;
  final String facilityId;
  final String? email;
  final String? phone;
  final bool active;
  final bool mfaEnabled;
  final Map<String, bool> permissions;
  final String? lastLoginAt;
  final int version;

  const UserAccount({
    required this.id,
    required this.username,
    required this.fullName,
    required this.roleId,
    required this.authzUserId,
    this.facilityId = 'fac-a',
    this.email,
    this.phone,
    this.active = true,
    this.mfaEnabled = true,
    this.permissions = const {},
    this.lastLoginAt,
    this.version = 1,
  });

  String get initials {
    final parts = fullName.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  factory UserAccount.fromMap(Map<String, dynamic> m) {
    final raw = m['permissions_json'] as String? ?? '{}';
    final parsed = <String, bool>{};
    try {
      // Import lazily to keep this model file dependency-light.
      // ignore: avoid_dynamic_calls
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      decoded.forEach((k, v) => parsed[k] = v == true);
    } catch (_) {
      // A malformed override map fails closed: no extra permissions.
    }
    return UserAccount(
      id: m['id'] as String,
      username: m['username'] as String,
      fullName: m['full_name'] as String,
      roleId: m['role_id'] as String,
      authzUserId: m['authz_user_id'] as String,
      facilityId: m['facility_id'] as String? ?? 'fac-a',
      email: m['email'] as String?,
      phone: m['phone'] as String?,
      active: (m['active'] as int?) == 1,
      mfaEnabled: (m['mfa_enabled'] as int?) == 1,
      permissions: parsed,
      lastLoginAt: m['last_login_at'] as String?,
      version: (m['version'] as int?) ?? 1,
    );
  }
}

/// Commercial state of the organisation. It never terminates a session and
/// never removes a clinical capability.
class EntitlementState {
  final String id;
  final String state; // ACTIVE | GRACE | EXPIRED_CONTINUITY | REGULATORY_SAFE_MODE
  final String? expiresAt;
  final String? graceUntil;
  final String? reason;
  final String? changedBy;
  final String? bannerDismissedUntil;
  final int version;

  const EntitlementState({
    required this.id,
    required this.state,
    this.expiresAt,
    this.graceUntil,
    this.reason,
    this.changedBy,
    this.bannerDismissedUntil,
    this.version = 1,
  });

  factory EntitlementState.fromMap(Map<String, dynamic> m) => EntitlementState(
        id: m['id'] as String,
        state: m['state'] as String,
        expiresAt: m['expires_at'] as String?,
        graceUntil: m['grace_until'] as String?,
        reason: m['reason'] as String?,
        changedBy: m['changed_by'] as String?,
        bannerDismissedUntil: m['banner_dismissed_until'] as String?,
        version: (m['version'] as int?) ?? 1,
      );
}

// ---------------------------------------------------------------------------
// Phase 1 clinical record models
// ---------------------------------------------------------------------------

double? _asDouble(Object? v) => v == null ? null : (v as num).toDouble();
int? _asInt(Object? v) => v == null ? null : (v as num).toInt();
bool _asBool(Object? v) => v == 1 || v == true;

/// One measured observation set. Vitals are append-only: a correction is a
/// new row with its own timestamp and provenance, never a silent overwrite.
class Vital {
  final String id;
  final String patientId;
  final String? encounterId;
  final String recordedAt;
  final String recordedBy;
  final int? systolic;
  final int? diastolic;
  final int? heartRate;
  final int? respiratoryRate;
  final double? temperatureC;
  final int? spo2;
  final double? weightKg;
  final double? heightCm;
  final int? painScore;
  final String notes;
  final String source;

  const Vital({
    required this.id,
    required this.patientId,
    this.encounterId,
    required this.recordedAt,
    required this.recordedBy,
    this.systolic,
    this.diastolic,
    this.heartRate,
    this.respiratoryRate,
    this.temperatureC,
    this.spo2,
    this.weightKg,
    this.heightCm,
    this.painScore,
    this.notes = '',
    this.source = 'manual',
  });

  double? get bmi {
    if (weightKg == null || heightCm == null || heightCm! <= 0) return null;
    final m = heightCm! / 100;
    return (weightKg! / (m * m) * 10).roundToDouble() / 10;
  }

  bool get needsReview {
    if ((spo2 ?? 100) < 92) return true;
    if ((systolic ?? 120) >= 180 || (systolic ?? 120) <= 90) return true;
    if ((temperatureC ?? 37) >= 39) return true;
    if ((heartRate ?? 80) >= 130 || (heartRate ?? 80) <= 45) return true;
    return false;
  }

  String get summary {
    final parts = <String>[];
    if (systolic != null && diastolic != null) {
      parts.add('BP $systolic/$diastolic');
    }
    if (heartRate != null) parts.add('HR $heartRate');
    final temp = temperatureC;
    if (temp != null) parts.add('Temp ${temp.toStringAsFixed(1)}°C');
    if (spo2 != null) parts.add('SpO₂ $spo2%');
    return parts.isEmpty ? 'Recorded observations' : parts.join(' · ');
  }

  factory Vital.fromMap(Map<String, dynamic> m) => Vital(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        encounterId: m['encounter_id'] as String?,
        recordedAt: m['recorded_at'] as String? ?? '',
        recordedBy: m['recorded_by'] as String? ?? '',
        systolic: _asInt(m['systolic']),
        diastolic: _asInt(m['diastolic']),
        heartRate: _asInt(m['heart_rate']),
        respiratoryRate: _asInt(m['respiratory_rate']),
        temperatureC: _asDouble(m['temperature_c']),
        spo2: _asInt(m['spo2']),
        weightKg: _asDouble(m['weight_kg']),
        heightCm: _asDouble(m['height_cm']),
        painScore: _asInt(m['pain_score']),
        notes: m['notes'] as String? ?? '',
        source: m['source'] as String? ?? 'manual',
      );
}

/// A clinical note with an accountable author and an explicit signed state.
/// Signed notes cannot be edited; a correction is a new linked note.
class ClinicalNote {
  final String id;
  final String patientId;
  final String? encounterId;
  final String noteType;
  final String title;
  final String body;
  final String authoredBy;
  final String authoredAt;
  final String? signedBy;
  final String? signedAt;
  final String status;
  final String sensitivity;
  final String? amendedFrom;

  const ClinicalNote({
    required this.id,
    required this.patientId,
    this.encounterId,
    required this.noteType,
    required this.title,
    required this.body,
    required this.authoredBy,
    required this.authoredAt,
    this.signedBy,
    this.signedAt,
    this.status = 'draft',
    this.sensitivity = 'normal',
    this.amendedFrom,
  });

  bool get signed => status == 'signed' && signedAt != null;

  factory ClinicalNote.fromMap(Map<String, dynamic> m) => ClinicalNote(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        encounterId: m['encounter_id'] as String?,
        noteType: m['note_type'] as String? ?? 'progress',
        title: m['title'] as String? ?? '',
        body: m['body'] as String? ?? '',
        authoredBy: m['authored_by'] as String? ?? '',
        authoredAt: m['authored_at'] as String? ?? '',
        signedBy: m['signed_by'] as String?,
        signedAt: m['signed_at'] as String?,
        status: m['status'] as String? ?? 'draft',
        sensitivity: m['sensitivity'] as String? ?? 'normal',
        amendedFrom: m['amended_from'] as String?,
      );
}

/// A longitudinal problem/diagnosis entry. Resolution changes status; the
/// original entry is retained so the history stays visible.
class Problem {
  final String id;
  final String patientId;
  final String? code;
  final String title;
  final String category;
  final String? onsetDate;
  final String status;
  final String severity;
  final String notes;
  final String recordedBy;

  const Problem({
    required this.id,
    required this.patientId,
    this.code,
    required this.title,
    this.category = 'diagnosis',
    this.onsetDate,
    this.status = 'active',
    this.severity = 'moderate',
    this.notes = '',
    required this.recordedBy,
  });

  factory Problem.fromMap(Map<String, dynamic> m) => Problem(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        code: m['code'] as String?,
        title: m['title'] as String,
        category: m['category'] as String? ?? 'diagnosis',
        onsetDate: m['onset_date'] as String?,
        status: m['status'] as String? ?? 'active',
        severity: m['severity'] as String? ?? 'moderate',
        notes: m['notes'] as String? ?? '',
        recordedBy: m['recorded_by'] as String? ?? '',
      );
}

/// A document reference. The file itself may live on the local node; the
/// SHA-256 digest is stored so a later integrity check can detect tampering.
class PatientDocument {
  final String id;
  final String patientId;
  final String? encounterId;
  final String title;
  final String documentType;
  final String fileName;
  final String mimeType;
  final int sizeBytes;
  final String sha256;
  final String? uri;
  final String status;
  final String uploadedBy;
  final String uploadedAt;

  const PatientDocument({
    required this.id,
    required this.patientId,
    this.encounterId,
    required this.title,
    required this.documentType,
    required this.fileName,
    required this.mimeType,
    this.sizeBytes = 0,
    required this.sha256,
    this.uri,
    this.status = 'available',
    required this.uploadedBy,
    required this.uploadedAt,
  });

  String get sizeLabel {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) return '${(sizeBytes / 1024).round()} KB';
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  factory PatientDocument.fromMap(Map<String, dynamic> m) => PatientDocument(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        encounterId: m['encounter_id'] as String?,
        title: m['title'] as String,
        documentType: m['document_type'] as String? ?? 'other',
        fileName: m['file_name'] as String? ?? '',
        mimeType: m['mime_type'] as String? ?? 'application/octet-stream',
        sizeBytes: (m['size_bytes'] as int?) ?? 0,
        sha256: m['sha256'] as String? ?? '',
        uri: m['uri'] as String?,
        status: m['status'] as String? ?? 'available',
        uploadedBy: m['uploaded_by'] as String? ?? '',
        uploadedAt: m['uploaded_at'] as String? ?? '',
      );
}

/// Vault configuration. The passphrase is never stored — only a random salt,
/// a verifier and the KDF parameters needed to re-derive a session key.
class VaultConfig {
  final String id;
  final Uint8List salt;
  final String verifier;
  final int kdfIterations;
  final String algorithm;
  final String createdBy;
  final String createdAt;

  const VaultConfig({
    required this.id,
    required this.salt,
    required this.verifier,
    required this.kdfIterations,
    required this.algorithm,
    required this.createdBy,
    required this.createdAt,
  });

  factory VaultConfig.fromMap(Map<String, dynamic> m) => VaultConfig(
        id: m['id'] as String,
        salt: _asBytes(m['salt']),
        verifier: m['verifier'] as String? ?? '',
        kdfIterations: (m['kdf_iterations'] as int?) ?? 210000,
        algorithm: m['algorithm'] as String? ?? 'AES-256-GCM',
        createdBy: m['created_by'] as String? ?? '',
        createdAt: m['created_at'] as String? ?? '',
      );
}

/// Append-only vault event. A failed unlock is recorded as a denied decision.
class VaultEvent {
  final String id;
  final String? documentId;
  final String patientId;
  final String action;
  final String actor;
  final String reason;
  final String context;
  final String occurredAt;

  const VaultEvent({
    required this.id,
    this.documentId,
    this.patientId = '',
    required this.action,
    required this.actor,
    this.reason = '',
    this.context = '{}',
    required this.occurredAt,
  });

  factory VaultEvent.fromMap(Map<String, dynamic> m) => VaultEvent(
        id: m['id'] as String,
        documentId: m['document_id'] as String?,
        patientId: m['patient_id'] as String? ?? '',
        action: m['action'] as String,
        actor: m['actor'] as String? ?? '',
        reason: m['reason'] as String? ?? '',
        context: m['context'] as String? ?? '{}',
        occurredAt: m['occurred_at'] as String? ?? '',
      );
}

/// A document row with its vault metadata. Ciphertext is intentionally not
/// exposed on the model; byte access goes through the repository decryption
/// API so integrity can be checked before anything is returned.
class VaultDocument {
  final String id;
  final String patientId;
  final String title;
  final String documentType;
  final String fileName;
  final String mimeType;
  final int sizeBytes;
  final String status;
  final String vaultStatus;
  final String? algorithm;
  final String? integrityHash;
  final String? encryptedAt;
  final String uploadedBy;
  final String uploadedAt;

  const VaultDocument({
    required this.id,
    required this.patientId,
    required this.title,
    required this.documentType,
    required this.fileName,
    required this.mimeType,
    required this.sizeBytes,
    required this.status,
    required this.vaultStatus,
    this.algorithm,
    this.integrityHash,
    this.encryptedAt,
    required this.uploadedBy,
    required this.uploadedAt,
  });

  bool get isEncrypted => vaultStatus == 'sealed';
  bool get isQuarantined => vaultStatus == 'quarantined';

  String get sizeLabel {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) return '${(sizeBytes / 1024).round()} KB';
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  factory VaultDocument.fromMap(Map<String, dynamic> m) => VaultDocument(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        title: m['title'] as String? ?? '',
        documentType: m['document_type'] as String? ?? 'other',
        fileName: m['file_name'] as String? ?? '',
        mimeType: m['mime_type'] as String? ?? 'application/octet-stream',
        sizeBytes: (m['size_bytes'] as int?) ?? 0,
        status: m['status'] as String? ?? 'available',
        vaultStatus: m['vault_status'] as String? ?? 'plaintext',
        algorithm: m['crypto_algorithm'] as String?,
        integrityHash: m['integrity_hash'] as String?,
        encryptedAt: m['encrypted_at'] as String?,
        uploadedBy: m['uploaded_by'] as String? ?? '',
        uploadedAt: m['uploaded_at'] as String? ?? '',
      );
}

Uint8List _asBytes(Object? value) {
  if (value is Uint8List) return value;
  if (value is List<int>) return Uint8List.fromList(value);
  return Uint8List(0);
}

/// An actionable, reviewable plan of care. Status changes are append-only in
/// [care_plan_status_history]; the plan row itself is never silently erased.
class CarePlan {
  final String id;
  final String patientId;
  final String? encounterId;
  final String programmeId;
  final String title;
  final String description;
  final String status;
  final String ownerId;
  final String startedOn;
  final String? targetReviewDate;
  final String? nextReviewDate;
  final String? closedAt;
  final String? closedReason;
  final String createdBy;

  const CarePlan({
    required this.id,
    required this.patientId,
    this.encounterId,
    required this.programmeId,
    required this.title,
    this.description = '',
    this.status = 'active',
    required this.ownerId,
    required this.startedOn,
    this.targetReviewDate,
    this.nextReviewDate,
    this.closedAt,
    this.closedReason,
    required this.createdBy,
  });

  bool get isActive => status == 'active';
  bool get isClosed => status == 'completed' || status == 'cancelled';

  bool get isReviewDue {
    final at = DateTime.tryParse(nextReviewDate ?? '');
    if (at == null) return false;
    return !at.isAfter(DateTime.now().add(const Duration(days: 7)));
  }

  factory CarePlan.fromMap(Map<String, dynamic> m) => CarePlan(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        encounterId: m['encounter_id'] as String?,
        programmeId: m['programme_id'] as String? ?? 'general',
        title: m['title'] as String? ?? '',
        description: m['description'] as String? ?? '',
        status: m['status'] as String? ?? 'active',
        ownerId: m['owner_id'] as String? ?? '',
        startedOn: m['started_on'] as String? ?? '',
        targetReviewDate: m['target_review_date'] as String?,
        nextReviewDate: m['next_review_date'] as String?,
        closedAt: m['closed_at'] as String?,
        closedReason: m['closed_reason'] as String?,
        createdBy: m['created_by'] as String? ?? '',
      );
}

class CarePlanGoal {
  final String id;
  final String carePlanId;
  final String patientId;
  final String description;
  final String measure;
  final String baseline;
  final String targetValue;
  final String unit;
  final String? targetDate;
  final String status;
  final int sequence;

  const CarePlanGoal({
    required this.id,
    required this.carePlanId,
    required this.patientId,
    required this.description,
    this.measure = '',
    this.baseline = '',
    this.targetValue = '',
    this.unit = '',
    this.targetDate,
    this.status = 'active',
    this.sequence = 0,
  });

  bool get isActive => status == 'active';

  factory CarePlanGoal.fromMap(Map<String, dynamic> m) => CarePlanGoal(
        id: m['id'] as String,
        carePlanId: m['care_plan_id'] as String,
        patientId: m['patient_id'] as String,
        description: m['description'] as String? ?? '',
        measure: m['measure'] as String? ?? '',
        baseline: m['baseline'] as String? ?? '',
        targetValue: m['target_value'] as String? ?? '',
        unit: m['unit'] as String? ?? '',
        targetDate: m['target_date'] as String?,
        status: m['status'] as String? ?? 'active',
        sequence: (m['sequence'] as int?) ?? 0,
      );
}

class CarePlanIntervention {
  final String id;
  final String carePlanId;
  final String? goalId;
  final String patientId;
  final String description;
  final String type;
  final String frequency;
  final String? dueDate;
  final String assignedTo;
  final String status;
  final String? completedAt;
  final String? completedBy;
  final int sequence;

  const CarePlanIntervention({
    required this.id,
    required this.carePlanId,
    this.goalId,
    required this.patientId,
    required this.description,
    this.type = 'task',
    this.frequency = '',
    this.dueDate,
    this.assignedTo = '',
    this.status = 'planned',
    this.completedAt,
    this.completedBy,
    this.sequence = 0,
  });

  bool get isTerminal => status == 'done' || status == 'cancelled';

  factory CarePlanIntervention.fromMap(Map<String, dynamic> m) =>
      CarePlanIntervention(
        id: m['id'] as String,
        carePlanId: m['care_plan_id'] as String,
        goalId: m['goal_id'] as String?,
        patientId: m['patient_id'] as String,
        description: m['description'] as String? ?? '',
        type: m['type'] as String? ?? 'task',
        frequency: m['frequency'] as String? ?? '',
        dueDate: m['due_date'] as String?,
        assignedTo: m['assigned_to'] as String? ?? '',
        status: m['status'] as String? ?? 'planned',
        completedAt: m['completed_at'] as String?,
        completedBy: m['completed_by'] as String?,
        sequence: (m['sequence'] as int?) ?? 0,
      );
}

class CarePlanStatusEvent {
  final String id;
  final String carePlanId;
  final String fromStatus;
  final String toStatus;
  final String reason;
  final String changedBy;
  final String changedAt;

  const CarePlanStatusEvent({
    required this.id,
    required this.carePlanId,
    required this.fromStatus,
    required this.toStatus,
    required this.reason,
    required this.changedBy,
    required this.changedAt,
  });

  factory CarePlanStatusEvent.fromMap(Map<String, dynamic> m) =>
      CarePlanStatusEvent(
        id: m['id'] as String,
        carePlanId: m['care_plan_id'] as String,
        fromStatus: m['from_status'] as String? ?? '',
        toStatus: m['to_status'] as String? ?? '',
        reason: m['reason'] as String? ?? '',
        changedBy: m['changed_by'] as String? ?? '',
        changedAt: m['changed_at'] as String? ?? '',
      );
}

class ProgrammeEnrolment {
  final String id;
  final String patientId;
  final String programmeId;
  final String status;
  final String stage;
  final String riskTier;
  final String enrolledAt;
  final String? nextDueAt;
  final String? exitedAt;
  final String? exitReason;
  final String enrolledBy;
  final String notes;

  const ProgrammeEnrolment({
    required this.id,
    required this.patientId,
    required this.programmeId,
    this.status = 'active',
    this.stage = 'enrolled',
    this.riskTier = 'routine',
    required this.enrolledAt,
    this.nextDueAt,
    this.exitedAt,
    this.exitReason,
    required this.enrolledBy,
    this.notes = '',
  });

  bool get isActive => status == 'active';

  factory ProgrammeEnrolment.fromMap(Map<String, dynamic> m) =>
      ProgrammeEnrolment(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        programmeId: m['programme_id'] as String? ?? 'general',
        status: m['status'] as String? ?? 'active',
        stage: m['stage'] as String? ?? 'enrolled',
        riskTier: m['risk_tier'] as String? ?? 'routine',
        enrolledAt: m['enrolled_at'] as String? ?? '',
        nextDueAt: m['next_due_at'] as String?,
        exitedAt: m['exited_at'] as String?,
        exitReason: m['exit_reason'] as String?,
        enrolledBy: m['enrolled_by'] as String? ?? '',
        notes: m['notes'] as String? ?? '',
      );
}

/// A booked clinical contact. Check-in is explicit, so a booked appointment
/// never silently becomes a completed encounter.
class Appointment {
  final String id;
  final String patientId;
  final String appointmentType;
  final String department;
  final String scheduledAt;
  final int durationMinutes;
  final String? providerId;
  final String reason;
  final String status;
  final String? checkedInAt;
  final String? cancelledAt;
  final String? noShowAt;
  final String? completedAt;

  const Appointment({
    required this.id,
    required this.patientId,
    this.appointmentType = 'consultation',
    required this.department,
    required this.scheduledAt,
    this.durationMinutes = 30,
    this.providerId,
    this.reason = '',
    this.status = 'booked',
    this.checkedInAt,
    this.cancelledAt,
    this.noShowAt,
    this.completedAt,
  });

  factory Appointment.fromMap(Map<String, dynamic> m) => Appointment(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        appointmentType: m['appointment_type'] as String? ?? 'consultation',
        department: m['department'] as String? ?? 'General',
        scheduledAt: m['scheduled_at'] as String? ?? '',
        durationMinutes: (m['duration_minutes'] as int?) ?? 30,
        providerId: m['provider_id'] as String?,
        reason: m['reason'] as String? ?? '',
        status: m['status'] as String? ?? 'booked',
        checkedInAt: m['checked_in_at'] as String?,
        cancelledAt: m['cancelled_at'] as String?,
        noShowAt: m['no_show_at'] as String?,
        completedAt: m['completed_at'] as String?,
      );
}

/// A wait-room / department queue entry. Position is managed explicitly;
/// completing an entry never removes its history.
class QueueEntry {
  final String id;
  final String patientId;
  final String? encounterId;
  final String queueType;
  final String department;
  final String priority;
  final String status;
  final int position;
  final String checkedInAt;
  final String? calledAt;
  final String? startedAt;
  final String? completedAt;
  final String? cancelledAt;
  final String notes;

  const QueueEntry({
    required this.id,
    required this.patientId,
    this.encounterId,
    required this.queueType,
    required this.department,
    this.priority = 'routine',
    this.status = 'waiting',
    this.position = 0,
    required this.checkedInAt,
    this.calledAt,
    this.startedAt,
    this.completedAt,
    this.cancelledAt,
    this.notes = '',
  });

  factory QueueEntry.fromMap(Map<String, dynamic> m) => QueueEntry(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        encounterId: m['encounter_id'] as String?,
        queueType: m['queue_type'] as String? ?? 'outpatient',
        department: m['department'] as String? ?? 'General',
        priority: m['priority'] as String? ?? 'routine',
        status: m['status'] as String? ?? 'waiting',
        position: (m['position'] as int?) ?? 0,
        checkedInAt: m['checked_in_at'] as String? ?? '',
        calledAt: m['called_at'] as String?,
        startedAt: m['started_at'] as String?,
        completedAt: m['completed_at'] as String?,
        cancelledAt: m['cancelled_at'] as String?,
        notes: m['notes'] as String? ?? '',
      );
}

/// Consent is an event, not a boolean field on the patient. Withdrawal
/// creates a new event and leaves the original grant intact for audit.
class Consent {
  final String id;
  final String patientId;
  final String consentType;
  final String purpose;
  final bool granted;
  final String grantedAt;
  final String? expiresAt;
  final String? withdrawnAt;
  final String? witnessName;
  final String recordedBy;
  final String notes;

  const Consent({
    required this.id,
    required this.patientId,
    required this.consentType,
    required this.purpose,
    this.granted = true,
    required this.grantedAt,
    this.expiresAt,
    this.withdrawnAt,
    this.witnessName,
    required this.recordedBy,
    this.notes = '',
  });

  bool get inForce {
    if (!granted || withdrawnAt != null) return false;
    if (expiresAt == null) return true;
    final expiry = DateTime.tryParse(expiresAt!);
    return expiry == null || DateTime.now().isBefore(expiry);
  }

  factory Consent.fromMap(Map<String, dynamic> m) => Consent(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        consentType: m['consent_type'] as String? ?? 'treatment',
        purpose: m['purpose'] as String? ?? '',
        granted: _asBool(m['granted']),
        grantedAt: m['granted_at'] as String? ?? '',
        expiresAt: m['expires_at'] as String?,
        withdrawnAt: m['withdrawn_at'] as String?,
        witnessName: m['witness_name'] as String?,
        recordedBy: m['recorded_by'] as String? ?? '',
        notes: m['notes'] as String? ?? '',
      );
}

/// Alternate and legacy identifiers. The unique `(type, value)` index is the
/// basis for duplicate detection without merging or deleting clinical rows.
class PatientIdentifier {
  final String id;
  final String patientId;
  final String identifierType;
  final String value;
  final bool verified;

  const PatientIdentifier({
    required this.id,
    required this.patientId,
    required this.identifierType,
    required this.value,
    this.verified = false,
  });

  factory PatientIdentifier.fromMap(Map<String, dynamic> m) => PatientIdentifier(
        id: m['id'] as String,
        patientId: m['patient_id'] as String,
        identifierType: m['identifier_type'] as String,
        value: m['value'] as String,
        verified: _asBool(m['verified']),
      );
}

/// A retired duplicate record that now resolves to a canonical survivor.
/// Absorbed rows are never deleted; they stay addressable by their old MRN.
class PatientAlias {
  final String id;
  final String aliasPatientId;
  final String canonicalPatientId;
  final String aliasMrn;
  final String aliasName;
  final String reason;
  final String mergedBy;
  final String mergedAt;

  const PatientAlias({
    required this.id,
    required this.aliasPatientId,
    required this.canonicalPatientId,
    this.aliasMrn = '',
    this.aliasName = '',
    this.reason = '',
    this.mergedBy = '',
    required this.mergedAt,
  });

  factory PatientAlias.fromMap(Map<String, dynamic> m) => PatientAlias(
        id: m['id'] as String,
        aliasPatientId: m['alias_patient_id'] as String,
        canonicalPatientId: m['canonical_patient_id'] as String,
        aliasMrn: m['alias_mrn'] as String? ?? '',
        aliasName: m['alias_name'] as String? ?? '',
        reason: m['reason'] as String? ?? '',
        mergedBy: m['merged_by'] as String? ?? '',
        mergedAt: m['merged_at'] as String? ?? '',
      );
}

/// Reviewer, justification and moved-row evidence for one merge.
class MergeRecord {
  final String id;
  final String survivorId;
  final String absorbedId;
  final String survivorMrn;
  final String absorbedMrn;
  final String reason;
  final String reviewer;
  final String approvedAt;
  final Map<String, int> movedCounts;

  const MergeRecord({
    required this.id,
    required this.survivorId,
    required this.absorbedId,
    this.survivorMrn = '',
    this.absorbedMrn = '',
    required this.reason,
    required this.reviewer,
    required this.approvedAt,
    this.movedCounts = const {},
  });

  factory MergeRecord.fromMap(Map<String, dynamic> m) {
    final raw = m['moved_counts'];
    var counts = <String, int>{};
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          counts = decoded.map((k, v) => MapEntry('$k', (v as num).toInt()));
        }
      } catch (_) {
        counts = const {};
      }
    }
    return MergeRecord(
      id: m['id'] as String,
      survivorId: m['survivor_id'] as String,
      absorbedId: m['absorbed_id'] as String,
      survivorMrn: m['survivor_mrn'] as String? ?? '',
      absorbedMrn: m['absorbed_mrn'] as String? ?? '',
      reason: m['reason'] as String? ?? '',
      reviewer: m['reviewer'] as String? ?? '',
      approvedAt: m['approved_at'] as String? ?? '',
      movedCounts: counts,
    );
  }

  /// Rows re-parented by this merge. `total` is a stored summary for
  /// display; exclude it when summing per-table counts.
  int get totalMoved => movedCounts.entries
      .where((e) => e.key != 'total')
      .fold(0, (sum, e) => sum + e.value);
}

/// Result of a requested, justified merge. Counts describe rows that now
/// point at the surviving patient; nothing was deleted.
class MergeOutcome {
  final String mergeId;
  final String survivorId;
  final String absorbedId;
  final Map<String, int> movedCounts;

  const MergeOutcome({
    required this.mergeId,
    required this.survivorId,
    required this.absorbedId,
    required this.movedCounts,
  });

  int get totalMoved => movedCounts.entries
      .where((e) => e.key != 'total')
      .fold(0, (sum, e) => sum + e.value);
}

/// A single entry in the patient's longitudinal chart. The UI renders this
/// as one timeline instead of disconnected module cards.
class ClinicalEvent {
  final String id;
  final String patientId;
  final String kind;
  final String title;
  final String detail;
  final String at;
  final String status;
  final bool sensitive;

  const ClinicalEvent({
    required this.id,
    required this.patientId,
    required this.kind,
    required this.title,
    required this.detail,
    required this.at,
    this.status = '',
    this.sensitive = false,
  });
}

/// An immutable, hash-chained audit event. Rows are never edited or deleted;
/// corrections are new events that reference the earlier one.
class AuditRecord {
  final String id;
  final String actorId;
  final String actorName;
  final String action;
  final String patientId;
  final String policyId;
  final bool allowed;
  final String reason;
  final String context;
  final String occurredAt;
  final int sequence;
  final String? prevHash;
  final String hash;

  const AuditRecord({
    required this.id,
    required this.actorId,
    this.actorName = '',
    required this.action,
    this.patientId = '',
    required this.policyId,
    required this.allowed,
    this.reason = '',
    this.context = '',
    required this.occurredAt,
    required this.sequence,
    this.prevHash,
    required this.hash,
  });

  String get shortHash => hash.length > 12 ? '${hash.substring(0, 12)}…' : hash;

  factory AuditRecord.fromMap(Map<String, dynamic> m) => AuditRecord(
        id: m['id'] as String,
        actorId: m['actor_id'] as String,
        actorName: m['actor_name'] as String? ?? '',
        action: m['action'] as String,
        patientId: m['patient_id'] as String? ?? m['resource'] as String? ?? '',
        policyId: m['policy_id'] as String? ?? '',
        allowed: (m['decision'] as int?) == 1,
        reason: m['reason'] as String? ?? '',
        context: m['context'] as String? ?? '',
        occurredAt: m['occurred_at'] as String,
        sequence: (m['sequence'] as int?) ?? 0,
        prevHash: m['prev_hash'] as String?,
        hash: m['hash'] as String? ?? '',
      );

  Map<String, dynamic> toPayload() => {
        'id': id,
        'sequence': sequence,
        'occurred_at': occurredAt,
        'actor_id': actorId,
        'actor_name': actorName,
        'action': action,
        'patient_id': patientId,
        'policy_id': policyId,
        'decision': allowed ? 'allow' : 'deny',
        'reason': reason,
        'context': context,
        'prev_hash': prevHash,
        'hash': hash,
      };
}


/// A pharmacy catalogue entry. Controlled items are flagged so dispensing can
/// require a witness and an entry in the controlled-drug register.
class FormularyItem {
  final String id;
  final String code;
  final String name;
  final String strength;
  final String form;
  final String unit;
  final String route;
  final String category;
  final bool controlled;
  final String status;
  final String createdBy;

  const FormularyItem({
    required this.id, required this.code, required this.name,
    this.strength = '', this.form = '', this.unit = 'tablet',
    this.route = 'oral', this.category = 'general', this.controlled = false,
    this.status = 'active', this.createdBy = '',
  });

  bool get isActive => status == 'active';
  String get label => strength.isEmpty ? name : '$name $strength';

  factory FormularyItem.fromMap(Map<String, dynamic> m) => FormularyItem(
        id: m['id'] as String,
        code: m['code'] as String? ?? '',
        name: m['name'] as String? ?? '',
        strength: m['strength'] as String? ?? '',
        form: m['form'] as String? ?? '',
        unit: m['unit'] as String? ?? 'tablet',
        route: m['route'] as String? ?? 'oral',
        category: m['category'] as String? ?? 'general',
        controlled: (m['controlled'] as int?) == 1,
        status: m['status'] as String? ?? 'active',
        createdBy: m['created_by'] as String? ?? '',
      );
}

/// A physical stock batch. FEFO dispensing selects the earliest-expiry batch
/// that still has usable stock; quarantined and exhausted batches are skipped.
class StockBatch {
  final String id;
  final String formularyId;
  final String batchNumber;
  final String expiryDate;
  final int quantityOnHand;
  final int quantityReceived;
  final double unitCost;
  final String location;
  final String status;
  final String receivedAt;
  final String receivedBy;
  final String? grnId;
  final int version;

  const StockBatch({
    required this.id, required this.formularyId, required this.batchNumber,
    required this.expiryDate, required this.quantityOnHand,
    required this.quantityReceived, this.unitCost = 0,
    this.location = 'pharmacy', this.status = 'available',
    required this.receivedAt, this.receivedBy = '', this.grnId,
    this.version = 1,
  });

  bool get isUsable => status == 'available' && quantityOnHand > 0;
  bool get isExpired {
    final d = DateTime.tryParse(expiryDate);
    return d == null || d.isBefore(DateTime.now().subtract(const Duration(days: 1)));
  }

  factory StockBatch.fromMap(Map<String, dynamic> m) => StockBatch(
        id: m['id'] as String,
        formularyId: m['formulary_id'] as String? ?? '',
        batchNumber: m['batch_number'] as String? ?? '',
        expiryDate: m['expiry_date'] as String? ?? '',
        quantityOnHand: (m['quantity_on_hand'] as int?) ?? 0,
        quantityReceived: (m['quantity_received'] as int?) ?? 0,
        unitCost: (m['unit_cost'] as num?)?.toDouble() ?? 0,
        location: m['location'] as String? ?? 'pharmacy',
        status: m['status'] as String? ?? 'available',
        receivedAt: m['received_at'] as String? ?? '',
        receivedBy: m['received_by'] as String? ?? '',
        grnId: m['grn_id'] as String?,
        version: (m['version'] as int?) ?? 1,
      );
}

/// A goods-received note: the durable intake record for one supplier delivery.
class GoodsReceipt {
  final String id;
  final String grnNumber;
  final String supplier;
  final String receivedAt;
  final String receivedBy;
  final String notes;
  final int itemCount;

  const GoodsReceipt({
    required this.id, required this.grnNumber, required this.supplier,
    required this.receivedAt, this.receivedBy = '', this.notes = '',
    this.itemCount = 0,
  });

  factory GoodsReceipt.fromMap(Map<String, dynamic> m) => GoodsReceipt(
        id: m['id'] as String,
        grnNumber: m['grn_number'] as String? ?? '',
        supplier: m['supplier'] as String? ?? '',
        receivedAt: m['received_at'] as String? ?? '',
        receivedBy: m['received_by'] as String? ?? '',
        notes: m['notes'] as String? ?? '',
        itemCount: (m['item_count'] as int?) ?? 0,
      );
}

/// A terminal dispensing record. It is never edited or silently reversed; a
/// correction is a separate, attributed stock event.
class Dispensation {
  final String id;
  final String patientId;
  final String formularyId;
  final String stockBatchId;
  final String? orderId;
  final int quantity;
  final String route;
  final String frequency;
  final int durationDays;
  final String prescriber;
  final String dispensedBy;
  final String dispensedAt;
  final String status;
  final bool controlled;
  final String notes;

  const Dispensation({
    required this.id, required this.patientId, required this.formularyId,
    required this.stockBatchId, required this.quantity,
    this.orderId, this.route = 'oral', this.frequency = '',
    this.durationDays = 0, this.prescriber = '', required this.dispensedBy,
    required this.dispensedAt, this.status = 'dispensed',
    this.controlled = false, this.notes = '',
  });

  factory Dispensation.fromMap(Map<String, dynamic> m) => Dispensation(
        id: m['id'] as String,
        patientId: m['patient_id'] as String? ?? '',
        formularyId: m['formulary_id'] as String? ?? '',
        stockBatchId: m['stock_batch_id'] as String? ?? '',
        orderId: m['order_id'] as String?,
        quantity: (m['quantity'] as int?) ?? 0,
        route: m['route'] as String? ?? 'oral',
        frequency: m['frequency'] as String? ?? '',
        durationDays: (m['duration_days'] as int?) ?? 0,
        prescriber: m['prescriber'] as String? ?? '',
        dispensedBy: m['dispensed_by'] as String? ?? '',
        dispensedAt: m['dispensed_at'] as String? ?? '',
        status: m['status'] as String? ?? 'dispensed',
        controlled: (m['controlled'] as int?) == 1,
        notes: m['notes'] as String? ?? '',
      );
}

/// Append-only stock movement. Holds the before/after quantities so a stock
/// correction is auditable without rewriting history.
class StockEvent {
  final String id;
  final String formularyId;
  final String stockBatchId;
  final String eventType;
  final int quantityBefore;
  final int quantityDelta;
  final int quantityAfter;
  final String patientId;
  final String referenceId;
  final String actor;
  final String reason;
  final String occurredAt;

  const StockEvent({
    required this.id, required this.formularyId, required this.stockBatchId,
    required this.eventType, required this.quantityBefore,
    required this.quantityDelta, required this.quantityAfter,
    this.patientId = '', this.referenceId = '', this.actor = '',
    this.reason = '', required this.occurredAt,
  });

  factory StockEvent.fromMap(Map<String, dynamic> m) => StockEvent(
        id: m['id'] as String,
        formularyId: m['formulary_id'] as String? ?? '',
        stockBatchId: m['stock_batch_id'] as String? ?? '',
        eventType: m['event_type'] as String? ?? '',
        quantityBefore: (m['quantity_before'] as int?) ?? 0,
        quantityDelta: (m['quantity_delta'] as int?) ?? 0,
        quantityAfter: (m['quantity_after'] as int?) ?? 0,
        patientId: m['patient_id'] as String? ?? '',
        referenceId: m['reference_id'] as String? ?? '',
        actor: m['actor'] as String? ?? '',
        reason: m['reason'] as String? ?? '',
        occurredAt: m['occurred_at'] as String? ?? '',
      );
}

class ControlledDrugEntry {
  final String id;
  final String dispensationId;
  final String formularyId;
  final String patientId;
  final int quantity;
  final String prescriber;
  final String witness;
  final String dispensedBy;
  final String recordedAt;

  const ControlledDrugEntry({
    required this.id, required this.dispensationId, required this.formularyId,
    required this.patientId, required this.quantity, required this.prescriber,
    this.witness = '', this.dispensedBy = '', required this.recordedAt,
  });

  factory ControlledDrugEntry.fromMap(Map<String, dynamic> m) =>
      ControlledDrugEntry(
        id: m['id'] as String,
        dispensationId: m['dispensation_id'] as String? ?? '',
        formularyId: m['formulary_id'] as String? ?? '',
        patientId: m['patient_id'] as String? ?? '',
        quantity: (m['quantity'] as int?) ?? 0,
        prescriber: m['prescriber'] as String? ?? '',
        witness: m['witness'] as String? ?? '',
        dispensedBy: m['dispensed_by'] as String? ?? '',
        recordedAt: m['recorded_at'] as String? ?? '',
      );
}

/// Joined worklist row for the pharmacy screen.
class StockView {
  final StockBatch batch;
  final String drugName;
  final String drugCode;
  final bool controlled;

  const StockView({
    required this.batch, required this.drugName,
    this.drugCode = '', this.controlled = false,
  });

  String get drugLabel => drugCode.isEmpty ? drugName : '$drugCode · $drugName';
}

class DispensationView {
  final Dispensation dispensation;
  final String drugName;
  final String patientName;
  final String mrn;

  const DispensationView({
    required this.dispensation, required this.drugName,
    this.patientName = '', this.mrn = '',
  });

  String get patientLabel => mrn.isEmpty ? patientName : '$patientName · $mrn';
}

/// A structured medication order. Status changes are append-only in
/// [MedicationOrderEvent]; the order row itself is never silently erased.
class MedicationOrder {
  final String id;
  final String patientId;
  final String? encounterId;
  final String? orderSetId;
  final String? formularyId;
  final String drugName;
  final String strength;
  final String dose;
  final String route;
  final String frequency;
  final int durationDays;
  final int quantity;
  final int refills;
  final String indication;
  final String priority;
  final String status;
  final String departmentRoute;
  final String orderedBy;
  final String orderedAt;
  final String? verifiedBy;
  final String? verifiedAt;
  final String? discontinuedAt;
  final String? discontinueReason;
  final String notes;
  final int version;

  const MedicationOrder({
    required this.id, required this.patientId, required this.drugName,
    required this.dose, required this.route, required this.orderedBy,
    required this.orderedAt, this.encounterId, this.orderSetId,
    this.formularyId, this.strength = '', this.frequency = '',
    this.durationDays = 0, this.quantity = 0, this.refills = 0,
    this.indication = '', this.priority = 'routine',
    this.status = 'pending', this.departmentRoute = 'pharmacy',
    this.verifiedBy, this.verifiedAt, this.discontinuedAt,
    this.discontinueReason, this.notes = '', this.version = 1,
  });

  bool get isActive => status == 'active';
  bool get isTerminal => const {'completed', 'discontinued', 'cancelled'}.contains(status);
  String get sig => [dose, route, frequency].where((s) => s.isNotEmpty).join(' · ');

  factory MedicationOrder.fromMap(Map<String, dynamic> m) => MedicationOrder(
        id: m['id'] as String,
        patientId: m['patient_id'] as String? ?? '',
        encounterId: m['encounter_id'] as String?,
        orderSetId: m['order_set_id'] as String?,
        formularyId: m['formulary_id'] as String?,
        drugName: m['drug_name'] as String? ?? '',
        strength: m['strength'] as String? ?? '',
        dose: m['dose'] as String? ?? '',
        route: m['route'] as String? ?? '',
        frequency: m['frequency'] as String? ?? '',
        durationDays: (m['duration_days'] as int?) ?? 0,
        quantity: (m['quantity'] as int?) ?? 0,
        refills: (m['refills'] as int?) ?? 0,
        indication: m['indication'] as String? ?? '',
        priority: m['priority'] as String? ?? 'routine',
        status: m['status'] as String? ?? 'pending',
        departmentRoute: m['department_route'] as String? ?? 'pharmacy',
        orderedBy: m['ordered_by'] as String? ?? '',
        orderedAt: m['ordered_at'] as String? ?? '',
        verifiedBy: m['verified_by'] as String?,
        verifiedAt: m['verified_at'] as String?,
        discontinuedAt: m['discontinued_at'] as String?,
        discontinueReason: m['discontinue_reason'] as String?,
        notes: m['notes'] as String? ?? '',
        version: (m['version'] as int?) ?? 1,
      );
}

class MedicationOrderEvent {
  final String id;
  final String orderId;
  final String patientId;
  final String fromStatus;
  final String toStatus;
  final String actor;
  final String reason;
  final String context;
  final String occurredAt;

  const MedicationOrderEvent({
    required this.id, required this.orderId, required this.patientId,
    required this.fromStatus, required this.toStatus, required this.actor,
    this.reason = '', this.context = '{}', required this.occurredAt,
  });

  factory MedicationOrderEvent.fromMap(Map<String, dynamic> m) =>
      MedicationOrderEvent(
        id: m['id'] as String,
        orderId: m['order_id'] as String? ?? '',
        patientId: m['patient_id'] as String? ?? '',
        fromStatus: m['from_status'] as String? ?? '',
        toStatus: m['to_status'] as String? ?? '',
        actor: m['actor'] as String? ?? '',
        reason: m['reason'] as String? ?? '',
        context: m['context'] as String? ?? '{}',
        occurredAt: m['occurred_at'] as String? ?? '',
      );
}

class OrderSet {
  final String id;
  final String code;
  final String name;
  final String category;
  final String createdBy;
  final String status;

  const OrderSet({
    required this.id, required this.code, required this.name,
    this.category = 'general', this.createdBy = '', this.status = 'active',
  });

  bool get isActive => status == 'active';

  factory OrderSet.fromMap(Map<String, dynamic> m) => OrderSet(
        id: m['id'] as String,
        code: m['code'] as String? ?? '',
        name: m['name'] as String? ?? '',
        category: m['category'] as String? ?? 'general',
        createdBy: m['created_by'] as String? ?? '',
        status: m['status'] as String? ?? 'active',
      );
}

class OrderSetItem {
  final String id;
  final String orderSetId;
  final String drugName;
  final String strength;
  final String dose;
  final String route;
  final String frequency;
  final int durationDays;
  final int sequence;

  const OrderSetItem({
    required this.id, required this.orderSetId, required this.drugName,
    required this.dose, required this.route, this.strength = '',
    this.frequency = '', this.durationDays = 0, this.sequence = 0,
  });

  factory OrderSetItem.fromMap(Map<String, dynamic> m) => OrderSetItem(
        id: m['id'] as String,
        orderSetId: m['order_set_id'] as String? ?? '',
        drugName: m['drug_name'] as String? ?? '',
        strength: m['strength'] as String? ?? '',
        dose: m['dose'] as String? ?? '',
        route: m['route'] as String? ?? '',
        frequency: m['frequency'] as String? ?? '',
        durationDays: (m['duration_days'] as int?) ?? 0,
        sequence: (m['sequence'] as int?) ?? 0,
      );
}

class InteractionRule {
  final String id;
  final String drugA;
  final String drugB;
  final String severity;
  final String description;
  final String recommendation;

  const InteractionRule({
    required this.id, required this.drugA, required this.drugB,
    this.severity = 'moderate', this.description = '',
    this.recommendation = '',
  });

  factory InteractionRule.fromMap(Map<String, dynamic> m) => InteractionRule(
        id: m['id'] as String,
        drugA: m['drug_a'] as String? ?? '',
        drugB: m['drug_b'] as String? ?? '',
        severity: m['severity'] as String? ?? 'moderate',
        description: m['description'] as String? ?? '',
        recommendation: m['recommendation'] as String? ?? '',
      );
}

class MedicationOrderView {
  final MedicationOrder order;
  final String patientName;
  final String mrn;

  const MedicationOrderView({
    required this.order, this.patientName = '', this.mrn = '',
  });

  String get patientLabel => mrn.isEmpty ? patientName : '$patientName · $mrn';
}

/// A withheld or refused dose. Never deleted: the clinical fact that a dose
/// was not given must survive audit and handover.
class NursingDoseEvent {
  final String id;
  final String patientId;
  final String? administrationId;
  final String drugName;
  final String action;
  final String reason;
  final String witness;
  final String actor;
  final String occurredAt;

  const NursingDoseEvent({
    required this.id, required this.patientId, required this.drugName,
    required this.action, required this.reason, required this.actor,
    required this.occurredAt, this.administrationId, this.witness = '',
  });

  factory NursingDoseEvent.fromMap(Map<String, dynamic> m) => NursingDoseEvent(
        id: m['id'] as String,
        patientId: m['patient_id'] as String? ?? '',
        administrationId: m['administration_id'] as String?,
        drugName: m['drug_name'] as String? ?? '',
        action: m['action'] as String? ?? '',
        reason: m['reason'] as String? ?? '',
        witness: m['witness'] as String? ?? '',
        actor: m['actor'] as String? ?? '',
        occurredAt: m['occurred_at'] as String? ?? '',
      );
}

/// An IV therapy record with an explicit running/stopped state.
class IvRecord {
  final String id;
  final String patientId;
  final String solution;
  final String additive;
  final double rateMlPerHour;
  final String site;
  final String startedAt;
  final String status;
  final String? stoppedAt;
  final String? stoppedBy;
  final String? stopReason;
  final String startedBy;
  final String notes;

  const IvRecord({
    required this.id, required this.patientId, required this.solution,
    required this.startedAt, required this.startedBy,
    this.additive = '', this.rateMlPerHour = 0, this.site = '',
    this.status = 'running', this.stoppedAt, this.stoppedBy,
    this.stopReason, this.notes = '',
  });

  bool get isRunning => status == 'running';

  factory IvRecord.fromMap(Map<String, dynamic> m) => IvRecord(
        id: m['id'] as String,
        patientId: m['patient_id'] as String? ?? '',
        solution: m['solution'] as String? ?? '',
        additive: m['additive'] as String? ?? '',
        rateMlPerHour: (m['rate_ml_per_hour'] as num?)?.toDouble() ?? 0,
        site: m['site'] as String? ?? '',
        startedAt: m['started_at'] as String? ?? '',
        status: m['status'] as String? ?? 'running',
        stoppedAt: m['stopped_at'] as String?,
        stoppedBy: m['stopped_by'] as String?,
        stopReason: m['stop_reason'] as String?,
        startedBy: m['started_by'] as String? ?? '',
        notes: m['notes'] as String? ?? '',
      );
}

/// A signed nursing note. Drafts can be edited; signed notes are immutable
/// and can only be linked to by a reasoned amendment.
class NursingNote {
  final String id;
  final String patientId;
  final String noteType;
  final String assessment;
  final String intervention;
  final String response;
  final String status;
  final String authoredBy;
  final String authoredAt;
  final String? signedBy;
  final String? signedAt;
  final String? amendmentOf;
  final String? amendmentReason;

  const NursingNote({
    required this.id, required this.patientId, required this.authoredBy,
    required this.authoredAt, this.noteType = 'progress',
    this.assessment = '', this.intervention = '', this.response = '',
    this.status = 'draft', this.signedBy, this.signedAt,
    this.amendmentOf, this.amendmentReason,
  });

  bool get isSigned => status == 'signed';

  factory NursingNote.fromMap(Map<String, dynamic> m) => NursingNote(
        id: m['id'] as String,
        patientId: m['patient_id'] as String? ?? '',
        noteType: m['note_type'] as String? ?? 'progress',
        assessment: m['assessment'] as String? ?? '',
        intervention: m['intervention'] as String? ?? '',
        response: m['response'] as String? ?? '',
        status: m['status'] as String? ?? 'draft',
        authoredBy: m['authored_by'] as String? ?? '',
        authoredAt: m['authored_at'] as String? ?? '',
        signedBy: m['signed_by'] as String?,
        signedAt: m['signed_at'] as String?,
        amendmentOf: m['amendment_of'] as String?,
        amendmentReason: m['amendment_reason'] as String?,
      );
}

/// A shift handover with explicit acknowledgement.
class ShiftHandover {
  final String id;
  final String patientId;
  final String shift;
  final String handoverFrom;
  final String handoverTo;
  final String summary;
  final String pendingTasks;
  final String risks;
  final String status;
  final String? acknowledgedBy;
  final String? acknowledgedAt;
  final String createdBy;
  final String createdAt;

  const ShiftHandover({
    required this.id, required this.patientId, required this.shift,
    required this.handoverFrom, required this.summary, required this.createdBy,
    required this.createdAt, this.handoverTo = '', this.pendingTasks = '',
    this.risks = '', this.status = 'open', this.acknowledgedBy,
    this.acknowledgedAt,
  });

  bool get isAcknowledged => status == 'acknowledged';

  factory ShiftHandover.fromMap(Map<String, dynamic> m) => ShiftHandover(
        id: m['id'] as String,
        patientId: m['patient_id'] as String? ?? '',
        shift: m['shift'] as String? ?? '',
        handoverFrom: m['handover_from'] as String? ?? '',
        handoverTo: m['handover_to'] as String? ?? '',
        summary: m['summary'] as String? ?? '',
        pendingTasks: m['pending_tasks'] as String? ?? '',
        risks: m['risks'] as String? ?? '',
        status: m['status'] as String? ?? 'open',
        acknowledgedBy: m['acknowledged_by'] as String?,
        acknowledgedAt: m['acknowledged_at'] as String?,
        createdBy: m['created_by'] as String? ?? '',
        createdAt: m['created_at'] as String? ?? '',
      );
}

/// A structured risk assessment (falls, pressure, VTE, nutrition).
class RiskAssessment {
  final String id;
  final String patientId;
  final String assessmentType;
  final int score;
  final String category;
  final String findings;
  final String actions;
  final String assessedBy;
  final String assessedAt;
  final String? nextReviewAt;

  const RiskAssessment({
    required this.id, required this.patientId, required this.assessmentType,
    required this.score, required this.assessedBy, required this.assessedAt,
    this.category = '', this.findings = '', this.actions = '',
    this.nextReviewAt,
  });

  factory RiskAssessment.fromMap(Map<String, dynamic> m) => RiskAssessment(
        id: m['id'] as String,
        patientId: m['patient_id'] as String? ?? '',
        assessmentType: m['assessment_type'] as String? ?? '',
        score: (m['score'] as int?) ?? 0,
        category: m['category'] as String? ?? '',
        findings: m['findings'] as String? ?? '',
        actions: m['actions'] as String? ?? '',
        assessedBy: m['assessed_by'] as String? ?? '',
        assessedAt: m['assessed_at'] as String? ?? '',
        nextReviewAt: m['next_review_at'] as String?,
      );
}

/// One fluid-balance entry. Net balance is derived, never stored.
class FluidBalanceEntry {
  final String id;
  final String patientId;
  final int intakeMl;
  final int outputMl;
  final String fluidType;
  final String route;
  final String balanceNote;
  final String recordedBy;
  final String recordedAt;

  const FluidBalanceEntry({
    required this.id, required this.patientId, required this.recordedBy,
    required this.recordedAt, this.intakeMl = 0, this.outputMl = 0,
    this.fluidType = '', this.route = 'oral', this.balanceNote = '',
  });

  int get netMl => intakeMl - outputMl;

  factory FluidBalanceEntry.fromMap(Map<String, dynamic> m) => FluidBalanceEntry(
        id: m['id'] as String,
        patientId: m['patient_id'] as String? ?? '',
        intakeMl: (m['intake_ml'] as int?) ?? 0,
        outputMl: (m['output_ml'] as int?) ?? 0,
        fluidType: m['fluid_type'] as String? ?? '',
        route: m['route'] as String? ?? 'oral',
        balanceNote: m['balance_note'] as String? ?? '',
        recordedBy: m['recorded_by'] as String? ?? '',
        recordedAt: m['recorded_at'] as String? ?? '',
      );
}

class NursingView {
  final Patient patient;
  final int runningIv;
  final int openHandovers;
  final int netFluid;
  final int highRisks;

  const NursingView({
    required this.patient, this.runningIv = 0, this.openHandovers = 0,
    this.netFluid = 0, this.highRisks = 0,
  });
}


/// A saved report definition. Built-in definitions are seeded; custom ones can
/// be added by authorised users. Runs are immutable snapshots.
class ReportDefinition {
  final String id;
  final String code;
  final String name;
  final String kind;
  final String description;
  final String status;
  final String createdBy;

  const ReportDefinition({
    required this.id, required this.code, required this.name,
    this.kind = 'operational', this.description = '', this.status = 'active',
    this.createdBy = '',
  });

  bool get isActive => status == 'active';

  factory ReportDefinition.fromMap(Map<String, dynamic> m) => ReportDefinition(
        id: m['id'] as String,
        code: m['code'] as String? ?? '',
        name: m['name'] as String? ?? '',
        kind: m['kind'] as String? ?? 'operational',
        description: m['description'] as String? ?? '',
        status: m['status'] as String? ?? 'active',
        createdBy: m['created_by'] as String? ?? '',
      );
}

/// An immutable generated report snapshot. The JSON is stored verbatim so a
/// report can be re-read and exported later without changing with live data.
class ReportRun {
  final String id;
  final String? definitionId;
  final String reportCode;
  final String title;
  final String periodFrom;
  final String periodTo;
  final String resultJson;
  final String summary;
  final String generatedBy;
  final String generatedAt;

  const ReportRun({
    required this.id, required this.reportCode, required this.title,
    required this.periodFrom, required this.periodTo,
    required this.resultJson, required this.summary,
    required this.generatedBy, required this.generatedAt,
    this.definitionId,
  });

  Map<String, dynamic> get result =>
      (jsonDecode(resultJson) as Map).cast<String, dynamic>();

  factory ReportRun.fromMap(Map<String, dynamic> m) => ReportRun(
        id: m['id'] as String,
        definitionId: m['definition_id'] as String?,
        reportCode: m['report_code'] as String? ?? '',
        title: m['title'] as String? ?? '',
        periodFrom: m['period_from'] as String? ?? '',
        periodTo: m['period_to'] as String? ?? '',
        resultJson: m['result_json'] as String? ?? '{}',
        summary: m['summary'] as String? ?? '',
        generatedBy: m['generated_by'] as String? ?? '',
        generatedAt: m['generated_at'] as String? ?? '',
      );
}

/// An audit row for a FHIR or DHIS2 export. The exported payload is not
/// stored here, only its digest and size.
class ExportEvent {
  final String id;
  final String format;
  final String subject;
  final int resourceCount;
  final String payloadSha256;
  final String exportedBy;
  final String exportedAt;

  const ExportEvent({
    required this.id, required this.format, required this.exportedAt,
    required this.exportedBy, this.subject = '', this.resourceCount = 0,
    this.payloadSha256 = '',
  });

  factory ExportEvent.fromMap(Map<String, dynamic> m) => ExportEvent(
        id: m['id'] as String,
        format: m['format'] as String? ?? '',
        subject: m['subject'] as String? ?? '',
        resourceCount: (m['resource_count'] as int?) ?? 0,
        payloadSha256: m['payload_sha256'] as String? ?? '',
        exportedBy: m['exported_by'] as String? ?? '',
        exportedAt: m['exported_at'] as String? ?? '',
      );
}

/// Domain models for procurement and finance depth.
library;

class Supplier {
  final String id;
  final String code;
  final String name;
  final String? contact;
  final String? phone;
  final String status;

  const Supplier({
    required this.id,
    required this.code,
    required this.name,
    this.contact,
    this.phone,
    this.status = 'active',
  });

  factory Supplier.fromRow(Map<String, Object?> row) => Supplier(
        id: row['id']! as String,
        code: row['code'] as String,
        name: row['name'] as String,
        contact: row['contact'] as String?,
        phone: row['phone'] as String?,
        status: row['status'] as String? ?? 'active',
      );
}

class CostCentre {
  final String id;
  final String code;
  final String name;
  final String? departmentId;

  const CostCentre({
    required this.id,
    required this.code,
    required this.name,
    this.departmentId,
  });

  factory CostCentre.fromRow(Map<String, Object?> row) => CostCentre(
        id: row['id']! as String,
        code: row['code'] as String,
        name: row['name'] as String,
        departmentId: row['department_id'] as String?,
      );
}

class PurchaseRequisition {
  final String id;
  final String? departmentId;
  final String? unitId;
  final String? costCentreId;
  final String title;
  final String justification;
  final double estimatedCost;
  final String status;
  final String requestedBy;
  final String? approvedBy;
  final String? rejectionReason;

  const PurchaseRequisition({
    required this.id,
    this.departmentId,
    this.unitId,
    this.costCentreId,
    required this.title,
    required this.justification,
    required this.estimatedCost,
    required this.status,
    required this.requestedBy,
    this.approvedBy,
    this.rejectionReason,
  });

  factory PurchaseRequisition.fromRow(Map<String, Object?> row) =>
      PurchaseRequisition(
        id: row['id']! as String,
        departmentId: row['department_id'] as String?,
        unitId: row['unit_id'] as String?,
        costCentreId: row['cost_centre_id'] as String?,
        title: row['title'] as String,
        justification: row['justification'] as String? ?? '',
        estimatedCost: (row['estimated_cost'] as num?)?.toDouble() ?? 0,
        status: row['status'] as String? ?? 'draft',
        requestedBy: row['requested_by'] as String,
        approvedBy: row['approved_by'] as String?,
        rejectionReason: row['rejection_reason'] as String?,
      );
}

class PurchaseOrder {
  final String id;
  final String requisitionId;
  final String supplierId;
  final String poNumber;
  final String status;
  final double totalAmount;
  final String? issuedBy;
  final String? grnId;

  const PurchaseOrder({
    required this.id,
    required this.requisitionId,
    required this.supplierId,
    required this.poNumber,
    required this.status,
    required this.totalAmount,
    this.issuedBy,
    this.grnId,
  });

  factory PurchaseOrder.fromRow(Map<String, Object?> row) => PurchaseOrder(
        id: row['id']! as String,
        requisitionId: row['requisition_id'] as String,
        supplierId: row['supplier_id'] as String,
        poNumber: row['po_number'] as String,
        status: row['status'] as String? ?? 'draft',
        totalAmount: (row['total_amount'] as num?)?.toDouble() ?? 0,
        issuedBy: row['issued_by'] as String?,
        grnId: row['grn_id'] as String?,
      );
}

class JournalEntry {
  final String id;
  final String reference;
  final String description;
  final String entryDate;
  final String status;
  final String createdBy;

  const JournalEntry({
    required this.id,
    required this.reference,
    required this.description,
    required this.entryDate,
    required this.status,
    required this.createdBy,
  });

  factory JournalEntry.fromRow(Map<String, Object?> row) => JournalEntry(
        id: row['id']! as String,
        reference: row['reference'] as String,
        description: row['description'] as String? ?? '',
        entryDate: row['entry_date'] as String,
        status: row['status'] as String? ?? 'draft',
        createdBy: row['created_by'] as String,
      );
}

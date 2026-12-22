import 'package:sqflite/sqflite.dart';

import '../domain/supply.dart';
import 'app_database.dart';
import 'organisation_repository.dart';

/// Procurement and finance workflow. Requisitions are approved by a named
/// authority, purchase orders are issued to suppliers, and receipt posts a
/// balanced journal entry into the existing ledger tables.
class SupplyRepository {
  final AppDatabase _db = AppDatabase();
  Future<Database> get _database => _db.database;
  String _now() => DateTime.now().toIso8601String();
  String get _org => OrganisationRepository.defaultOrgId;
  String get _fac => OrganisationRepository.defaultFacilityId;

  Future<void> ensureSeed() async {
    await OrganisationRepository().ensureSeed();
    final db = await _database;
    final now = _now();
    final existing = await db.rawQuery(
      'SELECT COUNT(*) AS n FROM suppliers WHERE org_id = ?', [_org]);
    if (((existing.first['n'] as int?) ?? 0) > 0) return;

    final batch = db.batch();
    for (final s in _suppliers) {
      batch.insert('suppliers', {
        'id': s[0], 'org_id': _org, 'facility_id': _fac, 'code': s[1],
        'name': s[2], 'contact': s[3], 'phone': s[4],
        'created_at': now, 'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    for (final c in _costCentres) {
      batch.insert('cost_centres', {
        'id': c[0], 'org_id': _org, 'facility_id': _fac, 'code': c[1],
        'name': c[2], 'department_id': c[3],
        'created_at': now, 'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    for (final a in _accounts) {
      batch.insert('chart_of_accounts', {
        'id': a[0], 'org_id': _org, 'code': a[1], 'name': a[2],
        'account_type': a[3], 'created_at': now, 'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    batch.insert('stores', {
      'id': 'store-main', 'org_id': _org, 'facility_id': _fac,
      'code': 'MAIN-STORE', 'name': 'Central Medical Store',
      'store_type': 'medical', 'manager_id': 'EMP-00190',
      'created_at': now, 'updated_at': now,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    for (final r in _requisitions) {
      batch.insert('purchase_requisitions', {
        'id': r[0], 'org_id': _org, 'facility_id': _fac,
        'department_id': r[1], 'unit_id': r[2], 'cost_centre_id': r[3],
        'title': r[4], 'justification': r[5], 'estimated_cost': r[6],
        'status': r[7], 'requested_by': r[8], 'approved_by': r[9],
        'approved_at': r[7] == 'approved' ? now : null,
        'created_at': now, 'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    for (final i in _requisitionItems) {
      batch.insert('requisition_items', {
        'id': i[0], 'org_id': _org, 'requisition_id': i[1],
        'item_name': i[2], 'quantity': i[3], 'unit': i[4],
        'estimated_unit_cost': i[5],
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    for (final p in _orders) {
      batch.insert('purchase_orders', {
        'id': p[0], 'org_id': _org, 'facility_id': _fac,
        'requisition_id': p[1], 'supplier_id': p[2], 'po_number': p[3],
        'status': p[4], 'total_amount': p[5], 'issued_by': p[6],
        'issued_at': p[4] == 'issued' ? now : null,
        'created_at': now, 'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await batch.commit(noResult: true);
  }

  Future<List<Supplier>> suppliers() async {
    final db = await _database;
    final rows = await db.query('suppliers',
        where: 'org_id = ? AND facility_id = ? AND status = ?',
        whereArgs: [_org, _fac, 'active'], orderBy: 'name');
    return rows.map(Supplier.fromRow).toList();
  }

  Future<List<CostCentre>> costCentres() async {
    final db = await _database;
    final rows = await db.query('cost_centres',
        where: 'org_id = ? AND facility_id = ? AND status = ?',
        whereArgs: [_org, _fac, 'active'], orderBy: 'code');
    return rows.map(CostCentre.fromRow).toList();
  }

  Future<List<PurchaseRequisition>> requisitions() async {
    final db = await _database;
    final rows = await db.query('purchase_requisitions',
        where: 'org_id = ? AND facility_id = ?',
        whereArgs: [_org, _fac], orderBy: 'created_at DESC');
    return rows.map(PurchaseRequisition.fromRow).toList();
  }

  Future<List<PurchaseOrder>> purchaseOrders() async {
    final db = await _database;
    final rows = await db.query('purchase_orders',
        where: 'org_id = ? AND facility_id = ?',
        whereArgs: [_org, _fac], orderBy: 'po_number');
    return rows.map(PurchaseOrder.fromRow).toList();
  }

  Future<List<JournalEntry>> journalEntries() async {
    final db = await _database;
    final rows = await db.query('journal_entries',
        where: 'org_id = ? AND facility_id = ?',
        whereArgs: [_org, _fac], orderBy: 'entry_date DESC');
    return rows.map(JournalEntry.fromRow).toList();
  }

  Future<List<Map<String, Object?>>> itemsFor(String requisitionId) async {
    final db = await _database;
    return db.query('requisition_items',
        where: 'org_id = ? AND requisition_id = ?',
        whereArgs: [_org, requisitionId], orderBy: 'item_name');
  }

  Future<String?> submitRequisition(String id, String actor) async {
    final db = await _database;
    final changed = await db.update(
      'purchase_requisitions',
      {'status': 'submitted', 'updated_at': _now()},
      where: 'org_id = ? AND facility_id = ? AND id = ? AND status = ?',
      whereArgs: [_org, _fac, id, 'draft'],
    );
    return changed == 0 ? 'Only a draft can be submitted' : null;
  }

  Future<String?> decideRequisition({
    required String id,
    required bool approve,
    required String actor,
    String reason = '',
  }) async {
    if (!approve && reason.trim().isEmpty) {
      return 'A rejection reason is required';
    }
    final db = await _database;
    final rows = await db.query('purchase_requisitions',
        where: 'org_id = ? AND facility_id = ? AND id = ?',
        whereArgs: [_org, _fac, id], limit: 1);
    if (rows.isEmpty) return 'Requisition not found';
    if (rows.first['status'] != 'submitted') {
      return 'Only a submitted requisition can be decided';
    }
    final now = _now();
    await db.update('purchase_requisitions', {
      'status': approve ? 'approved' : 'rejected',
      'approved_by': actor,
      'approved_at': approve ? now : null,
      'rejection_reason': approve ? null : reason.trim(),
      'updated_at': now,
    }, where: 'id = ?', whereArgs: [id]);
    return null;
  }

  Future<String> createPurchaseOrder({
    required String requisitionId,
    required String supplierId,
    required String actor,
  }) async {
    final db = await _database;
    final requisition = (await db.query('purchase_requisitions',
        where: 'org_id = ? AND facility_id = ? AND id = ? AND status = ?',
        whereArgs: [_org, _fac, requisitionId, 'approved'], limit: 1));
    if (requisition.isEmpty) {
      throw StateError('Only an approved requisition can be ordered');
    }
    final id = 'po-${DateTime.now().microsecondsSinceEpoch}';
    final now = _now();
    final amount = (requisition.first['estimated_cost'] as num?)?.toDouble() ?? 0;
    await db.transaction((txn) async {
      await txn.insert('purchase_orders', {
        'id': id, 'org_id': _org, 'facility_id': _fac,
        'requisition_id': requisitionId, 'supplier_id': supplierId,
        'po_number': 'PO-${DateTime.now().millisecondsSinceEpoch}',
        'status': 'issued', 'total_amount': amount,
        'issued_by': actor, 'issued_at': now,
        'created_at': now, 'updated_at': now,
      });
      final items = await txn.query('requisition_items',
          where: 'org_id = ? AND requisition_id = ?',
          whereArgs: [_org, requisitionId]);
      for (final item in items) {
        await txn.insert('purchase_order_lines', {
          'id': 'pol-${DateTime.now().microsecondsSinceEpoch}-${item['id']}',
          'org_id': _org, 'po_id': id,
          'item_name': item['item_name'] as String,
          'quantity': item['quantity'] as int,
          'unit_cost': item['estimated_unit_cost'] as num,
        });
      }
      await txn.update('purchase_requisitions',
          {'status': 'ordered', 'updated_at': now},
          where: 'id = ?', whereArgs: [requisitionId]);
    });
    return id;
  }

  /// Receiving goods creates a GRN in the existing pharmacy tables and posts
  /// a balanced journal entry. Both happen in one transaction.
  Future<String?> receiveOrder(String poId, String actor) async {
    final db = await _database;
    final rows = await db.query('purchase_orders',
        where: 'org_id = ? AND facility_id = ? AND id = ?',
        whereArgs: [_org, _fac, poId], limit: 1);
    if (rows.isEmpty) return 'Purchase order not found';
    final order = rows.first;
    if (order['status'] != 'issued') return 'Only an issued order can be received';
    final supplier = (await db.query('suppliers',
        where: 'org_id = ? AND id = ?',
        whereArgs: [_org, order['supplier_id'] as String], limit: 1));
    final supplierName =
        supplier.isEmpty ? 'Unknown supplier' : supplier.first['name'] as String;
    final amount = (order['total_amount'] as num?)?.toDouble() ?? 0;
    final now = _now();
    final grnId = 'grn-${DateTime.now().microsecondsSinceEpoch}';
    final jeId = 'je-${DateTime.now().microsecondsSinceEpoch}';

    await db.transaction((txn) async {
      await txn.insert('goods_receipts', {
        'id': grnId, 'org_id': _org,
        'grn_number': 'GRN-${DateTime.now().millisecondsSinceEpoch}',
        'supplier': supplierName, 'received_at': now, 'received_by': actor,
        'notes': 'Purchase order ${order['po_number']}',
        'item_count': (order['total_amount'] as num?) == null ? 0 : 1,
        'created_at': now, 'updated_at': now,
      });
      await txn.update('purchase_orders', {
        'status': 'received', 'grn_id': grnId, 'updated_at': now,
      }, where: 'id = ?', whereArgs: [poId]);
      await txn.insert('journal_entries', {
        'id': jeId, 'org_id': _org, 'facility_id': _fac,
        'reference': order['po_number'] as String,
        'description': 'Goods received · $supplierName',
        'entry_date': now.substring(0, 10), 'status': 'posted',
        'created_by': actor, 'posted_at': now,
        'created_at': now, 'updated_at': now,
      });
      await txn.insert('journal_entry_lines', {
        'id': 'jel-${DateTime.now().microsecondsSinceEpoch}-d',
        'org_id': _org, 'journal_entry_id': jeId,
        'account_code': '1500', 'debit': amount, 'credit': 0,
      });
      await txn.insert('journal_entry_lines', {
        'id': 'jel-${DateTime.now().microsecondsSinceEpoch}-c',
        'org_id': _org, 'journal_entry_id': jeId,
        'account_code': '2100', 'debit': 0, 'credit': amount,
      });
    });
    return null;
  }

  static const _suppliers = [
    ['sup-001', 'SUP-01', 'Kumasi Medical Supplies', 'Mr. Yaw Adjei', '024 500 1100'],
    ['sup-002', 'SUP-02', 'Ghana Pharma Distributors', 'Ms. Efua Nkrumah', '030 220 4410'],
    ['sup-003', 'SUP-03', 'Accra Surgical Equipment', 'Mr. Kojo Mensah', '030 277 9081'],
  ];

  static const _costCentres = [
    ['cc-nursing', 'CC-NUR', 'Nursing Services', 'dep-nursing'],
    ['cc-medicine', 'CC-MED', 'Medical Services', 'dep-medicine'],
    ['cc-lab', 'CC-LAB', 'Laboratory', 'dep-support'],
    ['cc-pharm', 'CC-PHA', 'Pharmacy', 'dep-support'],
    ['cc-estates', 'CC-EST', 'Estates & Operations', 'dep-estates'],
  ];

  static const _accounts = [
    ['ac-1500', '1500', 'Stores Inventory', 'asset'],
    ['ac-2100', '2100', 'Accounts Payable', 'liability'],
    ['ac-4000', '4000', 'Service Revenue', 'revenue'],
    ['ac-5000', '5000', 'Operating Expenses', 'expense'],
  ];

  static const _requisitions = [
    ['req-001', 'dep-support', 'unit-pharm', 'cc-pharm', 'IV fluids restock', 'Low stock in pharmacy', 840.0, 'submitted', 'EMP-00190', null],
    ['req-002', 'dep-nursing', 'unit-fmw', 'cc-nursing', 'Ward linen replacement', 'Damaged linen after overflow', 1250.0, 'approved', 'EMP-00045', 'EMP-00201'],
    ['req-003', 'dep-estates', 'unit-estates', 'cc-estates', 'Generator service', 'Preventive maintenance due', 2100.0, 'draft', 'EMP-00185', null],
  ];

  static const _requisitionItems = [
    ['ri-001', 'req-001', 'Normal saline 1L', 40, 'bottle', 12.0],
    ['ri-002', 'req-001', 'Dextrose 5% 1L', 30, 'bottle', 12.0],
    ['ri-003', 'req-002', 'Bed linen sets', 25, 'set', 50.0],
  ];

  static const _orders = [
    ['po-001', 'req-002', 'sup-001', 'PO-2026-0001', 'issued', 1250.0, 'EMP-00201'],
  ];
}

import 'package:sqflite/sqflite.dart';

import 'app_database.dart';
import 'organisation_repository.dart';

/// A journal entry with its debit/credit totals already aggregated, so the
/// screen never has to touch SQL or recompute a balance.
class LedgerEntry {
  final String id;
  final String reference;
  final String description;
  final String entryDate;
  final String status;
  final String createdBy;
  final String? postedAt;
  final double debitTotal;
  final double creditTotal;

  const LedgerEntry({
    required this.id,
    required this.reference,
    required this.description,
    required this.entryDate,
    required this.status,
    required this.createdBy,
    this.postedAt,
    required this.debitTotal,
    required this.creditTotal,
  });

  bool get isBalanced => (debitTotal - creditTotal).abs() < 0.005;

  factory LedgerEntry.fromRow(Map<String, Object?> row) => LedgerEntry(
    id: row['id']! as String,
    reference: row['reference'] as String? ?? '',
    description: row['description'] as String? ?? '',
    entryDate: row['entry_date'] as String? ?? '',
    status: row['status'] as String? ?? 'draft',
    createdBy: row['created_by'] as String? ?? '',
    postedAt: row['posted_at'] as String?,
    debitTotal: (row['debit_total'] as num?)?.toDouble() ?? 0,
    creditTotal: (row['credit_total'] as num?)?.toDouble() ?? 0,
  );
}

/// One charge captured at the point of care and not yet posted to the ledger.
class FinanceCharge {
  final String id;
  final String patientId;
  final String serviceCode;
  final String serviceName;
  final String category;
  final double amount;
  final String? capturedBy;
  final String createdAt;

  const FinanceCharge({
    required this.id,
    required this.patientId,
    required this.serviceCode,
    required this.serviceName,
    required this.category,
    required this.amount,
    this.capturedBy,
    required this.createdAt,
  });

  factory FinanceCharge.fromRow(Map<String, Object?> row) => FinanceCharge(
    id: row['id']! as String,
    patientId: row['patient_id'] as String? ?? '',
    serviceCode: row['service_code'] as String? ?? '',
    serviceName: row['service_name'] as String? ?? '',
    category: row['category'] as String? ?? 'service',
    amount: (row['amount'] as num?)?.toDouble() ?? 0,
    capturedBy: row['captured_by'] as String?,
    createdAt: row['created_at'] as String? ?? '',
  );
}

/// Reconciliation of an NHIA/NHIS claim against the charges actually captured
/// for it. The approved amount is read-only: this repository never writes it.
class ClaimReconciliation {
  final String claimId;
  final String claimNumber;
  final String scheme;
  final String patientId;
  final String status;
  final String currency;
  final String? rejectionReason;
  final int chargeCount;
  final double capturedAmount;
  final double? approvedAmount;

  const ClaimReconciliation({
    required this.claimId,
    required this.claimNumber,
    required this.scheme,
    required this.patientId,
    required this.status,
    required this.currency,
    this.rejectionReason,
    required this.chargeCount,
    required this.capturedAmount,
    this.approvedAmount,
  });

  /// Captured minus approved. Positive means the payer approved less than was
  /// captured (a shortfall to be written off); negative means an uplift.
  /// Null when no approval decision has been recorded yet.
  double? get variance =>
      approvedAmount == null ? null : capturedAmount - approvedAmount!;

  bool get isRejected => status == 'rejected';

  factory ClaimReconciliation.fromRow(Map<String, Object?> row) =>
      ClaimReconciliation(
        claimId: row['id']! as String,
        claimNumber: row['claim_number'] as String? ?? '',
        scheme: row['scheme'] as String? ?? '',
        patientId: row['patient_id'] as String? ?? '',
        status: row['status'] as String? ?? 'draft',
        currency: row['currency'] as String? ?? 'GHS',
        rejectionReason: row['rejection_reason'] as String?,
        chargeCount: (row['charge_count'] as int?) ?? 0,
        capturedAmount: (row['captured_amount'] as num?)?.toDouble() ?? 0,
        approvedAmount: (row['approved_amount'] as num?)?.toDouble(),
      );
}

/// A point-in-time finance snapshot built from real rows.
class FinanceSummary {
  final String date;
  final int capturedCharges;
  final double capturedAmount;
  final int postedEntries;
  final double postedAmount;
  final int outstandingClaims;
  final double outstandingClaimsAmount;
  final int receivedPayments;
  final double paymentsReceived;
  final int rejectedClaims;

  const FinanceSummary({
    required this.date,
    required this.capturedCharges,
    required this.capturedAmount,
    required this.postedEntries,
    required this.postedAmount,
    required this.outstandingClaims,
    required this.outstandingClaimsAmount,
    required this.receivedPayments,
    required this.paymentsReceived,
    required this.rejectedClaims,
  });

  factory FinanceSummary.fromRows({
    required String date,
    required Map<String, Object?> chargeRow,
    required Map<String, Object?> journalRow,
    required Map<String, Object?> claimRow,
    required Map<String, Object?> paymentRow,
  }) => FinanceSummary(
    date: date,
    capturedCharges: (chargeRow['n'] as int?) ?? 0,
    capturedAmount: (chargeRow['total'] as num?)?.toDouble() ?? 0,
    postedEntries: (journalRow['n'] as int?) ?? 0,
    postedAmount: (journalRow['total'] as num?)?.toDouble() ?? 0,
    outstandingClaims: (claimRow['n'] as int?) ?? 0,
    outstandingClaimsAmount: (claimRow['total'] as num?)?.toDouble() ?? 0,
    receivedPayments: (paymentRow['n'] as int?) ?? 0,
    paymentsReceived: (paymentRow['total'] as num?)?.toDouble() ?? 0,
    rejectedClaims: (claimRow['rejected'] as int?) ?? 0,
  );
}

/// Connects clinical charge capture to the double-entry ledger and NHIS
/// claims. All reads are scoped to the default org/facility.
///
/// SQL lives only in this file; screens consume the typed snapshots above.
class FinanceRepository {
  final AppDatabase _db = AppDatabase();
  Future<Database> get _database => _db.database;
  String _now() => DateTime.now().toIso8601String();

  static const String orgId = OrganisationRepository.defaultOrgId;
  static const String facilityId = OrganisationRepository.defaultFacilityId;
  static const String postJournalAction = 'postJournal';

  /// Charge category -> (debit account, credit account). This is a facility
  /// management ledger over the four seeded accounts, not a statutory AR
  /// ledger: the debit side carries the revenue/expense line and the credit
  /// side is the control against which settlement is tracked.
  ///
  ///   pharmacy / lab / bed:
  ///     Dr 5000 Operating Expenses, Cr 1500 Stores Inventory
  ///     (stock consumed by care is relieved from inventory and recognised
  ///      as an operating expense in the period of capture)
  ///   consultation / imaging / service / anything else:
  ///     Dr 4000 Service Revenue, Cr 2100 Accounts Payable
  ///     (professional service line recognised against the settlement
  ///      control used by the payer)
  ///
  /// Every entry is therefore balanced by construction and each charge keeps
  /// its own named actor and journal reference.
  static const Map<String, (String, String)> _categoryAccounts = {
    'pharmacy': ('5000', '1500'),
    'drug': ('5000', '1500'),
    'lab': ('5000', '1500'),
    'bed': ('5000', '1500'),
    'consultation': ('4000', '2100'),
    'imaging': ('4000', '2100'),
    'service': ('4000', '2100'),
  };
  static const (String, String) _defaultAccounts = ('4000', '2100');

  static const List<(String, String, String, String)> _accounts = [
    ('ac-1500', '1500', 'Stores Inventory', 'asset'),
    ('ac-2100', '2100', 'Accounts Payable', 'liability'),
    ('ac-4000', '4000', 'Service Revenue', 'revenue'),
    ('ac-5000', '5000', 'Operating Expenses', 'expense'),
  ];

  /// Idempotent. Creates the durable posting marker table and ensures the four
  /// seeded accounts exist without overwriting any facility edit or adding a
  /// duplicate code. Safe to call before every operation.
  Future<void> ensureSchema() async {
    final db = await _database;
    await db.execute('''
      CREATE TABLE IF NOT EXISTS charge_postings (
        charge_id TEXT PRIMARY KEY,
        journal_entry_id TEXT NOT NULL,
        posted_at TEXT NOT NULL
      )
    ''');
    final rows = await db.rawQuery(
      'SELECT code FROM chart_of_accounts WHERE org_id = ?',
      [orgId],
    );
    final codes = rows.map((r) => r['code'] as String).toSet();
    final missing = _accounts.where((a) => !codes.contains(a.$2)).toList();
    if (missing.isEmpty) return;
    final now = _now();
    final batch = db.batch();
    for (final a in missing) {
      batch.insert('chart_of_accounts', {
        'id': a.$1,
        'org_id': orgId,
        'code': a.$2,
        'name': a.$3,
        'account_type': a.$4,
        'created_at': now,
        'updated_at': now,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await batch.commit(noResult: true);
  }

  /// True once a charge has a durable journal marker.
  Future<bool> isPosted(String chargeId) async {
    await ensureSchema();
    final db = await _database;
    final rows = await db.query(
      'charge_postings',
      where: 'charge_id = ?',
      whereArgs: [chargeId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  /// Posts one captured charge. Returns the journal entry id, or null when the
  /// charge was already posted (a no-op). Throws if the charge is not found.
  Future<String?> postCharge(String chargeId, String actor) async {
    await ensureSchema();
    final db = await _database;
    final rows = await db.query(
      'charges',
      where: 'org_id = ? AND id = ?',
      whereArgs: [orgId, chargeId],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Charge not found: $chargeId');
    return db.transaction((txn) async {
      return _postOne(txn, rows.first, actor, _now());
    });
  }

  /// Posts every unposted captured charge, one balanced entry per charge.
  /// Returns the number of charges actually posted.
  Future<int> postCapturedCharges(String actor) async {
    await ensureSchema();
    final db = await _database;
    // Use the durable posting marker, not `charges.status`, so this matches
    // dailySummary() and unpostedCharges() exactly.
    final charges = await db.rawQuery(
      '''
      SELECT c.* FROM charges c
      LEFT JOIN charge_postings cp ON cp.charge_id = c.id
      WHERE c.org_id = ? AND c.status = 'captured' AND cp.charge_id IS NULL
      ORDER BY c.created_at ASC
      ''',
      [orgId],
    );
    var posted = 0;
    for (final charge in charges) {
      final id = await db.transaction((txn) async {
        return _postOne(txn, charge, actor, _now());
      });
      if (id != null) posted++;
    }
    return posted;
  }

  Future<String?> _postOne(
    DatabaseExecutor txn,
    Map<String, Object?> charge,
    String actor,
    String now,
  ) async {
    final chargeId = charge['id']! as String;
    final marker = await txn.query(
      'charge_postings',
      where: 'charge_id = ?',
      whereArgs: [chargeId],
      limit: 1,
    );
    if (marker.isNotEmpty) return null;

    final category = (charge['category'] as String? ?? 'service').toLowerCase();
    final (debitCode, creditCode) =
        _categoryAccounts[category] ?? _defaultAccounts;
    final amount = (charge['amount'] as num?)?.toDouble() ?? 0;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final entryId = 'je-$stamp-$chargeId';
    final serviceName = charge['service_name'] as String? ?? 'Charge';
    final patientId = charge['patient_id'] as String? ?? '';

    await txn.insert('journal_entries', {
      'id': entryId,
      'org_id': orgId,
      'facility_id': facilityId,
      'reference': charge['service_code'] as String? ?? chargeId,
      'description': 'Charge capture · $serviceName · $patientId',
      'entry_date': now.substring(0, 10),
      'status': 'posted',
      'created_by': actor,
      'posted_at': now,
      'created_at': now,
      'updated_at': now,
    });
    await txn.insert('journal_entry_lines', {
      'id': 'jel-$stamp-d',
      'org_id': orgId,
      'journal_entry_id': entryId,
      'account_code': debitCode,
      'debit': amount,
      'credit': 0,
    });
    await txn.insert('journal_entry_lines', {
      'id': 'jel-$stamp-c',
      'org_id': orgId,
      'journal_entry_id': entryId,
      'account_code': creditCode,
      'debit': 0,
      'credit': amount,
    });
    await txn.insert('charge_postings', {
      'charge_id': chargeId,
      'journal_entry_id': entryId,
      'posted_at': now,
    });
    return entryId;
  }

  /// Journal entries with aggregated debit/credit totals.
  Future<List<LedgerEntry>> journalEntries() async {
    final db = await _database;
    final rows = await db.rawQuery(
      '''
      SELECT je.*,
        COALESCE(SUM(jel.debit), 0) AS debit_total,
        COALESCE(SUM(jel.credit), 0) AS credit_total
      FROM journal_entries je
      LEFT JOIN journal_entry_lines jel ON jel.journal_entry_id = je.id
      WHERE je.org_id = ? AND je.facility_id = ?
      GROUP BY je.id
      ORDER BY je.entry_date DESC, je.created_at DESC
    ''',
      [orgId, facilityId],
    );
    return rows.map(LedgerEntry.fromRow).toList();
  }

  Future<List<Map<String, Object?>>> journalLines(String entryId) async {
    final db = await _database;
    return db.query(
      'journal_entry_lines',
      where: 'org_id = ? AND journal_entry_id = ?',
      whereArgs: [orgId, entryId],
      orderBy: 'account_code',
    );
  }

  /// Charges still in `captured` status with no posting marker (the unposted
  /// backlog). A charge stays `captured` as its clinical/financial origin
  /// record; the `charge_postings` marker is the authoritative posted state.
  Future<List<FinanceCharge>> unpostedCharges() async {
    await ensureSchema();
    final db = await _database;
    final rows = await db.rawQuery(
      '''
      SELECT c.* FROM charges c
      LEFT JOIN charge_postings cp ON cp.charge_id = c.id
      WHERE c.org_id = ? AND c.status = 'captured' AND cp.charge_id IS NULL
      ORDER BY c.created_at ASC
      ''',
      [orgId],
    );
    return rows.map(FinanceCharge.fromRow).toList();
  }

  /// Claims joined to their captured charges. Approved amounts are read only.
  Future<List<ClaimReconciliation>> claimReconciliation() async {
    final db = await _database;
    final rows = await db.rawQuery(
      '''
      SELECT c.*,
        COALESCE(SUM(ch.amount), 0) AS captured_amount,
        COUNT(ch.id) AS charge_count
      FROM claims c
      LEFT JOIN charges ch ON ch.claim_id = c.id AND ch.org_id = c.org_id
      WHERE c.org_id = ? AND c.facility_id = ?
      GROUP BY c.id
      ORDER BY c.claim_number
    ''',
      [orgId, facilityId],
    );
    return rows.map(ClaimReconciliation.fromRow).toList();
  }

  /// Daily snapshot. "Payments received" is derived from claims whose
  /// `paid_at` falls on the day: this schema has no separate payments table,
  /// so paid claims are the authoritative receipt records available.
  Future<FinanceSummary> dailySummary({DateTime? date}) async {
    await ensureSchema();
    final db = await _database;
    final day = (date ?? DateTime.now()).toIso8601String().substring(0, 10);
    // The "Captured" tile is an unposted-work measure: once a charge has a
    // durable posting marker it belongs to the ledger, not the worklist.
    final chargeRow = (await db.rawQuery(
      '''
      SELECT COUNT(*) AS n, COALESCE(SUM(c.amount), 0) AS total
      FROM charges c
      LEFT JOIN charge_postings cp ON cp.charge_id = c.id
      WHERE c.org_id = ? AND c.status = 'captured' AND cp.charge_id IS NULL
    ''',
      [orgId],
    )).first;
    final journalRow = (await db.rawQuery(
      '''
      SELECT COUNT(DISTINCT je.id) AS n, COALESCE(SUM(jel.debit), 0) AS total
      FROM journal_entries je
      JOIN journal_entry_lines jel ON jel.journal_entry_id = je.id
      WHERE je.org_id = ? AND je.facility_id = ?
        AND substr(je.posted_at, 1, 10) = ?
    ''',
      [orgId, facilityId, day],
    )).first;
    final claimRow = (await db.rawQuery(
      '''
      SELECT
        SUM(CASE WHEN status IN ('submitted', 'pending', 'approved')
                 THEN 1 ELSE 0 END) AS n,
        COALESCE(SUM(CASE WHEN status IN ('submitted', 'pending', 'approved')
                          THEN amount ELSE 0 END), 0) AS total,
        SUM(CASE WHEN status = 'rejected' THEN 1 ELSE 0 END) AS rejected
      FROM claims
      WHERE org_id = ? AND facility_id = ?
    ''',
      [orgId, facilityId],
    )).first;
    final paymentRow = (await db.rawQuery(
      '''
      SELECT COUNT(*) AS n,
        COALESCE(SUM(COALESCE(approved_amount, amount)), 0) AS total
      FROM claims
      WHERE org_id = ? AND facility_id = ? AND status = 'paid'
        AND substr(paid_at, 1, 10) = ?
    ''',
      [orgId, facilityId, day],
    )).first;
    return FinanceSummary.fromRows(
      date: day,
      chargeRow: chargeRow,
      journalRow: journalRow,
      claimRow: claimRow,
      paymentRow: paymentRow,
    );
  }
}

import 'package:flutter/material.dart';

import '../../data/bed_charge_repository.dart';
import '../../data/finance_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';

/// Everything the ledger screen needs for one render, assembled by the
/// repository so the widget never touches SQL.
class _LedgerSnapshot {
  final FinanceSummary summary;
  final List<LedgerEntry> journals;
  final List<ClaimReconciliation> claims;
  final List<FinanceCharge> charges;
  final BedDayCaptureSummary? bedDays;

  const _LedgerSnapshot({
    required this.summary,
    required this.journals,
    required this.claims,
    required this.charges,
    required this.bedDays,
  });
}

/// Finance ledger: charge capture -> double-entry journal -> NHIS claim
/// reconciliation. Posting is gated by the caller's permission callback.
class FinanceLedgerScreen extends StatefulWidget {
  final FinanceRepository repo;
  final BedChargeRepository bedCharges;
  final String unitId;
  final bool Function(String)? can;
  final void Function(String) onToast;

  FinanceLedgerScreen({
    super.key,
    FinanceRepository? repo,
    BedChargeRepository? bedCharges,
    this.unitId = 'unit-fmw',
    this.can,
    this.onToast = _noop,
  })  : repo = repo ?? FinanceRepository(),
        bedCharges = bedCharges ?? BedChargeRepository();

  static void _noop(String _) {}

  @override
  State<FinanceLedgerScreen> createState() => _FinanceLedgerScreenState();
}

class _FinanceLedgerScreenState extends State<FinanceLedgerScreen> {
  // Named actor recorded on every journal entry created by this screen.
  static const String _actor = 'EMP-00190';

  _LedgerSnapshot? _snapshot;
  bool _loading = true;
  String? _error;

  bool get _canPost =>
      widget.can?.call(FinanceRepository.postJournalAction) ?? false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await widget.repo.ensureSchema();
      final summary = await widget.repo.dailySummary();
      final journals = await widget.repo.journalEntries();
      final claims = await widget.repo.claimReconciliation();
      final charges = await widget.repo.unpostedCharges();
      BedDayCaptureSummary? bedDays;
      try {
        bedDays = await widget.bedCharges.summary(widget.unitId);
      } catch (_) {
        // The ledger stays usable even if the ward has no cost centre yet.
      }
      if (!mounted) return;
      setState(() {
        _snapshot = _LedgerSnapshot(
          summary: summary,
          journals: journals,
          claims: claims,
          charges: charges,
          bedDays: bedDays,
        );
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _post() async {
    if (!_canPost) return;
    final posted = await widget.repo.postCapturedCharges(_actor);
    widget.onToast(
      posted == 0
          ? 'No unposted charges'
          : '$posted charge(s) posted to the ledger',
    );
    await _load();
  }

  Future<void> _captureBedDays() async {
    if (!_canPost) return;
    try {
      final result = await widget.bedCharges.captureBedDays(
        unitId: widget.unitId,
        actor: _actor,
      );
      widget.onToast(
        result.captured == 0
            ? 'No bed-day charges pending for this ward'
            : '${result.captured} bed-day charge(s) captured · '
                '${result.costCentreCode} · GH₵ ${result.amount.toStringAsFixed(2)}',
      );
      await _load();
    } catch (e) {
      widget.onToast(e.toString().replaceFirst('StateError: ', ''));
    }
  }

  static String _money(double v) => 'GH₵ ${v.toStringAsFixed(2)}';

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return KEmptyState(
        icon: Icons.error_outline,
        title: 'Ledger unavailable',
        message: _error!,
        action: KButton('Retry', onTap: _load),
      );
    }
    if (_loading || _snapshot == null) {
      return const SizedBox(
        height: 320,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    final d = _snapshot!;
    final rejected = d.claims.where((c) => c.isRejected).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Finance / Ledger', style: KlonnText.cap),
                  const SizedBox(height: 6),
                  const Text(
                    'Finance ledger',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Charge capture · double-entry journal · NHIS reconciliation · ${d.summary.date}',
                    style: KlonnText.muted,
                  ),
                ],
              ),
            ),
            KStatus(
              _canPost ? 'Can post' : 'Read only',
              tone: _canPost ? KTone.positive : KTone.neutral,
            ),
          ],
        ),
        const SizedBox(height: 16),
        KStatStrip(
          stats: [
            KStat(
              label: 'Captured',
              value: _money(d.summary.capturedAmount),
              detail: '${d.summary.capturedCharges} unposted charge(s)',
              icon: Icons.receipt_long_outlined,
            ),
            KStat(
              label: 'Posted today',
              value: _money(d.summary.postedAmount),
              detail:
                  '${d.summary.postedEntries} journal entr${d.summary.postedEntries == 1 ? 'y' : 'ies'}',
              icon: Icons.account_balance_outlined,
            ),
            KStat(
              label: 'Outstanding claims',
              value: _money(d.summary.outstandingClaimsAmount),
              detail:
                  '${d.summary.outstandingClaims} claim(s) · $rejected rejected',
              icon: Icons.assignment_outlined,
            ),
            KStat(
              label: 'Payments received',
              value: _money(d.summary.paymentsReceived),
              detail: '${d.summary.receivedPayments} paid claim(s) today',
              icon: Icons.payments_outlined,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            KButton(
              'Post captured charges',
              icon: Icons.post_add_outlined,
              kind: KButtonKind.primary,
              onTap: _canPost ? _post : null,
            ),
            const SizedBox(width: 10),
            Text(
              _canPost
                  ? 'Posts each captured charge as a balanced journal entry.'
                  : 'Your role cannot post journal entries.',
              style: KlonnText.muted,
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (d.bedDays != null) ...[
          _bedDayPanel(d.bedDays!),
          const SizedBox(height: 16),
        ],
        _journalPanel(d.journals),
        const SizedBox(height: 16),
        _claimPanel(d.claims),
        const SizedBox(height: 16),
        _unpostedPanel(d.charges),
      ],
    );
  }

  Widget _bedDayPanel(BedDayCaptureSummary d) {
    return KPanel(
      title: 'Automatic bed-day capture',
      caption: '${d.unitName} · ${d.costCentreCode} ${d.costCentreName} · '
          'one charge per occupied encounter per day (${_money(d.rate)}/day)',
      action: KStatus(
        d.pending == 0
            ? '${d.captured} captured'
            : '${d.pending} pending',
        tone: d.pending == 0 ? KTone.positive : KTone.warning,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${d.occupiedBeds} occupied bed(s) · ${d.captured} captured '
                  'for ${d.serviceDate} · ${d.pending} awaiting capture '
                  '(${_money(d.pendingAmount)})',
                  style: KlonnText.muted,
                ),
              ),
              const SizedBox(width: 10),
              KButton(
                'Capture bed-day charges',
                icon: Icons.bed_outlined,
                kind: KButtonKind.primary,
                onTap: _canPost && d.pending > 0 ? _captureBedDays : null,
              ),
            ],
          ),
          if (!_canPost) ...[
            const SizedBox(height: 8),
            const Text(
              'Bed-day capture is a finance act; your role cannot create '
              'billable charges.',
              style: KlonnText.muted,
            ),
          ],
        ],
      ),
    );
  }

  Widget _journalPanel(List<LedgerEntry> rows) {
    return KPanel(
      title: 'Journal entries',
      caption:
          '${rows.length} entries · facility ${FinanceRepository.facilityId}',
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: KDataTable<LedgerEntry>(
        rows: rows,
        searchHint: 'Search journal…',
        emptyTitle: 'No journal entries',
        emptyMessage: 'Post captured charges to create the first entry.',
        columns: [
          KColumn(
            label: 'Reference',
            value: (r) => r.reference,
            cell: (r) => Text(
              r.reference,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          KColumn(
            label: 'Date',
            value: (r) => r.entryDate,
            cell: (r) => Text(r.entryDate),
          ),
          KColumn(
            label: 'Description',
            value: (r) => r.description,
            width: 1.6,
            cell: (r) => Text(r.description),
          ),
          KColumn(
            label: 'Debit',
            value: (r) => r.debitTotal.toStringAsFixed(2),
            numeric: true,
            cell: (r) => Text(_money(r.debitTotal)),
          ),
          KColumn(
            label: 'Credit',
            value: (r) => r.creditTotal.toStringAsFixed(2),
            numeric: true,
            cell: (r) => Text(_money(r.creditTotal)),
          ),
          KColumn(
            label: 'Status',
            value: (r) => r.status,
            filterKey: 'journalStatus',
            filterOptionsLabel: 'All statuses',
            cell: (r) => KStatus(
              r.isBalanced ? r.status : 'unbalanced',
              tone: r.isBalanced ? KTone.positive : KTone.critical,
            ),
          ),
          KColumn(
            label: 'Posted by',
            value: (r) => r.createdBy,
            cell: (r) => Text(r.createdBy),
          ),
        ],
      ),
    );
  }

  Widget _claimPanel(List<ClaimReconciliation> rows) {
    return KPanel(
      title: 'Claim reconciliation',
      caption: 'Captured charges vs approved amounts · variance in GHS',
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: KDataTable<ClaimReconciliation>(
        rows: rows,
        searchHint: 'Search claims…',
        emptyTitle: 'No claims',
        emptyMessage: 'Claims appear here once they are created in Billing.',
        columns: [
          KColumn(
            label: 'Claim',
            value: (r) => r.claimNumber,
            cell: (r) => Text(
              r.claimNumber,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
          KColumn(
            label: 'Scheme',
            value: (r) => r.scheme,
            filterKey: 'claimScheme',
            filterOptionsLabel: 'All schemes',
            cell: (r) => Text(r.scheme),
          ),
          KColumn(
            label: 'Status',
            value: (r) => r.status,
            filterKey: 'claimStatus',
            filterOptionsLabel: 'All statuses',
            cell: (r) => KStatus(
              r.status,
              tone: r.isRejected
                  ? KTone.critical
                  : r.status == 'approved' || r.status == 'paid'
                  ? KTone.positive
                  : KTone.info,
            ),
          ),
          KColumn(
            label: 'Captured',
            value: (r) => r.capturedAmount.toStringAsFixed(2),
            numeric: true,
            cell: (r) => Text(_money(r.capturedAmount)),
          ),
          KColumn(
            label: 'Approved',
            value: (r) => r.approvedAmount?.toStringAsFixed(2) ?? '',
            numeric: true,
            cell: (r) => Text(
              r.approvedAmount == null ? '—' : _money(r.approvedAmount!),
            ),
          ),
          KColumn(
            label: 'Variance',
            value: (r) => r.variance?.toStringAsFixed(2) ?? '',
            numeric: true,
            cell: _varianceCell,
          ),
          KColumn(
            label: 'Lines',
            value: (r) => r.chargeCount.toString(),
            numeric: true,
            cell: (r) => Text('${r.chargeCount}'),
          ),
        ],
      ),
    );
  }

  Widget _varianceCell(ClaimReconciliation row) {
    final v = row.variance;
    if (v == null) {
      return const Text('—', style: KlonnText.muted);
    }
    final color = v > 0.005
        ? KlonnColors.red
        : v < -0.005
        ? KlonnColors.green
        : KlonnColors.ink2;
    final sign = v > 0 ? '+' : '';
    return Tooltip(
      message: row.isRejected
          ? 'Rejected: ${row.rejectionReason ?? "no reason recorded"}'
          : 'Captured - approved',
      child: Text(
        '$sign${_money(v)}',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  Widget _unpostedPanel(List<FinanceCharge> rows) {
    return KPanel(
      title: 'Unposted charge capture',
      caption: '${rows.length} charge(s) awaiting a journal entry',
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
      child: rows.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Text(
                'All captured charges are posted.',
                style: KlonnText.muted,
              ),
            )
          : Column(
              children: [
                for (final c in rows.take(6))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.serviceName,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${c.serviceCode} · ${c.category} · ${c.patientId}',
                                style: KlonnText.cap,
                              ),
                            ],
                          ),
                        ),
                        Text(
                          _money(c.amount),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (rows.length > 6)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '+ ${rows.length - 6} more',
                      style: KlonnText.muted,
                    ),
                  ),
              ],
            ),
    );
  }
}

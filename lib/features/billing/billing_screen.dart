import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';

/// Immutable snapshot for one page render. Everything is aggregated in the
/// repository so the screen never touches SQL.
class _BillingSnapshot {
  final List<ClaimView> claims;
  final List<Charge> unbilled;
  final Map<String, double> totals;
  final Map<String, double> byScheme;

  const _BillingSnapshot({
    required this.claims,
    required this.unbilled,
    required this.totals,
    required this.byScheme,
  });
}

/// Billing & Claims: charge capture, NHIA/NHIS claim lifecycle, and a local
/// export artifact. Commercial actions are disabled when the licence has
/// expired — clinical care is never affected by this flag.
class BillingScreen extends StatefulWidget {
  final AppRepository repo;
  final void Function(String msg) onToast;
  final bool commercialReadOnly;

  const BillingScreen({
    super.key,
    required this.repo,
    required this.onToast,
    this.commercialReadOnly = false,
  });

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  late Future<_BillingSnapshot> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<_BillingSnapshot> _load() async {
    final results = await Future.wait([
      widget.repo.claimViews(),
      widget.repo.charges(status: 'captured'),
      widget.repo.claimsTotals(),
      widget.repo.claimsByScheme(),
    ]);
    return _BillingSnapshot(
      claims: results[0] as List<ClaimView>,
      unbilled: results[1] as List<Charge>,
      totals: results[2] as Map<String, double>,
      byScheme: results[3] as Map<String, double>,
    );
  }

  static String _money(double v) => '₵${v.toStringAsFixed(2)}';

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_BillingSnapshot>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return KEmptyState(
            icon: Icons.error_outline,
            title: 'Unable to load claims',
            message: '${snap.error}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final d = snap.data!;
        final submitted = d.claims
            .where((c) => c.status == 'submitted' || c.status == 'pending')
            .length;
        final approved = d.claims.where((c) => c.status == 'approved').length;
        final unbilledAmount = d.unbilled.fold<double>(
          0, (sum, c) => sum + c.amount,
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Billing / Claims', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text(
                        'Charge capture · NHIA / NHIS claims · export-ready batch · facility-scoped',
                        style: KlonnText.subtitle,
                      ),
                    ],
                  ),
                ),
                KButton(
                  '+ Capture charge',
                  icon: Icons.add,
                  onTap: widget.commercialReadOnly ? null : _openCapture,
                ),
                const SizedBox(width: 8),
                KButton(
                  'Export claims',
                  icon: Icons.file_download_outlined,
                  kind: KButtonKind.primary,
                  onTap: () => _openExport(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (widget.commercialReadOnly) _readOnlyNotice(),
            KStatStrip(stats: [
              KStat(
                label: 'Billed',
                value: _money(d.totals['billed'] ?? 0),
                detail: 'All claims, including settled',
                icon: Icons.receipt_long_outlined,
              ),
              KStat(
                label: 'Outstanding',
                value: _money(d.totals['outstanding'] ?? 0),
                detail: 'Not yet paid',
                valueColor: KlonnColors.gold,
                icon: Icons.schedule,
              ),
              KStat(
                label: 'With payer',
                value: '$submitted',
                detail: '$approved approved · awaiting payment',
                valueColor: KlonnColors.blue,
                icon: Icons.send_outlined,
              ),
              KStat(
                label: 'Unbilled charges',
                value: '${d.unbilled.length}',
                detail: '${_money(unbilledAmount)} ready to claim',
                valueColor: KlonnColors.teal,
                icon: Icons.playlist_add_check_outlined,
              ),
            ]),
            const SizedBox(height: 14),
            KPanel(
              title: 'Revenue mix',
              caption: 'Claim value by payer scheme · this facility',
              child: _schemeMix(d.byScheme),
            ),
            const SizedBox(height: 14),
            KPanel(
              title: 'Charge capture queue',
              caption: d.unbilled.isEmpty
                  ? 'No unbilled charges'
                  : '${d.unbilled.length} unbilled line(s) · ${_money(unbilledAmount)} ready to claim',
              action: KButton(
                'Group into claim',
                kind: KButtonKind.primary,
                onTap: widget.commercialReadOnly
                    ? null
                    : () => _openGroupClaim(d.unbilled),
              ),
              child: d.unbilled.isEmpty
                  ? const Text(
                      'All captured charges have been grouped into claims.',
                      style: KlonnText.muted,
                    )
                  : Column(
                      children: [
                        for (final c in d.unbilled.take(3))
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(
                              children: [
                                SizedBox(
                                    width: 52,
                                    child: Text(c.serviceCode,
                                        style: KlonnText.muted)),
                                Expanded(
                                    child: Text(c.serviceName,
                                        style: KlonnText.body)),
                                Text(_money(c.amount),
                                    style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ),
                        if (d.unbilled.length > 3)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              '+ ${d.unbilled.length - 3} more · open the group dialog to select them',
                              style: KlonnText.muted,
                            ),
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: 16),
            _table(d.claims),
          ],
        );
      },
    );
  }

  Widget _readOnlyNotice() => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: KlonnColors.goldSoft,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFECD8A6)),
        ),
        child: const Row(
          children: [
            Icon(Icons.lock_outline, size: 16, color: Color(0xFF6D5212)),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Licence expired · billing is read-only. Clinical care and patient access are unaffected.',
                style: TextStyle(fontSize: 12.5, color: Color(0xFF6D5212)),
              ),
            ),
          ],
        ),
      );

  Widget _schemeMix(Map<String, double> byScheme) {
    final total = byScheme.values.fold<double>(0, (sum, v) => sum + v);
    if (total <= 0) {
      return const Text('No billed claims yet.', style: KlonnText.muted);
    }
    final colors = {
      'NHIA': KlonnColors.teal,
      'Cash': KlonnColors.gold,
      'Private': KlonnColors.blue,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            height: 8,
            child: Row(
              children: [
                for (final e in byScheme.entries)
                  Expanded(
                    flex: (e.value / total * 100).round().clamp(1, 100),
                    child: Container(
                      color: colors[e.key] ?? KlonnColors.ink3,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 20,
          runSpacing: 8,
          children: [
            for (final e in byScheme.entries)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: colors[e.key] ?? KlonnColors.ink3,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${e.key} · ${_money(e.value)}',
                    style: KlonnText.muted,
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Widget _table(List<ClaimView> rows) {
    return KDataTable<ClaimView>(
      rows: rows,
      searchHint: 'Search claim, patient, MRN, NHIS number…',
      onRowTap: _openDetail,
      columns: [
        KColumn<ClaimView>(
          label: 'Claim',
          width: 1.3,
          value: (c) => c.claimNumber,
          cell: (c) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(c.claimNumber,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(c.billType, style: KlonnText.muted),
            ],
          ),
        ),
        KColumn<ClaimView>(
          label: 'Patient',
          width: 1.3,
          value: (c) => c.patientName,
          cell: (c) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(c.patientName, overflow: TextOverflow.ellipsis),
              Text(c.mrn, style: KlonnText.muted),
            ],
          ),
        ),
        KColumn<ClaimView>(
          label: 'Payer',
          width: 1.3,
          value: (c) => c.scheme,
          filterKey: 'scheme',
          filterOptionsLabel: 'Scheme',
          cell: (c) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              KStatus(c.scheme,
                  tone: c.scheme == 'NHIA' ? KTone.brand : KTone.neutral),
              if (c.payerMemberId != null && c.payerMemberId!.isNotEmpty)
                Text(c.payerMemberId!, style: KlonnText.muted),
            ],
          ),
        ),
        KColumn<ClaimView>(
          label: 'Amount',
          width: 0.9,
          numeric: true,
          value: (c) => c.amount.toStringAsFixed(2),
          cell: (c) => Text(_money(c.amount),
              style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
        KColumn<ClaimView>(
          label: 'Lines',
          width: 0.6,
          numeric: true,
          value: (c) => c.itemCount.toString().padLeft(4, '0'),
          cell: (c) => Text('${c.itemCount}', style: KlonnText.muted),
        ),
        KColumn<ClaimView>(
          label: 'Status',
          width: 1.0,
          value: (c) => c.status,
          filterKey: 'status',
          filterOptionsLabel: 'Status',
          cell: (c) => KStatus(c.status, tone: _statusTone(c.status)),
        ),
        KColumn<ClaimView>(
          label: 'Submitted',
          width: 0.9,
          value: (c) => c.submittedAt ?? '',
          cell: (c) => Text(
            c.submittedAt == null ? '—' : c.submittedAt!.substring(0, 10),
            style: KlonnText.muted,
          ),
        ),
      ],
      trailingActions: (c) => PopupMenuButton<String>(
        tooltip: 'Claim actions',
        icon: const Icon(Icons.more_vert, size: 16, color: KlonnColors.ink3),
        onSelected: (v) => _onAction(v, c),
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'detail', child: Text('View claim')),
          if (!widget.commercialReadOnly) ...[
            if (c.status == 'draft' || c.status == 'pending')
              const PopupMenuItem(value: 'submit', child: Text('Submit to payer')),
            if (c.status == 'submitted') ...[
              const PopupMenuItem(value: 'approve', child: Text('Approve claim')),
              const PopupMenuItem(value: 'reject', child: Text('Reject claim')),
            ],
            if (c.status == 'approved')
              const PopupMenuItem(value: 'paid', child: Text('Mark paid')),
          ],
          const PopupMenuItem(value: 'export', child: Text('Export this claim')),
        ],
      ),
      emptyTitle: 'No claims found',
      emptyMessage: 'Capture a charge, group it into a claim, or adjust the filters.',
    );
  }

  KTone _statusTone(String status) => switch (status) {
        'draft' => KTone.neutral,
        'pending' => KTone.warning,
        'submitted' => KTone.info,
        'approved' => KTone.positive,
        'paid' => KTone.brand,
        'rejected' => KTone.critical,
        _ => KTone.neutral,
      };

  void _onAction(String action, ClaimView c) {
    switch (action) {
      case 'detail':
        _openDetail(c);
      case 'submit':
        _changeStatus(c.id, 'submitted');
      case 'approve':
        _openApprove(c);
      case 'reject':
        _openReject(c);
      case 'paid':
        _changeStatus(c.id, 'paid');
      case 'export':
        _openExport(onlyClaimId: c.id);
    }
  }

  Future<void> _changeStatus(
    String claimId,
    String status, {
    String? reason,
    double? approvedAmount,
    bool closeDialog = false,
  }) async {
    try {
      await widget.repo.setClaimStatus(
        claimId,
        status,
        reason: reason,
        approvedAmount: approvedAmount,
      );
      if (closeDialog && mounted) Navigator.of(context).pop();
      widget.onToast('Claim moved to $status · version recorded');
      _reload();
    } catch (e) {
      widget.onToast('$e');
    }
  }

  void _openApprove(ClaimView c) {
    final amount = TextEditingController(text: c.amount.toStringAsFixed(2));
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: KlonnColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Approve claim',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text('${c.claimNumber} · ${c.patientName}',
                    style: KlonnText.subtitle),
                const SizedBox(height: 18),
                TextField(
                  controller: amount,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'Approved amount (GHS)', isDense: true),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 8),
                    KButton('Approve',
                        kind: KButtonKind.primary,
                        onTap: () => _changeStatus(
                              c.id,
                              'approved',
                              closeDialog: true,
                              approvedAmount:
                                  double.tryParse(amount.text) ?? c.amount,
                            )),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openReject(ClaimView c) {
    final reason = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: KlonnColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Reject claim',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text('${c.claimNumber} · ${c.patientName}',
                    style: KlonnText.subtitle),
                const SizedBox(height: 8),
                const Text('A reason is required and is retained with the claim.',
                    style: KlonnText.muted),
                const SizedBox(height: 18),
                TextField(
                  controller: reason,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      labelText: 'Reason for rejection', isDense: true),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 8),
                    KButton('Reject',
                        kind: KButtonKind.danger,
                        onTap: () {
                          if (reason.text.trim().isEmpty) {
                            widget.onToast('A rejection reason is required');
                            return;
                          }
                          _changeStatus(c.id, 'rejected',
                              closeDialog: true, reason: reason.text.trim());
                        }),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openDetail(ClaimView view) {
    final detailFuture = Future.wait<dynamic>([
      widget.repo.claim(view.id),
      widget.repo.charges(claimId: view.id),
    ]);
    showDialog<void>(
      context: context,
      builder: (_) => FutureBuilder<List<dynamic>>(
        future: detailFuture,
        builder: (context, snap) {
          final claim = snap.data?[0] as Claim?;
          final lines = (snap.data?[1] as List<Charge>?) ?? [];
          return Dialog(
            backgroundColor: KlonnColors.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560, maxHeight: 620),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.receipt_long_outlined,
                            size: 20, color: KlonnColors.teal),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(view.claimNumber,
                              style: const TextStyle(
                                  fontSize: 17, fontWeight: FontWeight.w700)),
                        ),
                        KStatus(view.status, tone: _statusTone(view.status)),
                      ],
                    ),
                    const Divider(height: 22),
                    if (snap.connectionState == ConnectionState.waiting)
                      const LinearProgressIndicator()
                    else ...[
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _detail('Patient', '${view.patientName} · ${view.mrn}'),
                              _detail('Scheme',
                                  '${view.scheme} · ${view.billType}'),
                              if (claim?.payerMemberId != null)
                                _detail('NHIS member', claim!.payerMemberId!),
                              if (claim?.providerCode != null)
                                _detail('Provider code', claim!.providerCode!),
                              if (claim?.diagnosisCodes != null)
                                _detail('Diagnosis (ICD-10)', claim!.diagnosisCodes!),
                              if (claim?.serviceCodes != null)
                                _detail('Service codes', claim!.serviceCodes!),
                              _detail('Claim amount', _money(view.amount)),
                              if (claim?.approvedAmount != null)
                                _detail('Approved', _money(claim!.approvedAmount!)),
                              if (claim?.rejectionReason != null)
                                _detail('Rejection reason', claim!.rejectionReason!),
                              _detail('Submitted',
                                  view.submittedAt == null ? '—' : view.submittedAt!.substring(0, 16)),
                              const SizedBox(height: 12),
                              Text('LINE ITEMS',
                                  style: KlonnText.cap),
                              const SizedBox(height: 6),
                              if (lines.isEmpty)
                                const Text('No line items captured.',
                                    style: KlonnText.muted)
                              else
                                for (final l in lines)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 5),
                                    child: Row(
                                      children: [
                                        SizedBox(
                                            width: 46,
                                            child: Text(l.serviceCode,
                                                style: KlonnText.muted)),
                                        Expanded(
                                            child: Text(l.serviceName,
                                                style: KlonnText.body)),
                                        Text('${l.quantity.toStringAsFixed(0)} × ${_money(l.unitPrice)}',
                                            style: KlonnText.muted),
                                        const SizedBox(width: 12),
                                        Text(_money(l.amount),
                                            style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600)),
                                      ],
                                    ),
                                  ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: KButton('Close',
                          onTap: () => Navigator.of(context).pop()),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _detail(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 118, child: Text(label, style: KlonnText.muted)),
            Expanded(child: Text(value, style: KlonnText.body)),
          ],
        ),
      );

  void _openCapture() {
    final patientsFuture = widget.repo.patients();
    final code = TextEditingController();
    final name = TextEditingController();
    final qty = TextEditingController(text: '1');
    final price = TextEditingController();
    final amount = ValueNotifier<double>(0);
    String category = 'consultation';
    String? patientId;

    void recalc() => amount.value =
        (double.tryParse(qty.text) ?? 0) * (double.tryParse(price.text) ?? 0);
    qty.addListener(recalc);
    price.addListener(recalc);

    showDialog<void>(
      context: context,
      builder: (_) => FutureBuilder<List<Patient>>(
        future: patientsFuture,
        builder: (context, snap) {
          final patients = snap.data ?? [];
          patientId ??= patients.isNotEmpty ? patients.first.id : null;
          return Dialog(
            backgroundColor: KlonnColors.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Capture charge',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    const Text('A charge stays unbilled until grouped into a claim.',
                        style: KlonnText.muted),
                    const SizedBox(height: 18),
                    if (snap.connectionState == ConnectionState.waiting)
                      const LinearProgressIndicator()
                    else
                      DropdownButtonFormField<String>(
                        initialValue: patientId,
                        decoration: const InputDecoration(labelText: 'Patient'),
                        items: [
                          for (final p in patients)
                            DropdownMenuItem(
                                value: p.id,
                                child: Text('${p.fullName} · ${p.mrn}'))
                        ],
                        onChanged: (v) => patientId = v,
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: code,
                            decoration: const InputDecoration(
                                labelText: 'Service code', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: name,
                            decoration: const InputDecoration(
                                labelText: 'Service name', isDense: true),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: category,
                            decoration: const InputDecoration(labelText: 'Category'),
                            items: const [
                              DropdownMenuItem(value: 'consultation', child: Text('Consultation')),
                              DropdownMenuItem(value: 'lab', child: Text('Laboratory')),
                              DropdownMenuItem(value: 'imaging', child: Text('Imaging')),
                              DropdownMenuItem(value: 'bed', child: Text('Bed / ward')),
                              DropdownMenuItem(value: 'pharmacy', child: Text('Pharmacy')),
                              DropdownMenuItem(value: 'service', child: Text('Other service')),
                            ],
                            onChanged: (v) => category = v ?? 'service',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: qty,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                                labelText: 'Quantity', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: price,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                                labelText: 'Unit price (GHS)', isDense: true),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ValueListenableBuilder<double>(
                      valueListenable: amount,
                      builder: (_, v, _) => Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: KlonnColors.surfaceHover,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            const Text('Charge total',
                                style: KlonnText.subtitle),
                            const Spacer(),
                            Text(_money(v),
                                style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: KlonnColors.tealDark)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                        const SizedBox(width: 8),
                        KButton('Capture',
                            kind: KButtonKind.primary,
                            onTap: () async {
                              if (patientId == null ||
                                  code.text.trim().isEmpty ||
                                  name.text.trim().isEmpty ||
                                  (double.tryParse(price.text) ?? 0) <= 0) {
                                widget.onToast(
                                    'Patient, code, service name and a positive price are required');
                                return;
                              }
                              try {
                                await widget.repo.createCharge(
                                  patientId: patientId!,
                                  serviceCode: code.text.trim(),
                                  serviceName: name.text.trim(),
                                  category: category,
                                  quantity: double.tryParse(qty.text) ?? 1,
                                  unitPrice: double.tryParse(price.text) ?? 0,
                                );
                                if (context.mounted) Navigator.of(context).pop();
                                widget.onToast('Charge captured · unbilled');
                                _reload();
                              } catch (e) {
                                widget.onToast('$e');
                              }
                            }),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      qty.removeListener(recalc);
      price.removeListener(recalc);
      qty.dispose();
      price.dispose();
      code.dispose();
      name.dispose();
      amount.dispose();
    });
  }

  void _openGroupClaim(List<Charge> unbilled) {
    if (unbilled.isEmpty) {
      widget.onToast('Capture a charge first');
      return;
    }
    final patientIds = <String>[];
    for (final c in unbilled) {
      if (!patientIds.contains(c.patientId)) patientIds.add(c.patientId);
    }
    final patientsFuture = widget.repo.patients();
    String? selectedPatient = patientIds.first;
    final selected = <String>{};
    String scheme = 'NHIA';
    final member = TextEditingController();
    final diagnosis = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (_) => FutureBuilder<List<Patient>>(
        future: patientsFuture,
        builder: (context, snap) {
          final patients = snap.data ?? [];
          String nameFor(String id) => patients
                  .where((p) => p.id == id)
                  .map((p) => p.fullName)
                  .firstOrNull ??
              id;
          return StatefulBuilder(
            builder: (context, setState) {
              final available =
                  unbilled.where((c) => c.patientId == selectedPatient).toList();
              final total = available
                  .where((c) => selected.contains(c.id))
                  .fold<double>(0, (sum, c) => sum + c.amount);
              return Dialog(
                backgroundColor: KlonnColors.surface,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600, maxHeight: 640),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Group charges into a claim',
                            style: TextStyle(
                                fontSize: 18, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        const Text('The claim amount is summed from the selected lines.',
                            style: KlonnText.muted),
                        const SizedBox(height: 18),
                        DropdownButtonFormField<String>(
                          initialValue: selectedPatient,
                          decoration: const InputDecoration(labelText: 'Patient'),
                          items: [
                            for (final id in patientIds)
                              DropdownMenuItem(
                                  value: id, child: Text(nameFor(id))),
                          ],
                          onChanged: (v) => setState(() {
                            selectedPatient = v;
                            selected.clear();
                          }),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                initialValue: scheme,
                                decoration: const InputDecoration(labelText: 'Scheme'),
                                items: const [
                                  DropdownMenuItem(value: 'NHIA', child: Text('NHIA / NHIS')),
                                  DropdownMenuItem(value: 'Cash', child: Text('Cash')),
                                  DropdownMenuItem(value: 'Private', child: Text('Private insurer')),
                                ],
                                onChanged: (v) => scheme = v ?? 'NHIA',
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextField(
                                controller: member,
                                decoration: const InputDecoration(
                                    labelText: 'NHIS member no.', isDense: true),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: diagnosis,
                          decoration: const InputDecoration(
                              labelText: 'Diagnosis codes (ICD-10, semicolon-separated)',
                              isDense: true),
                        ),
                        const SizedBox(height: 16),
                        Text('UNBILLED CHARGES',
                            style: KlonnText.cap),
                        const SizedBox(height: 4),
                        Flexible(
                          child: SingleChildScrollView(
                            child: Column(
                              children: [
                                for (final c in available)
                                  CheckboxListTile(
                                    dense: true,
                                    value: selected.contains(c.id),
                                    title: Text(
                                        '${c.serviceCode} · ${c.serviceName}',
                                        style: const TextStyle(fontSize: 12)),
                                    subtitle: Text(
                                        '${c.quantity.toStringAsFixed(0)} × ${_money(c.unitPrice)}',
                                        style: KlonnText.muted),
                                    secondary: Text(_money(c.amount),
                                        style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600)),
                                    onChanged: (v) => setState(() {
                                      if (v == true) {
                                        selected.add(c.id);
                                      } else {
                                        selected.remove(c.id);
                                      }
                                    }),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Text('Selected: ${_money(total)}',
                                style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: KlonnColors.tealDark)),
                            const Spacer(),
                            KButton('Cancel',
                                onTap: () => Navigator.of(context).pop()),
                            const SizedBox(width: 8),
                            KButton('Create draft claim',
                                kind: KButtonKind.primary,
                                onTap: () async {
                                  if (selected.isEmpty) {
                                    widget.onToast('Select at least one charge');
                                    return;
                                  }
                                  try {
                                    await widget.repo.createClaimFromCharges(
                                      patientId: selectedPatient!,
                                      scheme: scheme,
                                      chargeIds: selected.toList(),
                                      payerMemberId: member.text.trim().isEmpty
                                          ? null
                                          : member.text.trim(),
                                      diagnosisCodes: diagnosis.text.trim().isEmpty
                                          ? null
                                          : diagnosis.text.trim(),
                                    );
                                    if (context.mounted) Navigator.of(context).pop();
                                    widget.onToast('Draft claim created · ready to submit');
                                    _reload();
                                  } catch (e) {
                                    widget.onToast('$e');
                                  }
                                }),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    ).whenComplete(() {
      member.dispose();
      diagnosis.dispose();
    });
  }

  void _openExport({String? onlyClaimId}) {
    String filter = 'all';
    Future<Map<String, dynamic>>? payload;
    void load(String f) => payload = widget.repo.exportClaims(
          status: f == 'all' ? null : f,
        );

    if (onlyClaimId != null) {
      payload = widget.repo.exportClaims(claimId: onlyClaimId);
    } else {
      load('all');
    }

    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setState) {
          return Dialog(
            backgroundColor: KlonnColors.surface,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680, maxHeight: 620),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text('Claim export',
                              style: TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.w700)),
                        ),
                        if (onlyClaimId == null)
                          DropdownButton<String>(
                            value: filter,
                            iconSize: 14,
                            style: const TextStyle(fontSize: 11.5, color: KlonnColors.ink2),
                            underline: const SizedBox.shrink(),
                            onChanged: (v) => setState(() {
                              filter = v ?? 'all';
                              load(filter);
                            }),
                            items: const [
                              DropdownMenuItem(value: 'all', child: Text('All claims')),
                              DropdownMenuItem(value: 'submitted', child: Text('Submitted only')),
                              DropdownMenuItem(value: 'approved', child: Text('Approved only')),
                            ],
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Local, inspectable batch payload. Sync hands it to the NHIA portal when a channel is available.',
                      style: KlonnText.muted,
                    ),
                    const SizedBox(height: 16),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: KlonnColors.surfaceAlt,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: KlonnColors.line),
                        ),
                        child: FutureBuilder<Map<String, dynamic>>(
                          future: payload,
                          builder: (context, snap) {
                            if (snap.connectionState == ConnectionState.waiting) {
                              return const Center(child: CircularProgressIndicator());
                            }
                            if (snap.hasError) {
                              return Text('${snap.error}', style: KlonnText.muted);
                            }
                            final json = const JsonEncoder.withIndent('  ')
                                .convert(snap.data);
                            return Scrollbar(
                              child: SingleChildScrollView(
                                child: SelectableText(
                                  json,
                                  style: const TextStyle(
                                    fontFamily: 'Consolas',
                                    fontSize: 11.5,
                                    color: KlonnColors.ink,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        KButton('Close', onTap: () => Navigator.of(context).pop()),
                        const SizedBox(width: 8),
                        KButton(
                          'Copy JSON',
                          kind: KButtonKind.primary,
                          icon: Icons.copy_outlined,
                          onTap: () async {
                            final data = await payload;
                            await Clipboard.setData(ClipboardData(
                              text: const JsonEncoder.withIndent('  ')
                                  .convert(data),
                            ));
                            widget.onToast('Claim batch copied to clipboard');
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

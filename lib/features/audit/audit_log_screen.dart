import 'dart:convert';

import 'package:flutter/material.dart';

import '../../audit/audit_chain.dart';
import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';

/// Durable audit trail. Events are append-only and hash-chained; the screen
/// can filter, verify integrity and export a batch, but can never edit or
/// delete a record.
class AuditLogScreen extends StatefulWidget {
  final AppRepository repo;
  final void Function(String msg) onToast;

  const AuditLogScreen({
    super.key,
    required this.repo,
    required this.onToast,
  });

  @override
  State<AuditLogScreen> createState() => _AuditLogScreenState();
}

class _AuditLogScreenState extends State<AuditLogScreen> {
  late Future<(List<AuditRecord>, Map<String, dynamic>, AuditVerification)> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = Future.wait([
        widget.repo.auditEntries(),
        widget.repo.auditStats(),
        widget.repo.verifyAuditChain(),
      ]).then((r) => (r[0] as List<AuditRecord>, r[1] as Map<String, dynamic>,
          r[2] as AuditVerification));
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<
        (List<AuditRecord>, Map<String, dynamic>, AuditVerification)>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return KEmptyState(
            icon: Icons.error_outline,
            title: 'Unable to read the audit trail',
            message: '${snap.error}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final data = snap.data!;
        final rows = data.$1;
        final stats = data.$2;
        final verification = data.$3;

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
                      Text('Audit Log', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text(
                        'Append-only · hash-chained · every decision explainable',
                        style: KlonnText.subtitle,
                      ),
                    ],
                  ),
                ),
                KButton(
                  'Export batch',
                  icon: Icons.file_download_outlined,
                  onTap: _export,
                ),
              ],
            ),
            const SizedBox(height: 16),
            KStatStrip(stats: [
              KStat(
                label: 'Events',
                value: '${stats['total']}',
                detail: '${stats['actors']} distinct actors',
                icon: Icons.fact_check_outlined,
                valueColor: KlonnColors.blue,
              ),
              KStat(
                label: 'Allowed',
                value: '${stats['allowed']}',
                detail: 'Permit fired',
                icon: Icons.check_circle_outline,
                valueColor: KlonnColors.green,
              ),
              KStat(
                label: 'Denied',
                value: '${stats['denied']}',
                detail: 'Forbid or default deny',
                icon: Icons.block,
                valueColor: KlonnColors.red,
              ),
              KStat(
                label: 'Chain',
                value: verification.valid ? 'VALID' : 'BROKEN',
                detail: verification.detail,
                icon: verification.valid
                    ? Icons.verified_outlined
                    : Icons.gpp_bad_outlined,
                valueColor:
                    verification.valid ? KlonnColors.green : KlonnColors.red,
              ),
            ]),
            const SizedBox(height: 14),
            _integrityPanel(verification),
            const SizedBox(height: 16),
            _table(rows),
          ],
        );
      },
    );
  }

  Widget _integrityPanel(AuditVerification verification) => KPanel(
        title: 'Integrity & retention',
        caption: 'Each event commits to its predecessor; verification is read-only and never repairs the chain',
        child: LayoutBuilder(builder: (context, constraints) {
          final cells = <Widget>[
            _cell(
              'Append-only',
              'No edit or delete action exists in the repository. A correction is a new event that references the earlier one.',
            ),
            _cell(
              'Tamper evidence',
              verification.valid
                  ? 'Every hash and predecessor link verified. A changed or removed row breaks verification at its sequence.'
                  : 'Verification failed at sequence ${verification.brokenSequence ?? '?'}. Treat the affected range as compromised and investigate.',
            ),
            _cell(
              'Retention & export',
              'Events are retained for the facility-defined period. Export produces a local JSON batch with the verification result attached.',
            ),
          ];
          if (constraints.maxWidth >= 760) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < cells.length; i++) ...[
                  if (i > 0)
                    const VerticalDivider(width: 26, color: KlonnColors.line),
                  Expanded(child: cells[i]),
                ],
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final cell in cells)
                Padding(padding: const EdgeInsets.only(bottom: 14), child: cell),
            ],
          );
        }),
      );

  Widget _cell(String title, String body) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title.toUpperCase(), style: KlonnText.cap),
          const SizedBox(height: 7),
          Text(body, style: KlonnText.muted.copyWith(height: 1.5)),
        ],
      );

  Widget _table(List<AuditRecord> rows) => KDataTable<AuditRecord>(
        rows: rows,
        searchHint: 'Search actor, action, policy, patient…',
        onRowTap: _openDetail,
        columns: [
          KColumn<AuditRecord>(
            label: 'Seq',
            width: 0.5,
            value: (r) => r.sequence.toString().padLeft(4, '0'),
            cell: (r) => Text(
              r.sequence.toString().padLeft(4, '0'),
              style: KlonnText.muted,
            ),
          ),
          KColumn<AuditRecord>(
            label: 'Time',
            width: 1.0,
            value: (r) => r.occurredAt,
            cell: (r) => Text(
              r.occurredAt.length >= 19
                  ? r.occurredAt.substring(0, 19).replaceFirst('T', ' ')
                  : r.occurredAt,
              style: KlonnText.muted,
            ),
          ),
          KColumn<AuditRecord>(
            label: 'Actor',
            width: 1.1,
            value: (r) => r.actorName.isNotEmpty ? r.actorName : r.actorId,
            cell: (r) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(r.actorName.isEmpty ? r.actorId : r.actorName,
                    overflow: TextOverflow.ellipsis),
                Text(r.actorId, style: KlonnText.muted),
              ],
            ),
          ),
          KColumn<AuditRecord>(
            label: 'Action',
            width: 1.2,
            value: (r) => r.action,
            cell: (r) => Text(r.action, overflow: TextOverflow.ellipsis),
          ),
          KColumn<AuditRecord>(
            label: 'Patient',
            width: 0.8,
            value: (r) => r.patientId,
            cell: (r) => Text(r.patientId.isEmpty ? '—' : r.patientId,
                style: KlonnText.muted),
          ),
          KColumn<AuditRecord>(
            label: 'Decision',
            width: 0.9,
            value: (r) => r.allowed ? 'allow' : 'deny',
            filterKey: 'decision',
            filterOptionsLabel: 'Decision',
            cell: (r) => KStatus(
              r.allowed ? 'allow' : 'deny',
              tone: r.allowed ? KTone.positive : KTone.critical,
            ),
          ),
          KColumn<AuditRecord>(
            label: 'Policy',
            width: 1.3,
            value: (r) => r.policyId,
            cell: (r) => Text(r.policyId, style: KlonnText.muted),
          ),
          KColumn<AuditRecord>(
            label: 'Hash',
            width: 0.9,
            value: (r) => r.shortHash,
            cell: (r) => Text(r.shortHash, style: KlonnText.muted),
          ),
        ],
        emptyTitle: 'No audit events',
        emptyMessage: 'Decisions and clinical actions will be recorded here.',
      );

  void _openDetail(AuditRecord r) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Event ${r.sequence.toString().padLeft(4, '0')}'),
        content: SizedBox(
          width: 500,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    r.allowed ? Icons.check_circle : Icons.block,
                    size: 17,
                    color: r.allowed ? KlonnColors.green : KlonnColors.red,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${r.action} · ${r.allowed ? 'ALLOW' : 'DENY'}',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _line('Actor', '${r.actorName} (${r.actorId})'),
              _line('Patient', r.patientId.isEmpty ? '—' : r.patientId),
              _line('Policy', r.policyId),
              _line('Reason', r.reason.isEmpty ? '—' : r.reason),
              _line('Context', r.context.isEmpty ? '{}' : r.context),
              _line('Occurred', r.occurredAt),
              _line('Previous', r.prevHash ?? 'genesis'),
              _line('Hash', r.hash),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _line(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 76, child: Text(label, style: KlonnText.cap)),
            Expanded(
              child: SelectableText(value, style: const TextStyle(fontSize: 12)),
            ),
          ],
        ),
      );

  Future<void> _export() async {
    try {
      final payload = await widget.repo.exportAudit();
      if (!mounted) return;
      final pretty = const JsonEncoder.withIndent('  ').convert(payload);
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Audit export · klonn-audit-export/1'),
          content: SizedBox(
            width: 620,
            height: 440,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${payload['count']} events · chain ${payload['chain_valid'] == true ? 'valid' : 'BROKEN'} · local batch, no network call',
                  style: KlonnText.muted,
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: KlonnColors.canvas,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: KlonnColors.line),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        pretty,
                        style: const TextStyle(
                            fontFamily: 'Consolas', fontSize: 11),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) widget.onToast('$e');
    }
  }
}

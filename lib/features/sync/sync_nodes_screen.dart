import 'dart:convert';

import 'package:flutter/material.dart';

import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';

class _SyncSnapshot {
  final List<SyncNode> nodes;
  final List<OutboxEntry> outbox;
  final Map<String, int> summary;

  const _SyncSnapshot({
    required this.nodes,
    required this.outbox,
    required this.summary,
  });
}

/// Sync & Nodes — replica topology, durable outbox and the version gate.
/// Transport is deliberately off the clinical interaction path: a failed LAN
/// or WAN never blocks a workstation from continuing to care for patients.
class SyncNodesScreen extends StatefulWidget {
  final AppRepository repo;
  final void Function(String msg) onToast;

  const SyncNodesScreen({
    super.key,
    required this.repo,
    required this.onToast,
  });

  @override
  State<SyncNodesScreen> createState() => _SyncNodesScreenState();
}

class _SyncNodesScreenState extends State<SyncNodesScreen> {
  late Future<_SyncSnapshot> _future;
  bool _lanUp = true;
  bool _wanUp = true;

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

  Future<_SyncSnapshot> _load() async {
    final results = await Future.wait([
      widget.repo.nodes(),
      widget.repo.outbox(),
      widget.repo.syncSummary(),
    ]);
    return _SyncSnapshot(
      nodes: results[0] as List<SyncNode>,
      outbox: results[1] as List<OutboxEntry>,
      summary: results[2] as Map<String, int>,
    );
  }

  /// Connection simulations are display-only: they never change stored
  /// clinical data or suspend local operation.
  String _effectiveStatus(SyncNode n) {
    if (!_wanUp && n.role == 'cloud_bridge') return 'offline';
    if (!_lanUp && !n.isLocal && n.role != 'cloud_bridge') return 'offline';
    return n.status;
  }

  KTone _statusTone(String status) => switch (status) {
        'online' => KTone.positive,
        'offline' => KTone.neutral,
        'quarantined' => KTone.critical,
        _ => KTone.neutral,
      };

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_SyncSnapshot>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return KEmptyState(
            icon: Icons.error_outline,
            title: 'Unable to load sync state',
            message: '${snap.error}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final d = snap.data!;
        final effective = <String, String>{
          for (final n in d.nodes) n.id: _effectiveStatus(n),
        };
        final online = effective.values.where((s) => s == 'online').length;
        final unreachable = effective.values.where((s) => s == 'offline').length;
        final quarantined = effective.values.where((s) => s == 'quarantined').length;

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
                      Text('Sync & Nodes', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text(
                        'LAN replicas · durable outbox · cloud bridge · version-gated replication',
                        style: KlonnText.subtitle,
                      ),
                    ],
                  ),
                ),
                KButton(
                  _wanUp ? 'Simulate WAN outage' : 'Restore WAN',
                  icon: Icons.cloud_off_outlined,
                  onTap: () => setState(() {
                    _wanUp = !_wanUp;
                  }),
                ),
                const SizedBox(width: 8),
                KButton(
                  'Toggle LAN',
                  icon: Icons.router_outlined,
                  onTap: () => setState(() {
                    _lanUp = !_lanUp;
                  }),
                ),
                const SizedBox(width: 8),
                KButton(
                  'Drain outbox',
                  icon: Icons.sync,
                  kind: KButtonKind.primary,
                  onTap: () => _drain(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (!_wanUp || !_lanUp) _connectionNotice(),
            KStatStrip(stats: [
              KStat(
                label: 'Pending deltas',
                value: '${d.summary['pending'] ?? 0}',
                detail: 'Durable outbox',
                valueColor: KlonnColors.gold,
                icon: Icons.outbox_outlined,
              ),
              KStat(
                label: 'Nodes online',
                value: '$online',
                detail: 'of ${d.nodes.length} participants',
                valueColor: KlonnColors.green,
                icon: Icons.dns_outlined,
              ),
              KStat(
                label: 'Unreachable',
                value: '$unreachable',
                detail: '$quarantined quarantined',
                valueColor: unreachable > 0 ? KlonnColors.red : KlonnColors.ink,
                icon: Icons.cloud_off_outlined,
              ),
              KStat(
                label: 'Acknowledged',
                value: '${d.summary['synced'] ?? 0}',
                detail: 'Deltas confirmed',
                valueColor: KlonnColors.teal,
                icon: Icons.check_circle_outline,
              ),
            ]),
            const SizedBox(height: 14),
            _versionGate(d.nodes),
            const SizedBox(height: 16),
            KPanel(
              title: 'Replica nodes',
              caption: 'Every workstation keeps a copy · the cloud node is a bridge, not an authority',
              padding: EdgeInsets.zero,
              child: _nodeTable(d.nodes, effective),
            ),
            const SizedBox(height: 16),
            KPanel(
              title: 'Outbox queue',
              caption: 'Append-only deltas · transport is separate from the clinical interaction path',
              padding: EdgeInsets.zero,
              child: _outboxTable(d.outbox),
            ),
          ],
        );
      },
    );
  }

  Widget _connectionNotice() => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: KlonnColors.goldSoft,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFECD8A6)),
        ),
        child: Row(
          children: [
            const Icon(Icons.info_outline, size: 16, color: Color(0xFF6D5212)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                !_lanUp
                    ? 'LAN unavailable — this workstation continues locally. Deltas queue in the outbox.'
                    : 'Cloud bridge paused — LAN replicas continue to sync. Care is unaffected.',
                style: const TextStyle(fontSize: 12.5, color: Color(0xFF6D5212)),
              ),
            ),
          ],
        ),
      );

  Widget _versionGate(List<SyncNode> nodes) {
    final local = nodes.firstWhere(
      (n) => n.isLocal,
      orElse: () => nodes.first,
    );
    final versions = [
      ('Schema', local.schemaVersion),
      ('Policy', local.policyVersion),
      ('Entitlement', '1'),
      ('Protocol', local.protocolVersion),
    ];
    return KPanel(
      title: 'Version gate',
      caption: 'All versions are checked before a node is allowed to replicate',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(builder: (context, c) {
            return Wrap(
              spacing: 0,
              runSpacing: 12,
              children: [
                for (var i = 0; i < versions.length; i++)
                  SizedBox(
                    width: c.maxWidth >= 700 ? c.maxWidth / 4 : c.maxWidth / 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(versions[i].$1.toUpperCase(), style: KlonnText.cap),
                        const SizedBox(height: 4),
                        Text('v${versions[i].$2}',
                            style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: KlonnColors.ink)),
                      ],
                    ),
                  ),
              ],
            );
          }),
          const SizedBox(height: 12),
          const KStatus('Compatible · replication permitted',
              tone: KTone.positive),
        ],
      ),
    );
  }

  Widget _nodeTable(List<SyncNode> nodes, Map<String, String> effective) {
    return KDataTable<SyncNode>(
      rows: nodes,
      searchHint: 'Search node, role, address…',
      onRowTap: (n) => _openNode(n, effective[n.id] ?? n.status),
      columns: [
        KColumn<SyncNode>(
          label: 'Node',
          width: 1.7,
          value: (n) => n.name,
          cell: (n) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(n.name, overflow: TextOverflow.ellipsis),
              Text(n.role, style: KlonnText.muted),
            ],
          ),
        ),
        KColumn<SyncNode>(
          label: 'Address',
          width: 1.3,
          value: (n) => n.address,
          cell: (n) => Text(n.address, style: KlonnText.muted),
        ),
        KColumn<SyncNode>(
          label: 'Status',
          width: 1.0,
          value: (n) => effective[n.id] ?? n.status,
          filterKey: 'status',
          filterOptionsLabel: 'Status',
          cell: (n) => KStatus(
            effective[n.id] ?? n.status,
            tone: _statusTone(effective[n.id] ?? n.status),
          ),
        ),
        KColumn<SyncNode>(
          label: 'Pending',
          width: 0.8,
          numeric: true,
          value: (n) => n.pendingCount.toString().padLeft(4, '0'),
          cell: (n) => Text('${n.pendingCount}'),
        ),
        KColumn<SyncNode>(
          label: 'Replicated',
          width: 0.9,
          numeric: true,
          value: (n) => n.replicatedCount.toString().padLeft(6, '0'),
          cell: (n) => Text('${n.replicatedCount}'),
        ),
        KColumn<SyncNode>(
          label: 'Last sync',
          width: 1.0,
          value: (n) => n.lastSyncedAt ?? '',
          cell: (n) => Text(
            n.lastSyncedAt == null ? 'never' : n.lastSyncedAt!.substring(0, 16),
            style: KlonnText.muted,
          ),
        ),
      ],
      trailingActions: (n) => PopupMenuButton<String>(
        tooltip: 'Node actions',
        icon: const Icon(Icons.more_vert, size: 16, color: KlonnColors.ink3),
        onSelected: (v) {
          if (v == 'detail') _openNode(n, effective[n.id] ?? n.status);
          if (v == 'quarantine') _setStatus(n, 'quarantined');
          if (v == 'restore') _setStatus(n, 'online');
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'detail', child: Text('Node details')),
          if (n.status != 'quarantined')
            const PopupMenuItem(value: 'quarantine', child: Text('Quarantine node')),
          if (n.status == 'quarantined')
            const PopupMenuItem(value: 'restore', child: Text('Restore after verification')),
        ],
      ),
      emptyTitle: 'No nodes registered',
      emptyMessage: 'Register a workstation to begin LAN replication.',
    );
  }

  Widget _outboxTable(List<OutboxEntry> rows) {
    return KDataTable<OutboxEntry>(
      rows: rows,
      searchHint: 'Search entity, operation, id…',
      onRowTap: _openPayload,
      columns: [
        KColumn<OutboxEntry>(
          label: 'Entity',
          width: 1.1,
          value: (e) => e.entity,
          cell: (e) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(e.entity),
              Text(e.entityId, style: KlonnText.muted),
            ],
          ),
        ),
        KColumn<OutboxEntry>(
          label: 'Operation',
          width: 1.0,
          value: (e) => e.operation,
          filterKey: 'operation',
          filterOptionsLabel: 'Operation',
          cell: (e) => KStatus(e.operation, tone: KTone.info),
        ),
        KColumn<OutboxEntry>(
          label: 'Payload',
          width: 2.0,
          value: (e) => e.payload,
          cell: (e) => Text(e.payload,
              style: KlonnText.muted, overflow: TextOverflow.ellipsis),
        ),
        KColumn<OutboxEntry>(
          label: 'Attempts',
          width: 0.7,
          numeric: true,
          value: (e) => e.attempts.toString().padLeft(3, '0'),
          cell: (e) => Text('${e.attempts}'),
        ),
        KColumn<OutboxEntry>(
          label: 'Status',
          width: 0.9,
          value: (e) => e.pending ? 'pending' : 'synced',
          filterKey: 'status',
          filterOptionsLabel: 'Status',
          cell: (e) => KStatus(
            e.pending ? 'pending' : 'synced',
            tone: e.pending ? KTone.warning : KTone.positive,
          ),
        ),
        KColumn<OutboxEntry>(
          label: 'Created',
          width: 1.0,
          value: (e) => e.createdAt,
          cell: (e) => Text(
            e.createdAt.isEmpty ? '—' : e.createdAt.substring(0, 16),
            style: KlonnText.muted,
          ),
        ),
      ],
      trailingActions: (e) => PopupMenuButton<String>(
        tooltip: 'Outbox actions',
        icon: const Icon(Icons.more_vert, size: 16, color: KlonnColors.ink3),
        onSelected: (v) {
          if (v == 'payload') _openPayload(e);
          if (v == 'retry') _retry(e);
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'payload', child: Text('View payload')),
          if (e.pending)
            const PopupMenuItem(value: 'retry', child: Text('Acknowledge delta')),
        ],
      ),
      emptyTitle: 'Outbox is empty',
      emptyMessage: 'Clinical changes will queue here when written.',
    );
  }

  Future<void> _drain() async {
    try {
      final drained = await widget.repo.drainOutbox();
      if (mounted) {
        widget.onToast(
          drained == 0
              ? 'Outbox already clear · all deltas acknowledged'
              : '$drained delta(s) acknowledged · replicas updated',
        );
      }
      _reload();
    } catch (e) {
      widget.onToast('$e');
    }
  }

  Future<void> _retry(OutboxEntry e) async {
    try {
      await widget.repo.retryOutboxEntry(e.id);
      if (mounted) widget.onToast('Delta ${e.entity}/${e.entityId} acknowledged');
      _reload();
    } catch (err) {
      widget.onToast('$err');
    }
  }

  Future<void> _setStatus(SyncNode n, String status) async {
    try {
      await widget.repo.setNodeStatus(n.id, status);
      if (mounted) {
        widget.onToast(status == 'quarantined'
            ? '${n.name} quarantined · re-verification required'
            : '${n.name} restored after verification');
      }
      _reload();
    } catch (e) {
      widget.onToast('$e');
    }
  }

  void _openNode(SyncNode n, String effectiveStatus) {
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: KlonnColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.dns_outlined,
                        size: 20, color: KlonnColors.teal),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(n.name,
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w700)),
                    ),
                    KStatus(effectiveStatus,
                        tone: _statusTone(effectiveStatus)),
                  ],
                ),
                const Divider(height: 22),
                _detail('Role', n.role),
                _detail('Address', n.address),
                _detail('This device', n.isLocal ? 'yes' : 'no'),
                _detail('Stored status', n.status),
                _detail('Pending deltas', '${n.pendingCount}'),
                _detail('Replicated', '${n.replicatedCount}'),
                _detail('Last sync',
                    n.lastSyncedAt == null ? 'never' : n.lastSyncedAt!.substring(0, 16)),
                _detail('Versions',
                    'schema ${n.schemaVersion} · policy ${n.policyVersion} · protocol ${n.protocolVersion}'),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 11, vertical: 9),
                  decoration: BoxDecoration(
                    color: KlonnColors.surfaceHover,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'A quarantined node must be re-verified before replication resumes. Transport never runs on the clinical interaction path.',
                    style: TextStyle(
                        fontSize: 11, color: KlonnColors.ink2, height: 1.4),
                  ),
                ),
                const SizedBox(height: 18),
                Align(
                  alignment: Alignment.centerRight,
                  child: KButton('Close', onTap: () => Navigator.of(context).pop()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openPayload(OutboxEntry e) {
    String pretty = e.payload;
    try {
      pretty = const JsonEncoder.withIndent('  ')
          .convert(const JsonDecoder().convert(e.payload));
    } catch (_) {
      // Keep the raw payload if it is not JSON.
    }
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: KlonnColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 560),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${e.entity} · ${e.operation}',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 5),
                Text('id ${e.entityId} · attempts ${e.attempts} · '
                    '${e.pending ? 'pending' : 'synced'}',
                    style: KlonnText.subtitle),
                const SizedBox(height: 16),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: KlonnColors.surfaceAlt,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: KlonnColors.line),
                    ),
                    child: Scrollbar(
                      child: SingleChildScrollView(
                        child: SelectableText(
                          pretty,
                          style: const TextStyle(
                              fontFamily: 'Consolas',
                              fontSize: 11.5,
                              color: KlonnColors.ink,
                              height: 1.4),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Align(
                  alignment: Alignment.centerRight,
                  child: KButton('Close', onTap: () => Navigator.of(context).pop()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _detail(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 110, child: Text(label, style: KlonnText.muted)),
            Expanded(child: Text(value, style: KlonnText.body)),
          ],
        ),
      );
}

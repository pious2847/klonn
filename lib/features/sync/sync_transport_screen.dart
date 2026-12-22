import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../data/sync_transport.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';

class _Snapshot {
  final List<SyncNode> nodes;
  final List<OutboxEntry> outbox;
  final List<OutboxEntry> pending;
  final int appliedCount;

  const _Snapshot({
    required this.nodes,
    required this.outbox,
    required this.pending,
    required this.appliedCount,
  });
}

/// File-based replication console. Real transport operations, no simulation:
/// a bundle is written to a shared directory and imported from a chosen path.
class SyncTransportScreen extends StatefulWidget {
  /// Injectable for tests; defaults to the app-wide database.
  final SyncTransport? transport;

  /// Optional toast sink for testability.
  final void Function(String)? onToast;

  const SyncTransportScreen({super.key, this.transport, this.onToast});

  @override
  State<SyncTransportScreen> createState() => _SyncTransportScreenState();
}

class _SyncTransportScreenState extends State<SyncTransportScreen> {
  late final SyncTransport _transport;
  final TextEditingController _exportDir = TextEditingController();
  final TextEditingController _importPath = TextEditingController();
  final List<SyncEventOutcome> _log = <SyncEventOutcome>[];
  late Future<_Snapshot> _future;
  String? _lastAction;

  @override
  void initState() {
    super.initState();
    _transport = widget.transport ?? SyncTransport();
    _initDefaultDirectory();
    _reload();
  }

  @override
  void dispose() {
    _exportDir.dispose();
    _importPath.dispose();
    super.dispose();
  }

  Future<void> _initDefaultDirectory() async {
    String dir;
    try {
      dir = (await getApplicationDocumentsDirectory()).path;
    } catch (_) {
      dir = Directory.current.path;
    }
    if (mounted && _exportDir.text.isEmpty) {
      setState(() => _exportDir.text = dir);
    }
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<_Snapshot> _load() async {
    final nodes = await _transport.nodes();
    final outbox = await _transport.outbox();
    final pending = await _transport.outbox(pendingOnly: true);
    final appliedCount = await _transport.appliedEventCount();
    return _Snapshot(
      nodes: nodes,
      outbox: outbox,
      pending: pending,
      appliedCount: appliedCount,
    );
  }

  void _toast(String message) => widget.onToast?.call(message);

  KTone _statusTone(String status) => switch (status) {
    'online' => KTone.positive,
    'offline' => KTone.neutral,
    'quarantined' => KTone.critical,
    _ => KTone.neutral,
  };

  KTone _outcomeTone(String status) => switch (status) {
    'applied' => KTone.positive,
    'skipped_conflict' => KTone.critical,
    'skipped_rejected' => KTone.warning,
    _ => KTone.neutral,
  };

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Snapshot>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return KEmptyState(
            icon: Icons.error_outline,
            title: 'Unable to load transport state',
            message: '${snap.error}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final data = snap.data!;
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
                      Text('Sync Transport', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text(
                        'Offline bundle exchange · version-gated · advisory conflict review',
                        style: KlonnText.subtitle,
                      ),
                    ],
                  ),
                ),
                KButton(
                  'Export bundle',
                  icon: Icons.file_upload_outlined,
                  kind: KButtonKind.primary,
                  onTap: _export,
                ),
                const SizedBox(width: 8),
                KButton(
                  'Import bundle',
                  icon: Icons.file_download_outlined,
                  onTap: _import,
                ),
              ],
            ),
            const SizedBox(height: 16),
            KStatStrip(
              stats: [
                KStat(
                  label: 'Replica nodes',
                  value: '${data.nodes.length}',
                  detail: 'Registry participants',
                  icon: Icons.dns_outlined,
                ),
                KStat(
                  label: 'Outbox depth',
                  value: '${data.pending.length}',
                  detail: 'of ${data.outbox.length} durable deltas',
                  valueColor: data.pending.isEmpty
                      ? KlonnColors.green
                      : KlonnColors.gold,
                  icon: Icons.outbox_outlined,
                ),
                KStat(
                  label: 'Applied bundles',
                  value: '${data.appliedCount}',
                  detail: 'Durable receipts',
                  valueColor: KlonnColors.teal,
                  icon: Icons.check_circle_outline,
                ),
                KStat(
                  label: 'Last action',
                  value: _lastAction ?? 'none',
                  detail: 'This session',
                  icon: Icons.history_outlined,
                ),
              ],
            ),
            const SizedBox(height: 14),
            _actionPanels(),
            const SizedBox(height: 16),
            KPanel(
              title: 'Replica nodes',
              caption:
                  'Every workstation holds a copy · the cloud node is a bridge, not an authority',
              padding: EdgeInsets.zero,
              child: _nodeTable(data.nodes),
            ),
            const SizedBox(height: 16),
            _eventLogPanel(),
          ],
        );
      },
    );
  }

  Widget _actionPanels() => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 820;
      final exportPanel = KPanel(
        title: 'Export bundle',
        caption:
            'Writes klonn-bundle-<nodeId>.json with unsynced outbox events',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Shared directory', style: KlonnText.cap),
            const SizedBox(height: 6),
            TextField(
              controller: _exportDir,
              decoration: const InputDecoration(
                hintText: 'Directory for the bundle file',
                prefixIcon: Icon(
                  Icons.folder_outlined,
                  size: 16,
                  color: KlonnColors.ink3,
                ),
              ),
            ),
            const SizedBox(height: 10),
            KButton(
              'Write bundle',
              icon: Icons.file_upload_outlined,
              kind: KButtonKind.primary,
              onTap: _export,
            ),
          ],
        ),
      );
      final importPanel = KPanel(
        title: 'Import bundle',
        caption:
            'Validates shape, versions and source before recording receipts',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Bundle file path', style: KlonnText.cap),
            const SizedBox(height: 6),
            TextField(
              controller: _importPath,
              decoration: const InputDecoration(
                hintText: '/path/to/klonn-bundle-<nodeId>.json',
                prefixIcon: Icon(
                  Icons.insert_drive_file_outlined,
                  size: 16,
                  color: KlonnColors.ink3,
                ),
              ),
            ),
            const SizedBox(height: 10),
            KButton(
              'Validate & import',
              icon: Icons.file_download_outlined,
              onTap: _import,
            ),
          ],
        ),
      );
      if (wide) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: exportPanel),
            const SizedBox(width: 14),
            Expanded(child: importPanel),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [exportPanel, const SizedBox(height: 14), importPanel],
      );
    },
  );

  Widget _nodeTable(List<SyncNode> nodes) => KDataTable<SyncNode>(
    rows: nodes,
    searchHint: 'Search node, role, address...',
    initialRowsPerPage: 6,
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
        value: (n) => n.status,
        filterKey: 'status',
        filterOptionsLabel: 'Status',
        cell: (n) => KStatus(n.status, tone: _statusTone(n.status)),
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
        label: 'Versions',
        width: 1.2,
        value: (n) =>
            '${n.schemaVersion}/${n.policyVersion}/${n.protocolVersion}',
        cell: (n) => Text(
          'schema ${n.schemaVersion} · policy ${n.policyVersion} · '
          'protocol ${n.protocolVersion}',
          style: KlonnText.muted,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ],
    emptyTitle: 'No nodes registered',
    emptyMessage: 'Register a workstation to begin replication.',
  );

  Widget _eventLogPanel() => KPanel(
    title: 'Event log',
    caption:
        'Applied receipts and skipped decisions, newest first · skips are advisory',
    child: _log.isEmpty
        ? const KEmptyState(
            icon: Icons.history_toggle_off_outlined,
            title: 'No transport events yet',
            message: 'Export or import a bundle to see decisions here.',
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < _log.length; i++)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: i == _log.length - 1
                          ? BorderSide.none
                          : const BorderSide(color: KlonnColors.line),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      KStatus(
                        _log[i].status,
                        tone: _outcomeTone(_log[i].status),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 120,
                        child: Text(
                          _log[i].eventId,
                          style: KlonnText.body,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(_log[i].reason, style: KlonnText.muted),
                      ),
                    ],
                  ),
                ),
            ],
          ),
  );

  Future<void> _export() async {
    final dir = _exportDir.text.trim();
    if (dir.isEmpty) {
      _toast('Choose an export directory first');
      return;
    }
    try {
      final result = await _transport.exportBundle(dir);
      setState(() {
        _lastAction = '${result.eventCount} event(s) exported';
      });
      _toast(
        'Bundle written · ${result.eventCount} event(s) · ${result.filePath}',
      );
      _reload();
    } catch (e) {
      _toast('Export failed: $e');
    }
  }

  Future<void> _import() async {
    final path = _importPath.text.trim();
    if (path.isEmpty) {
      _toast('Enter a bundle file path');
      return;
    }
    try {
      final result = await _transport.importBundle(path);
      if (result.isRejected) {
        setState(() {
          _log.insert(
            0,
            SyncEventOutcome(
              'bundle',
              'skipped_rejected',
              result.reason ?? 'Import refused',
            ),
          );
        });
        _toast('Import refused: ${result.reason}');
        return;
      }
      setState(() {
        for (final outcome in result.outcomes.reversed) {
          _log.insert(0, outcome);
        }
        _lastAction = '${result.applied} applied · ${result.skipped} skipped';
      });
      _toast(
        'Import complete · ${result.applied} applied · '
        '${result.skipped} skipped',
      );
      _reload();
    } catch (e) {
      _toast('Import failed: $e');
    }
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';

/// Encrypted document vault. Unlocking is a session-only act; a locked or
/// forgotten vault never blocks charting, triage or any other clinical work.
class DocumentVaultScreen extends StatefulWidget {
  final AppRepository repo;
  final void Function(String message) onToast;
  final void Function(String patientId) onOpenChart;
  final String actorId;
  final bool Function(String patientId) canWrite;

  const DocumentVaultScreen({
    super.key,
    required this.repo,
    required this.onToast,
    required this.onOpenChart,
    required this.actorId,
    required this.canWrite,
  });

  @override
  State<DocumentVaultScreen> createState() => _DocumentVaultScreenState();
}

class _VaultData {
  final List<Patient> patients;
  final List<VaultDocument> documents;
  final List<VaultEvent> events;
  final VaultConfig? config;

  const _VaultData({
    required this.patients,
    required this.documents,
    required this.events,
    required this.config,
  });

  static Future<_VaultData> load(AppRepository repo) async {
    final values = await Future.wait([
      repo.patients(),
      repo.vaultDocuments(),
      repo.vaultEvents(),
      repo.vaultConfig(),
    ]);
    return _VaultData(
      patients: values[0] as List<Patient>,
      documents: values[1] as List<VaultDocument>,
      events: values[2] as List<VaultEvent>,
      config: values[3] as VaultConfig?,
    );
  }

  String patientLabel(String id) {
    final rows = patients.where((p) => p.id == id).toList();
    if (rows.isEmpty) return id;
    return '${rows.first.fullName} · ${rows.first.mrn}';
  }
}

class _DocumentVaultScreenState extends State<DocumentVaultScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late Future<_VaultData> _future;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _future = _VaultData.load(widget.repo);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() => _future = _VaultData.load(widget.repo));
  }

  Future<bool> _run(
    String success,
    String patientId,
    Future<void> Function() change,
  ) async {
    if (_busy) return false;
    if (patientId.isNotEmpty && !widget.canWrite(patientId)) {
      widget.onToast('Vault changes are not permitted for this patient');
      return false;
    }
    setState(() => _busy = true);
    try {
      await change();
      widget.onToast(success);
      _reload();
      return true;
    } catch (error) {
      widget.onToast('Action not completed: $error');
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_VaultData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError || snap.data == null) {
          return KEmptyState(
            icon: Icons.lock_outline,
            title: 'Unable to load the vault',
            message: '${snap.error ?? 'Unknown error'}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final data = snap.data!;
        final unlocked = widget.repo.vaultUnlocked;
        final sealed = data.documents.where((d) => d.isEncrypted).length;
        final quarantined = data.documents.where((d) => d.isQuarantined).length;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Document vault', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text(
                        'AES-256-GCM · passphrase-held-in-memory only · clinical work stays online',
                        style: KlonnText.subtitle,
                      ),
                    ],
                  ),
                ),
                KButton('Add document', icon: Icons.upload_file_outlined,
                    onTap: unlocked && !_busy
                        ? () => _openAdd(data)
                        : null),
                const SizedBox(width: 8),
                KButton(unlocked ? 'Lock' : 'Unlock',
                    icon: unlocked
                        ? Icons.lock_open_outlined
                        : Icons.lock_outlined,
                    kind: KButtonKind.primary,
                    onTap: _busy
                        ? null
                        : () => _openUnlock(data.config != null)),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                KStatus(
                  !unlocked
                      ? 'locked'
                      : data.config == null
                          ? 'not configured'
                          : 'unlocked · ${data.config!.algorithm}',
                  tone: unlocked ? KTone.positive : KTone.warning,
                ),
                Text(
                  data.config == null
                      ? 'No vault key on this workstation. Configure it before sealing documents.'
                      : 'PBKDF2-HMAC-SHA256 · ${data.config!.kdfIterations} iterations · configured by ${data.config!.createdBy}',
                  style: KlonnText.muted,
                ),
              ],
            ),
            const SizedBox(height: 14),
            KStatStrip(
              stats: [
                KStat(label: 'Documents', value: '${data.documents.length}',
                    detail: 'Local vault records', icon: Icons.folder_outlined),
                KStat(label: 'Sealed', value: '$sealed',
                    detail: 'AES-256-GCM ciphertext', icon: Icons.lock_outlined),
                KStat(label: 'Quarantined', value: '$quarantined',
                    detail: 'Integrity failure retained',
                    valueColor: quarantined == 0 ? null : KlonnColors.red,
                    icon: Icons.report_problem_outlined),
                KStat(label: 'Vault events', value: '${data.events.length}',
                    detail: 'Append-only locally', icon: Icons.history_toggle_off_outlined),
              ],
            ),
            const SizedBox(height: 16),
            TabBar(
              controller: _tabs,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: KlonnColors.ink2,
              unselectedLabelColor: KlonnColors.ink3,
              indicatorColor: KlonnColors.teal,
              tabs: [
                Tab(text: 'Documents (${data.documents.length})'),
                Tab(text: 'Vault events (${data.events.length})'),
              ],
            ),
            const SizedBox(height: 12),
            AnimatedBuilder(
              animation: _tabs,
              builder: (context, _) => _tabs.index == 0
                  ? _documentTable(data)
                  : _eventTable(data),
            ),
          ],
        );
      },
    );
  }

  Widget _documentTable(_VaultData data) {
    return KDataTable<VaultDocument>(
      key: const ValueKey<String>('vault-documents-table'),
      rows: data.documents,
      searchHint: 'Search patient, title, type or status…',
      onRowTap: (d) => widget.onOpenChart(d.patientId),
      trailingWidth: 260,
      emptyTitle: 'No documents in the vault',
      emptyMessage: 'Unlock the vault, then seal a local document.',
      columns: [
        KColumn<VaultDocument>(
          label: 'Patient',
          width: 1.2,
          value: (d) => data.patientLabel(d.patientId),
          cell: (d) => Text(data.patientLabel(d.patientId),
              overflow: TextOverflow.ellipsis),
        ),
        KColumn<VaultDocument>(
          label: 'Document',
          width: 1.5,
          value: (d) => '${d.title} ${d.fileName}',
          cell: (d) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(d.title, overflow: TextOverflow.ellipsis),
              Text(d.fileName, style: KlonnText.muted,
                  overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
        KColumn<VaultDocument>(
          label: 'Type',
          width: 0.9,
          value: (d) => d.documentType,
          filterKey: 'type',
          filterOptionsLabel: 'Type',
          cell: (d) => Text(d.documentType, overflow: TextOverflow.ellipsis),
        ),
        KColumn<VaultDocument>(
          label: 'Size',
          width: 0.6,
          value: (d) => d.sizeLabel,
          cell: (d) => Text(d.sizeLabel, overflow: TextOverflow.ellipsis),
        ),
        KColumn<VaultDocument>(
          label: 'Vault',
          width: 0.9,
          value: (d) => d.vaultStatus,
          filterKey: 'vault',
          filterOptionsLabel: 'Vault',
          cell: (d) => KStatus(d.vaultStatus, tone: _tone(d.vaultStatus)),
        ),
        KColumn<VaultDocument>(
          label: 'Sealed',
          width: 0.85,
          value: (d) => d.encryptedAt ?? '',
          cell: (d) => Text(_date(d.encryptedAt),
              overflow: TextOverflow.ellipsis),
        ),
      ],
      trailingActions: (d) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          KButton('Verify',
              onTap: widget.repo.vaultUnlocked && !d.isQuarantined
                  ? () => _verify(d)
                  : null),
          const SizedBox(width: 6),
          KButton('Open',
              onTap: widget.repo.vaultUnlocked && !d.isQuarantined
                  ? () => _read(d)
                  : null),
          const SizedBox(width: 6),
          KIconButton(
            icon: Icons.report_problem_outlined,
            tooltip: 'Quarantine',
            onTap: d.isQuarantined ? () {} : () => _quarantine(d),
          ),
        ],
      ),
    );
  }

  Widget _eventTable(_VaultData data) {
    return KDataTable<VaultEvent>(
      key: const ValueKey<String>('vault-events-table'),
      rows: data.events,
      searchHint: 'Search action, actor or reason…',
      trailingWidth: 40,
      emptyTitle: 'No vault activity',
      emptyMessage: 'Configuration, unlock, read and quarantine events appear here.',
      columns: [
        KColumn<VaultEvent>(
          label: 'When',
          width: 1,
          value: (e) => e.occurredAt,
          cell: (e) => Text(_date(e.occurredAt),
              overflow: TextOverflow.ellipsis),
        ),
        KColumn<VaultEvent>(
          label: 'Action',
          width: 1.2,
          value: (e) => e.action,
          filterKey: 'action',
          filterOptionsLabel: 'Action',
          cell: (e) => Text(e.action, overflow: TextOverflow.ellipsis),
        ),
        KColumn<VaultEvent>(
          label: 'Actor',
          width: 0.9,
          value: (e) => e.actor,
          cell: (e) => Text(e.actor, overflow: TextOverflow.ellipsis),
        ),
        KColumn<VaultEvent>(
          label: 'Reason',
          width: 2,
          value: (e) => e.reason,
          cell: (e) => Text(e.reason.isEmpty ? '—' : e.reason,
              overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }

  Future<void> _openUnlock(bool configured) async {
    if (widget.repo.vaultUnlocked) {
      widget.repo.lockVault();
      widget.onToast('Vault locked for this session');
      _reload();
      return;
    }
    final passphrase = TextEditingController();
    final confirm = TextEditingController();
    final ok = await _formDialog(
      title: configured ? 'Unlock the vault' : 'Configure the vault',
      subtitle: configured
          ? 'The passphrase is used only to derive this session key. It is never written to disk.'
          : 'Choose a passphrase you can remember. It cannot be recovered from the local record.',
      children: (_) => [
        _field('Passphrase', passphrase, obscure: true),
        if (!configured) ...[
          const SizedBox(height: 10),
          _field('Confirm passphrase', confirm, obscure: true),
        ],
      ],
      validate: () {
        if (passphrase.text.isEmpty) return 'A passphrase is required';
        if (!configured && passphrase.text != confirm.text) {
          return 'The passphrases do not match';
        }
        return null;
      },
      actionLabel: configured ? 'Unlock' : 'Configure',
    );
    if (!ok) return;
    if (configured) {
      final unlocked = await _run(
        'Vault unlocked for this session',
        '',
        () async {
          final result = await widget.repo.unlockVault(
            passphrase: passphrase.text,
            actor: widget.actorId,
          );
          if (!result) throw StateError('Passphrase verification failed');
        },
      );
      if (unlocked) setState(() {});
      return;
    }
    await _run(
      'Vault configured and unlocked for this session',
      '',
      () => widget.repo.configureVault(
        passphrase: passphrase.text,
        actor: widget.actorId,
      ),
    );
  }

  Future<void> _openAdd(_VaultData data) async {
    Patient? patient;
    var type = 'lab_report';
    final title = TextEditingController();
    final path = TextEditingController();

    final ok = await _formDialog(
      title: 'Seal a document',
      subtitle: 'Reads a local file on this workstation and stores only AES-256-GCM ciphertext.',
      children: (setDialogState) => [
        DropdownButtonFormField<Patient?>(
          key: ValueKey<String>('vault-patient-${patient?.id ?? 'new'}'),
          initialValue: patient,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Patient', isDense: true),
          items: [
            for (final p in data.patients)
              DropdownMenuItem<Patient?>(
                value: p,
                child: Text('${p.fullName} · ${p.mrn}',
                    overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setDialogState(() => patient = v),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _field('Title', title)),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<String>(
              key: ValueKey<String>('vault-type-$type'),
              initialValue: type,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Type', isDense: true),
              items: const [
                DropdownMenuItem(value: 'lab_report', child: Text('lab report')),
                DropdownMenuItem(value: 'referral', child: Text('referral')),
                DropdownMenuItem(value: 'consent', child: Text('consent')),
                DropdownMenuItem(value: 'imaging', child: Text('imaging')),
                DropdownMenuItem(value: 'other', child: Text('other')),
              ],
              onChanged: (v) => setDialogState(() => type = v ?? 'other'),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        _field('Local file path', path),
      ],
      validate: () {
        if (patient == null) return 'Choose a patient';
        if (title.text.trim().isEmpty) return 'A document title is required';
        if (path.text.trim().isEmpty) return 'Choose a local file path';
        return null;
      },
      actionLabel: 'Seal document',
    );
    if (!ok || patient == null) return;

    final file = File(path.text.trim());
    Uint8List bytes;
    try {
      if (!await file.exists()) throw StateError('File does not exist');
      bytes = await file.readAsBytes();
    } catch (error) {
      widget.onToast('Unable to read file: $error');
      return;
    }
    if (bytes.isEmpty) {
      widget.onToast('The file is empty');
      return;
    }
    await _run(
      'Document sealed in the vault',
      patient!.id,
      () => widget.repo.addVaultDocument(
        patientId: patient!.id,
        title: title.text,
        documentType: type,
        fileName: file.uri.pathSegments.isEmpty
            ? 'document'
            : file.uri.pathSegments.last,
        mimeType: _mimeFor(file.path),
        bytes: bytes,
        actor: widget.actorId,
      ),
    );
  }

  Future<void> _verify(VaultDocument doc) async {
    final ok = await _run(
      'Document integrity verified',
      doc.patientId,
      () async {
        final valid = await widget.repo.verifyVaultDocument(
          doc.id, widget.actorId);
        if (!valid) throw StateError('Integrity check failed; document quarantined');
      },
    );
    if (!ok) _reload();
  }

  Future<void> _read(VaultDocument doc) async {
    Uint8List? bytes;
    final ok = await _run(
      'Document opened and verified',
      doc.patientId,
      () async {
        bytes = await widget.repo.readVaultDocument(doc.id, widget.actorId);
      },
    );
    if (!ok || bytes == null || !mounted) return;
    final preview = doc.mimeType.startsWith('text/') ||
            doc.fileName.toLowerCase().endsWith('.txt') ||
            doc.fileName.toLowerCase().endsWith('.csv')
        ? utf8.decode(bytes!, allowMalformed: true)
        : '${bytes!.length} bytes · ${doc.mimeType}\n'
            'Binary preview is intentionally not rendered in this view.';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(doc.title),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: SelectableText(preview, style: KlonnText.body),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close')),
        ],
      ),
    );
  }

  Future<void> _quarantine(VaultDocument doc) async {
    final reason = TextEditingController();
    final ok = await _formDialog(
      title: 'Quarantine document',
      subtitle: '${doc.title} · stays on the record with its reason.',
      children: (_) => [_field('Reason', reason)],
      validate: () => reason.text.trim().isEmpty
          ? 'A quarantine reason is required'
          : null,
      actionLabel: 'Quarantine',
    );
    if (!ok) return;
    await _run(
      'Document quarantined',
      doc.patientId,
      () => widget.repo.quarantineVaultDocument(
        doc.id, reason: reason.text, actor: widget.actorId),
    );
  }

  Future<bool> _formDialog({
    required String title,
    required String subtitle,
    required List<Widget> Function(StateSetter setDialogState) children,
    required String? Function() validate,
    required String actionLabel,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(subtitle, style: KlonnText.muted),
                  const SizedBox(height: 12),
                  ...children(setDialogState),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel')),
            TextButton(
              onPressed: () {
                final error = validate();
                if (error != null) {
                  widget.onToast(error);
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
    return ok == true;
  }

  static Widget _field(
    String label,
    TextEditingController controller, {
    bool obscure = false,
  }) => TextFormField(
        controller: controller,
        obscureText: obscure,
        decoration: InputDecoration(labelText: label, isDense: true),
      );
}

String _mimeFor(String path) {
  final lower = path.toLowerCase();
  if (lower.endsWith('.pdf')) return 'application/pdf';
  if (lower.endsWith('.txt')) return 'text/plain';
  if (lower.endsWith('.csv')) return 'text/csv';
  if (lower.endsWith('.json')) return 'application/json';
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  return 'application/octet-stream';
}

KTone _tone(String status) => switch (status) {
      'sealed' => KTone.positive,
      'quarantined' => KTone.critical,
      _ => KTone.neutral,
    };

String _date(String? value) {
  if (value == null || value.isEmpty) return '—';
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return value;
  final d = parsed.toLocal();
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

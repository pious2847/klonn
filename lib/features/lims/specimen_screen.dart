import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';

/// LIMS specimen worklist. Collection, accessioning, receipt, rejection and
/// result release are separate, named steps; no status is guessed from a time
/// or from the presence of a result row.
class SpecimenScreen extends StatefulWidget {
  final AppRepository repo;
  final void Function(String message) onToast;
  final void Function(String patientId) onOpenChart;
  final String actorId;
  final bool Function(String patientId) canWrite;

  const SpecimenScreen({
    super.key,
    required this.repo,
    required this.onToast,
    required this.onOpenChart,
    required this.actorId,
    required this.canWrite,
  });

  @override
  State<SpecimenScreen> createState() => _SpecimenScreenState();
}

class _LimsData {
  final List<SpecimenView> specimens;
  final List<Patient> patients;
  final List<LabResultView> results;

  const _LimsData({
    required this.specimens,
    required this.patients,
    required this.results,
  });

  static Future<_LimsData> load(AppRepository repo) async {
    final values = await Future.wait([
      repo.specimenViews(),
      repo.patients(),
      repo.labResultViews(),
    ]);
    return _LimsData(
      specimens: values[0] as List<SpecimenView>,
      patients: values[1] as List<Patient>,
      results: values[2] as List<LabResultView>,
    );
  }
}

class _SpecimenScreenState extends State<SpecimenScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late Future<_LimsData> _future;
  Future<List<SpecimenEvent>>? _events;
  SpecimenView? _selected;
  String _statusFilter = 'All';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    _future = _LimsData.load(widget.repo);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() => _future = _LimsData.load(widget.repo));
    if (_selected != null) {
      setState(() => _events = widget.repo.specimenEvents(_selected!.specimen.id));
    }
  }

  Future<bool> _run(
    String success,
    String patientId,
    Future<void> Function() change,
  ) async {
    if (_busy) return false;
    if (!widget.canWrite(patientId)) {
      widget.onToast('Specimen changes are not permitted for this patient');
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
    return FutureBuilder<_LimsData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError || snap.data == null) {
          return KEmptyState(
            icon: Icons.science_outlined,
            title: 'Unable to load the specimen worklist',
            message: '${snap.error ?? 'Unknown error'}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final data = snap.data!;
        final rows = _statusFilter == 'All'
            ? data.specimens
            : data.specimens
                .where((s) => s.specimen.status == _statusFilter)
                .toList();
        final active = data.specimens.where((s) => !s.specimen.isTerminal).toList();
        final urgent = active.where((s) =>
            s.specimen.priority == 'stat' || s.specimen.priority == 'urgent').toList();
        final resulted = data.specimens
            .where((s) => s.specimen.status == 'resulted').length;
        final rejected = data.specimens
            .where((s) => s.specimen.status == 'rejected').length;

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
                      Text('Laboratory specimens', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text(
                        'Chain of custody from request to result · local record',
                        style: KlonnText.subtitle,
                      ),
                    ],
                  ),
                ),
                KButton('Request specimen', icon: Icons.addchart_outlined,
                    kind: KButtonKind.primary,
                    onTap: _busy ? null : () => _openNew(data)),
              ],
            ),
            const SizedBox(height: 14),
            KStatStrip(
              stats: [
                KStat(label: 'Open specimens', value: '${active.length}',
                    detail: '${data.specimens.length} all-time',
                    icon: Icons.biotech_outlined),
                KStat(label: 'Urgent / STAT', value: '${urgent.length}',
                    detail: 'Priority collection queue',
                    valueColor: urgent.isEmpty ? null : KlonnColors.red,
                    icon: Icons.priority_high_outlined),
                KStat(label: 'Resulted', value: '$resulted',
                    detail: 'Linked to a released result',
                    icon: Icons.fact_check_outlined),
                KStat(label: 'Rejected', value: '$rejected',
                    detail: 'Reason retained with the specimen',
                    icon: Icons.report_problem_outlined),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Status:', style: KlonnText.muted),
                for (final s in const [
                  'All', 'requested', 'collected', 'accessioned',
                  'in_lab', 'resulted', 'rejected',
                ])
                  ChoiceChip(
                    label: Text(s == 'in_lab' ? 'in lab' : s),
                    selected: _statusFilter == s,
                    onSelected: (_) => setState(() => _statusFilter = s),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TabBar(
              controller: _tabs,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: KlonnColors.ink2,
              unselectedLabelColor: KlonnColors.ink3,
              indicatorColor: KlonnColors.teal,
              tabs: [
                Tab(text: 'Worklist (${rows.length})'),
                const Tab(text: 'Chain of custody'),
              ],
            ),
            const SizedBox(height: 12),
            AnimatedBuilder(
              animation: _tabs,
              builder: (context, _) => _tabs.index == 0
                  ? _worklist(data, rows)
                  : _custody(data),
            ),
          ],
        );
      },
    );
  }

  Widget _worklist(_LimsData data, List<SpecimenView> rows) {
    return KDataTable<SpecimenView>(
      key: const ValueKey<String>('specimen-worklist-table'),
      rows: rows,
      searchHint: 'Search patient, test, accession or type…',
      onRowTap: _select,
      trailingWidth: 120,
      emptyTitle: 'No specimens in this view',
      emptyMessage: 'Request a specimen to start a documented chain of custody.',
      columns: [
        KColumn<SpecimenView>(
          label: 'Patient',
          width: 1.25,
          value: (v) => v.patientLabel,
          cell: (v) => Text(v.patientLabel, overflow: TextOverflow.ellipsis),
        ),
        KColumn<SpecimenView>(
          label: 'Test',
          width: 1.35,
          value: (v) => '${v.specimen.testCode} ${v.specimen.testName}',
          cell: (v) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(v.specimen.testName, overflow: TextOverflow.ellipsis),
              Text(v.specimen.testCode, style: KlonnText.muted,
                  overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
        KColumn<SpecimenView>(
          label: 'Type',
          width: 0.9,
          value: (v) => v.specimen.specimenType,
          filterKey: 'type',
          filterOptionsLabel: 'Type',
          cell: (v) => Text(v.specimen.specimenType,
              overflow: TextOverflow.ellipsis),
        ),
        KColumn<SpecimenView>(
          label: 'Accession',
          width: 1,
          value: (v) => v.specimen.accessionNumber ?? '',
          cell: (v) => Text(v.specimen.accessionNumber ?? '—',
              overflow: TextOverflow.ellipsis),
        ),
        KColumn<SpecimenView>(
          label: 'Collected',
          width: 0.9,
          value: (v) => v.specimen.collectedAt ?? '',
          cell: (v) => Text(_date(v.specimen.collectedAt),
              overflow: TextOverflow.ellipsis),
        ),
        KColumn<SpecimenView>(
          label: 'Priority',
          width: 0.75,
          value: (v) => v.specimen.priority,
          filterKey: 'priority',
          filterOptionsLabel: 'Priority',
          cell: (v) => KStatus(v.specimen.priority,
              tone: v.specimen.priority == 'routine'
                  ? KTone.neutral
                  : KTone.critical),
        ),
        KColumn<SpecimenView>(
          label: 'Status',
          width: 0.85,
          value: (v) => v.specimen.status,
          filterKey: 'status',
          filterOptionsLabel: 'Status',
          cell: (v) => KStatus(v.specimen.status, tone: _tone(v.specimen.status)),
        ),
      ],
      trailingActions: (v) {
        final actions = _actionsFor(v.specimen);
        if (actions.isEmpty) return const SizedBox.shrink();
        return PopupMenuButton<String>(
          tooltip: 'Advance specimen',
          onSelected: (action) => _perform(data, v, action),
          itemBuilder: (_) => [
            for (final action in actions)
              PopupMenuItem<String>(value: action, child: Text(action)),
          ],
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Advance', style: TextStyle(fontSize: 11.5)),
                SizedBox(width: 4),
                Icon(Icons.arrow_drop_down, size: 16),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _custody(_LimsData data) {
    final selected = _selected;
    if (selected == null) {
      return KEmptyState(
        icon: Icons.history_toggle_off_outlined,
        title: 'Select a specimen',
        message: 'Choose a row in the worklist to inspect its chain of custody.',
      );
    }
    final s = selected.specimen;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KPanel(
          title: s.testName,
          caption: '${selected.patientLabel} · ${s.specimenType} · '
              '${s.accessionNumber ?? 'no accession'}',
          action: KButton('Open chart', icon: Icons.person_outline,
              onTap: () => widget.onOpenChart(s.patientId)),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              KStatus(s.status, tone: _tone(s.status)),
              KStatus(s.priority, tone: s.priority == 'routine'
                  ? KTone.neutral : KTone.critical),
              if (s.rejectionReason != null)
                Text('Rejected: ${s.rejectionReason}',
                    style: const TextStyle(color: KlonnColors.red)),
              if (s.resultId != null)
                Text('Result: ${s.resultId}', style: KlonnText.muted),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FutureBuilder<List<SpecimenEvent>>(
          future: _events,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return KEmptyState(
                icon: Icons.error_outline,
                title: 'Unable to load custody events',
                message: '${snap.error}',
                action: KButton('Retry', onTap: _reload),
              );
            }
            return KDataTable<SpecimenEvent>(
              key: const ValueKey<String>('specimen-events-table'),
              rows: snap.data ?? const <SpecimenEvent>[],
              searchHint: 'Search transitions, actors or reasons…',
              trailingWidth: 40,
              emptyTitle: 'No custody events',
              emptyMessage: 'Transitions are appended here with an actor and reason.',
              columns: [
                KColumn<SpecimenEvent>(
                  label: 'When',
                  width: 1,
                  value: (e) => e.occurredAt,
                  cell: (e) => Text(_date(e.occurredAt),
                      overflow: TextOverflow.ellipsis),
                ),
                KColumn<SpecimenEvent>(
                  label: 'Transition',
                  width: 1.1,
                  value: (e) => '${e.fromStatus} → ${e.toStatus}',
                  cell: (e) => Text(
                    e.fromStatus.isEmpty
                        ? e.toStatus
                        : '${e.fromStatus} → ${e.toStatus}',
                    overflow: TextOverflow.ellipsis),
                ),
                KColumn<SpecimenEvent>(
                  label: 'Actor',
                  width: 0.9,
                  value: (e) => e.actor,
                  cell: (e) => Text(e.actor, overflow: TextOverflow.ellipsis),
                ),
                KColumn<SpecimenEvent>(
                  label: 'Reason',
                  width: 2,
                  value: (e) => e.reason,
                  cell: (e) => Text(e.reason.isEmpty ? '—' : e.reason,
                      overflow: TextOverflow.ellipsis),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  void _select(SpecimenView view) {
    setState(() {
      _selected = view;
      _events = widget.repo.specimenEvents(view.specimen.id);
    });
    _tabs.animateTo(1);
  }

  List<String> _actionsFor(LabSpecimen s) => switch (s.status) {
        'requested' => const ['Collect', 'Reject'],
        'collected' => const ['Accession', 'Reject'],
        'accessioned' => const ['Receive', 'Reject'],
        'in_lab' => const ['Result', 'Reject'],
        _ => const <String>[],
      };

  Future<void> _perform(_LimsData data, SpecimenView view, String action) async {
    final s = view.specimen;
    switch (action) {
      case 'Collect':
        await _run('Specimen collected', s.patientId,
            () => widget.repo.collectSpecimen(s.id, actor: widget.actorId));
      case 'Accession':
        final number = await _runAccession(s);
        if (number != null) widget.onToast('Accession $number assigned');
      case 'Receive':
        await _run('Specimen received in laboratory', s.patientId,
            () => widget.repo.receiveSpecimen(s.id, actor: widget.actorId));
      case 'Reject':
        await _openReject(s);
      case 'Result':
        await _openResult(data, s);
    }
  }

  Future<String?> _runAccession(LabSpecimen s) async {
    if (_busy) return null;
    if (!widget.canWrite(s.patientId)) {
      widget.onToast('Specimen changes are not permitted for this patient');
      return null;
    }
    setState(() => _busy = true);
    try {
      final number = await widget.repo.accessionSpecimen(
        s.id, actor: widget.actorId);
      _reload();
      return number;
    } catch (error) {
      widget.onToast('Action not completed: $error');
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openReject(LabSpecimen s) async {
    final reason = TextEditingController();
    final ok = await _formDialog(
      title: 'Reject specimen',
      subtitle: '${s.testName} · ${s.specimenType}',
      children: (_) => [
        _field('Rejection reason', reason),
        const SizedBox(height: 8),
        const Text(
          'The specimen stays on the record with its reason; it cannot be reopened.',
          style: KlonnText.muted,
        ),
      ],
      validate: () => reason.text.trim().isEmpty
          ? 'A rejection reason is required'
          : null,
      actionLabel: 'Reject specimen',
    );
    if (!ok) return;
    await _run('Specimen rejected with reason', s.patientId,
        () => widget.repo.rejectSpecimen(
          s.id, reason: reason.text, actor: widget.actorId));
  }

  Future<void> _openResult(_LimsData data, LabSpecimen s) async {
    final candidates = data.results
        .where((r) => r.patientId == s.patientId && r.testCode == s.testCode)
        .toList();
    if (candidates.isEmpty) {
      widget.onToast('No matching released result exists for this patient');
      return;
    }
    LabResultView? chosen = candidates.first;
    final ok = await _formDialog(
      title: 'Link a released result',
      subtitle: '${s.testName} · ${s.accessionNumber ?? 'no accession'}',
      children: (setDialogState) => [
        DropdownButtonFormField<LabResultView>(
          key: const ValueKey<String>('specimen-result-choice'),
          initialValue: chosen,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Result', isDense: true),
          items: [
            for (final r in candidates)
              DropdownMenuItem<LabResultView>(
                value: r,
                child: Text('${r.value} ${r.unit} · ${_date(r.resultedAt)}',
                    overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setDialogState(() => chosen = v),
        ),
      ],
      validate: () => chosen == null ? 'Choose a result' : null,
      actionLabel: 'Link result',
    );
    if (!ok || chosen == null) return;
    await _run('Result linked and specimen resulted', s.patientId,
        () => widget.repo.markSpecimenResulted(
          s.id, resultId: chosen!.id, actor: widget.actorId));
  }

  Future<void> _openNew(_LimsData data) async {
    Patient? patient;
    var type = 'Whole blood';
    var priority = 'routine';
    final code = TextEditingController();
    final name = TextEditingController();
    final container = TextEditingController(text: 'EDTA');
    final notes = TextEditingController();

    final ok = await _formDialog(
      title: 'Request a specimen',
      subtitle: 'Nothing is collected until the collection step is recorded.',
      children: (setDialogState) => [
        DropdownButtonFormField<Patient?>(
          key: ValueKey<String>('specimen-patient-${patient?.id ?? 'new'}'),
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
          Expanded(child: _field('Test code', code)),
          const SizedBox(width: 8),
          Expanded(child: _field('Test name', name)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              key: ValueKey<String>('specimen-type-$type'),
              initialValue: type,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Specimen', isDense: true),
              items: [
                for (final t in const [
                  'Whole blood', 'Plasma', 'Serum', 'Urine',
                  'Sputum', 'CSF', 'Stool', 'Swab',
                ])
                  DropdownMenuItem<String>(value: t, child: Text(t)),
              ],
              onChanged: (v) => setDialogState(() => type = v ?? type),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: _field('Container', container)),
        ]),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          key: ValueKey<String>('specimen-priority-$priority'),
          initialValue: priority,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Priority', isDense: true),
          items: const [
            DropdownMenuItem(value: 'routine', child: Text('routine')),
            DropdownMenuItem(value: 'urgent', child: Text('urgent')),
            DropdownMenuItem(value: 'stat', child: Text('stat')),
          ],
          onChanged: (v) => setDialogState(() => priority = v ?? 'routine'),
        ),
        const SizedBox(height: 10),
        _field('Notes (optional)', notes),
      ],
      validate: () {
        if (patient == null) return 'Choose a patient';
        if (code.text.trim().isEmpty || name.text.trim().isEmpty) {
          return 'A test code and name are required';
        }
        return null;
      },
      actionLabel: 'Request specimen',
    );
    if (!ok || patient == null) return;
    await _run(
      'Specimen requested',
      patient!.id,
      () => widget.repo.createSpecimen(
        patientId: patient!.id,
        testCode: code.text,
        testName: name.text,
        specimenType: type,
        container: container.text,
        priority: priority,
        notes: notes.text,
        actor: widget.actorId,
      ),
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

  static Widget _field(String label, TextEditingController controller) =>
      TextFormField(
        controller: controller,
        decoration: InputDecoration(labelText: label, isDense: true),
      );
}

String _date(String? value) {
  if (value == null || value.isEmpty) return '—';
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return value;
  final d = parsed.toLocal();
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

KTone _tone(String status) => switch (status) {
      'resulted' => KTone.positive,
      'rejected' => KTone.critical,
      'in_lab' => KTone.info,
      'accessioned' => KTone.brand,
      'collected' => KTone.warning,
      _ => KTone.neutral,
    };

import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';

/// Nursing depth worklist: refused/withheld doses, IV therapy, risk
/// assessments, fluid balance, signed nursing notes and shift handover.
/// Everything is attributed, audited and append-only.
class NursingScreen extends StatefulWidget {
  final AppRepository repo;
  final void Function(String message) onToast;
  final void Function(String patientId) onOpenChart;
  final String actorId;
  final bool Function(String patientId) canWrite;

  const NursingScreen({
    super.key,
    required this.repo,
    required this.onToast,
    required this.onOpenChart,
    required this.actorId,
    required this.canWrite,
  });

  @override
  State<NursingScreen> createState() => _NursingScreenState();
}

class _NursingData {
  final List<NursingView> patients;
  final List<RiskAssessment> risks;
  final List<FluidBalanceEntry> fluids;
  final List<NursingDoseEvent> doseEvents;
  final List<IvRecord> ivs;
  final List<NursingNote> notes;
  final List<ShiftHandover> handovers;

  const _NursingData({
    required this.patients,
    required this.risks,
    required this.fluids,
    required this.doseEvents,
    required this.ivs,
    required this.notes,
    required this.handovers,
  });

  static Future<_NursingData> load(AppRepository repo) async {
    final views = await repo.nursingViews();
    final lists = await Future.wait([
      for (final v in views) repo.riskAssessments(v.patient.id),
      for (final v in views) repo.fluidEntries(v.patient.id),
      for (final v in views) repo.doseEvents(v.patient.id),
      for (final v in views) repo.ivRecords(v.patient.id),
      for (final v in views) repo.nursingNotes(v.patient.id),
      for (final v in views) repo.handovers(v.patient.id),
    ]);
    List<T> pick<T>(int group) => [
          for (var i = 0; i < views.length; i++) ...lists[group * views.length + i] as List<T>,
        ];
    return _NursingData(
      patients: views,
      risks: pick<RiskAssessment>(0),
      fluids: pick<FluidBalanceEntry>(1),
      doseEvents: pick<NursingDoseEvent>(2),
      ivs: pick<IvRecord>(3),
      notes: pick<NursingNote>(4),
      handovers: pick<ShiftHandover>(5),
    );
  }
}

class _NursingScreenState extends State<NursingScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late Future<_NursingData> _future;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this);
    _future = _NursingData.load(widget.repo);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() { _future = _NursingData.load(widget.repo); });
  }

  Future<bool> _run(
    String success,
    String patientId,
    Future<void> Function() change,
  ) async {
    if (_busy) return false;
    if (!widget.canWrite(patientId)) {
      widget.onToast('Nursing changes are not permitted for this patient');
      return false;
    }
    setState(() { _busy = true; });
    try {
      await change();
      widget.onToast(success);
      _reload();
      return true;
    } catch (error) {
      widget.onToast('Action not completed: $error');
      return false;
    } finally {
      if (mounted) setState(() { _busy = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_NursingData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError || snap.data == null) {
          return KEmptyState(
            icon: Icons.monitor_heart_outlined,
            title: 'Unable to load nursing worklist',
            message: '${snap.error ?? 'Unknown error'}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final d = snap.data!;
        final running = d.ivs.where((i) => i.isRunning).length;
        final highRisks = d.risks.where((r) => r.category == 'high').length;
        final openHand = d.handovers.where((h) => !h.isAcknowledged).length;
        final net = d.fluids.fold<int>(0, (s, e) => s + e.netMl);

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
                      Text('Nursing', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text(
                        'Refused & withheld doses · IV therapy · risk assessments · fluid balance · handover',
                        style: KlonnText.subtitle,
                      ),
                    ],
                  ),
                ),
                KButton('Risk assessment', icon: Icons.fact_check_outlined,
                    onTap: _busy ? null : () => _openRisk(d)),
                const SizedBox(width: 8),
                KButton('Fluid entry', icon: Icons.water_drop_outlined,
                    onTap: _busy ? null : () => _openFluid(d)),
              ],
            ),
            const SizedBox(height: 14),
            KStatStrip(
              stats: [
                KStat(label: 'Running IVs', value: '$running',
                    detail: 'Active infusion lines', icon: Icons.vaccines_outlined),
                KStat(label: 'High risk', value: '$highRisks',
                    detail: 'Latest assessments',
                    valueColor: highRisks == 0 ? null : KlonnColors.red,
                    icon: Icons.warning_amber_rounded),
                KStat(label: 'Open handovers', value: '$openHand',
                    detail: 'Awaiting acknowledgement',
                    valueColor: openHand == 0 ? null : KlonnColors.gold,
                    icon: Icons.swap_horiz_outlined),
                KStat(label: 'Net fluid', value: '${net >= 0 ? '+' : ''}$net ml',
                    detail: 'Cumulative recorded',
                    icon: Icons.water_drop_outlined),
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
                Tab(text: 'Patients (${d.patients.length})'),
                Tab(text: 'Risks & fluid (${d.risks.length})'),
                Tab(text: 'Notes (${d.notes.length})'),
                Tab(text: 'Handover (${d.handovers.length})'),
              ],
            ),
            const SizedBox(height: 12),
            AnimatedBuilder(
              animation: _tabs,
              builder: (context, _) => switch (_tabs.index) {
                0 => _patientsTab(d),
                1 => _risksTab(d),
                2 => _notesTab(d),
                _ => _handoversTab(d),
              },
            ),
          ],
        );
      },
    );
  }

  Widget _patientsTab(_NursingData d) {
    return KDataTable<NursingView>(
      key: const ValueKey<String>('nursing-patients-table'),
      rows: d.patients,
      searchHint: 'Search patient or MRN…',
      emptyTitle: 'No patients',
      emptyMessage: 'Register a patient to begin nursing documentation.',
      trailingWidth: 220,
      onRowTap: (v) => widget.onOpenChart(v.patient.id),
      columns: [
        KColumn<NursingView>(
          label: 'Patient', width: 1.5,
          value: (v) => v.patient.fullName,
          cell: (v) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(v.patient.fullName, overflow: TextOverflow.ellipsis),
              Text(v.patient.mrn, style: KlonnText.muted, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
        KColumn<NursingView>(
          label: 'Running IV', width: 0.7,
          value: (v) => '${v.runningIv}',
          cell: (v) => KStatus('${v.runningIv}', tone: v.runningIv > 0 ? KTone.info : KTone.neutral),
        ),
        KColumn<NursingView>(
          label: 'High risks', width: 0.7,
          value: (v) => '${v.highRisks}',
          cell: (v) => KStatus('${v.highRisks}', tone: v.highRisks > 0 ? KTone.critical : KTone.neutral),
        ),
        KColumn<NursingView>(
          label: 'Open handover', width: 0.8,
          value: (v) => '${v.openHandovers}',
          cell: (v) => KStatus('${v.openHandovers}', tone: v.openHandovers > 0 ? KTone.warning : KTone.neutral),
        ),
        KColumn<NursingView>(
          label: 'Net fluid', width: 0.8,
          value: (v) => '${v.netFluid}',
          cell: (v) => Text('${v.netFluid >= 0 ? '+' : ''}${v.netFluid} ml', overflow: TextOverflow.ellipsis),
        ),
      ],
      trailingActions: (v) => KButton('Open chart',
          onTap: () => widget.onOpenChart(v.patient.id)),
    );
  }

  Widget _risksTab(_NursingData d) {
    final names = {for (final v in d.patients) v.patient.id: v.patient.fullName};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KDataTable<RiskAssessment>(
          key: const ValueKey<String>('nursing-risks-table'),
          rows: d.risks,
          searchHint: 'Search assessment type or patient…',
          trailingWidth: 140,
          emptyTitle: 'No risk assessments',
          emptyMessage: 'Record a falls, pressure, VTE, NEWS2 or nutrition assessment.',
          columns: [
            KColumn<RiskAssessment>(
              label: 'Patient', width: 1.2,
              value: (r) => names[r.patientId] ?? r.patientId,
              cell: (r) => Text(names[r.patientId] ?? r.patientId, overflow: TextOverflow.ellipsis),
            ),
            KColumn<RiskAssessment>(
              label: 'Type', width: 0.9,
              value: (r) => r.assessmentType,
              cell: (r) => Text(r.assessmentType, overflow: TextOverflow.ellipsis),
            ),
            KColumn<RiskAssessment>(
              label: 'Score', width: 0.5,
              value: (r) => '${r.score}',
              cell: (r) => Text('${r.score}'),
            ),
            KColumn<RiskAssessment>(
              label: 'Band', width: 0.7,
              value: (r) => r.category,
              cell: (r) => KStatus(r.category,
                  tone: r.category == 'high'
                      ? KTone.critical
                      : r.category == 'moderate'
                          ? KTone.warning
                          : KTone.positive),
            ),
            KColumn<RiskAssessment>(
              label: 'Assessed', width: 0.8,
              value: (r) => r.assessedAt,
              cell: (r) => Text(_date(r.assessedAt), overflow: TextOverflow.ellipsis),
            ),
          ],
          trailingActions: (r) => KButton('View',
              onTap: () => widget.onOpenChart(r.patientId)),
        ),
        const SizedBox(height: 16),
        KDataTable<FluidBalanceEntry>(
          key: const ValueKey<String>('nursing-fluids-table'),
          rows: d.fluids,
          searchHint: 'Search fluid type or patient…',
          emptyTitle: 'No fluid balance entries',
          emptyMessage: 'Record intake and output to track net balance.',
          columns: [
            KColumn<FluidBalanceEntry>(
              label: 'Patient', width: 1.2,
              value: (e) => names[e.patientId] ?? e.patientId,
              cell: (e) => Text(names[e.patientId] ?? e.patientId, overflow: TextOverflow.ellipsis),
            ),
            KColumn<FluidBalanceEntry>(
              label: 'Intake', width: 0.6,
              value: (e) => '${e.intakeMl}',
              cell: (e) => Text('${e.intakeMl} ml'),
            ),
            KColumn<FluidBalanceEntry>(
              label: 'Output', width: 0.6,
              value: (e) => '${e.outputMl}',
              cell: (e) => Text('${e.outputMl} ml'),
            ),
            KColumn<FluidBalanceEntry>(
              label: 'Net', width: 0.6,
              value: (e) => '${e.netMl}',
              cell: (e) => Text('${e.netMl >= 0 ? '+' : ''}${e.netMl} ml'),
            ),
            KColumn<FluidBalanceEntry>(
              label: 'Type', width: 0.8,
              value: (e) => e.fluidType,
              cell: (e) => Text(e.fluidType.isEmpty ? e.route : e.fluidType, overflow: TextOverflow.ellipsis),
            ),
            KColumn<FluidBalanceEntry>(
              label: 'Recorded', width: 0.8,
              value: (e) => e.recordedAt,
              cell: (e) => Text(_date(e.recordedAt), overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ],
    );
  }

  Widget _notesTab(_NursingData d) {
    final names = {for (final v in d.patients) v.patient.id: v.patient.fullName};
    final doseNames = {for (final v in d.patients) v.patient.id: v.patient.fullName};
    final ivNames = {for (final v in d.patients) v.patient.id: v.patient.fullName};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KDataTable<NursingNote>(
          key: const ValueKey<String>('nursing-notes-table'),
          rows: d.notes,
          searchHint: 'Search nursing notes…',
          trailingWidth: 190,
          emptyTitle: 'No nursing notes',
          emptyMessage: 'Draft a nursing note, sign it, and amend only when necessary.',
          columns: [
            KColumn<NursingNote>(
              label: 'Patient', width: 1.2,
              value: (n) => names[n.patientId] ?? n.patientId,
              cell: (n) => Text(names[n.patientId] ?? n.patientId, overflow: TextOverflow.ellipsis),
            ),
            KColumn<NursingNote>(
              label: 'Type', width: 0.8,
              value: (n) => n.noteType,
              cell: (n) => Text(n.noteType, overflow: TextOverflow.ellipsis),
            ),
            KColumn<NursingNote>(
              label: 'Assessment', width: 1.7,
              value: (n) => n.assessment,
              cell: (n) => Text(n.assessment.isEmpty ? '—' : n.assessment, overflow: TextOverflow.ellipsis),
            ),
            KColumn<NursingNote>(
              label: 'Status', width: 0.7,
              value: (n) => n.status,
              cell: (n) => KStatus(n.status,
                  tone: n.isSigned ? KTone.positive : KTone.warning),
            ),
            KColumn<NursingNote>(
              label: 'Authored', width: 0.8,
              value: (n) => n.authoredAt,
              cell: (n) => Text(_date(n.authoredAt), overflow: TextOverflow.ellipsis),
            ),
          ],
          trailingActions: (n) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!n.isSigned)
                KButton('Sign', onTap: _busy ? null : () => _signNote(n)),
              const SizedBox(width: 6),
              KButton('View',
                  onTap: () => widget.onOpenChart(n.patientId)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        KDataTable<NursingDoseEvent>(
          key: const ValueKey<String>('nursing-dose-table'),
          rows: d.doseEvents,
          searchHint: 'Search withheld or refused doses…',
          trailingWidth: 140,
          emptyTitle: 'No withheld or refused doses',
          emptyMessage: 'Record a dose that was not administered with a reason.',
          columns: [
            KColumn<NursingDoseEvent>(
              label: 'Patient', width: 1.1,
              value: (e) => doseNames[e.patientId] ?? e.patientId,
              cell: (e) => Text(doseNames[e.patientId] ?? e.patientId, overflow: TextOverflow.ellipsis),
            ),
            KColumn<NursingDoseEvent>(
              label: 'Drug', width: 1.2,
              value: (e) => e.drugName,
              cell: (e) => Text(e.drugName, overflow: TextOverflow.ellipsis),
            ),
            KColumn<NursingDoseEvent>(
              label: 'Action', width: 0.8,
              value: (e) => e.action,
              cell: (e) => KStatus(e.action,
                  tone: e.action == 'refused' ? KTone.critical : KTone.warning),
            ),
            KColumn<NursingDoseEvent>(
              label: 'Reason', width: 1.6,
              value: (e) => e.reason,
              cell: (e) => Text(e.reason, overflow: TextOverflow.ellipsis),
            ),
            KColumn<NursingDoseEvent>(
              label: 'When', width: 0.8,
              value: (e) => e.occurredAt,
              cell: (e) => Text(_date(e.occurredAt), overflow: TextOverflow.ellipsis),
            ),
          ],
          trailingActions: (e) => KButton('Chart',
              onTap: () => widget.onOpenChart(e.patientId)),
        ),
        const SizedBox(height: 16),
        KDataTable<IvRecord>(
          key: const ValueKey<String>('nursing-iv-table'),
          rows: d.ivs,
          searchHint: 'Search IV solution, site or patient…',
          trailingWidth: 150,
          emptyTitle: 'No IV records',
          emptyMessage: 'Start an infusion to track a running IV.',
          columns: [
            KColumn<IvRecord>(
              label: 'Patient', width: 1.1,
              value: (i) => ivNames[i.patientId] ?? i.patientId,
              cell: (i) => Text(ivNames[i.patientId] ?? i.patientId, overflow: TextOverflow.ellipsis),
            ),
            KColumn<IvRecord>(
              label: 'Solution', width: 1.3,
              value: (i) => i.solution,
              cell: (i) => Text(i.solution, overflow: TextOverflow.ellipsis),
            ),
            KColumn<IvRecord>(
              label: 'Rate', width: 0.7,
              value: (i) => '${i.rateMlPerHour}',
              cell: (i) => Text('${i.rateMlPerHour.toStringAsFixed(0)} ml/h'),
            ),
            KColumn<IvRecord>(
              label: 'Site', width: 0.9,
              value: (i) => i.site,
              cell: (i) => Text(i.site.isEmpty ? '—' : i.site, overflow: TextOverflow.ellipsis),
            ),
            KColumn<IvRecord>(
              label: 'Status', width: 0.8,
              value: (i) => i.status,
              cell: (i) => KStatus(i.status,
                  tone: i.isRunning ? KTone.info : KTone.neutral),
            ),
          ],
          trailingActions: (i) => i.isRunning
              ? KButton('Stop', onTap: _busy ? null : () => _stopIv(i))
              : KButton('Chart', onTap: () => widget.onOpenChart(i.patientId)),
        ),
      ],
    );
  }

  Widget _handoversTab(_NursingData d) {
    final names = {for (final v in d.patients) v.patient.id: v.patient.fullName};
    return KDataTable<ShiftHandover>(
      key: const ValueKey<String>('nursing-handover-table'),
      rows: d.handovers,
      searchHint: 'Search handover summary or patient…',
      trailingWidth: 150,
      emptyTitle: 'No shift handovers',
      emptyMessage: 'Create a handover at the end of a shift for safe continuation of care.',
      columns: [
        KColumn<ShiftHandover>(
          label: 'Patient', width: 1.2,
          value: (h) => names[h.patientId] ?? h.patientId,
          cell: (h) => Text(names[h.patientId] ?? h.patientId, overflow: TextOverflow.ellipsis),
        ),
        KColumn<ShiftHandover>(
          label: 'Shift', width: 0.7,
          value: (h) => h.shift,
          cell: (h) => Text(h.shift, overflow: TextOverflow.ellipsis),
        ),
        KColumn<ShiftHandover>(
          label: 'Summary', width: 2.0,
          value: (h) => h.summary,
          cell: (h) => Text(h.summary, overflow: TextOverflow.ellipsis),
        ),
        KColumn<ShiftHandover>(
          label: 'Status', width: 0.9,
          value: (h) => h.status,
          cell: (h) => KStatus(h.status,
              tone: h.isAcknowledged ? KTone.positive : KTone.warning),
        ),
        KColumn<ShiftHandover>(
          label: 'Created', width: 0.8,
          value: (h) => h.createdAt,
          cell: (h) => Text(_date(h.createdAt), overflow: TextOverflow.ellipsis),
        ),
      ],
      trailingActions: (h) => h.isAcknowledged
          ? KButton('Chart', onTap: () => widget.onOpenChart(h.patientId))
          : KButton('Acknowledge',
              onTap: _busy ? null : () => _ackHandover(h)),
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
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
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

  Future<void> _signNote(NursingNote n) async {
    final ok = await _formDialog(
      title: 'Sign nursing note',
      subtitle: 'A signed note is immutable. Further changes must be amendments.',
      children: (_) => const [SizedBox(height: 1)],
      validate: () => null,
      actionLabel: 'Sign',
    );
    if (!ok) return;
    await _run('Nursing note signed', n.patientId, () async {
      await widget.repo.signNursingNote(n.id, actor: widget.actorId);
    });
  }

  Future<void> _stopIv(IvRecord iv) async {
    final reason = TextEditingController();
    final ok = await _formDialog(
      title: 'Stop IV therapy',
      subtitle: '${iv.solution} · ${iv.rateMlPerHour.toStringAsFixed(0)} ml/h',
      children: (_) => [_field('Reason', reason)],
      validate: () => reason.text.trim().isEmpty ? 'A reason is required' : null,
      actionLabel: 'Stop IV',
    );
    if (!ok) return;
    await _run('IV stopped', iv.patientId, () async {
      await widget.repo.stopIv(iv.id, reason: reason.text, actor: widget.actorId);
    });
  }

  Future<void> _ackHandover(ShiftHandover h) async {
    await _run('Handover acknowledged', h.patientId, () async {
      await widget.repo.acknowledgeHandover(h.id, actor: widget.actorId);
    });
  }

  Future<void> _openRisk(_NursingData d) async {
    Patient? patient = d.patients.isEmpty ? null : d.patients.first.patient;
    String type = 'falls';
    final score = TextEditingController();
    final findings = TextEditingController();
    final actions = TextEditingController();
    final ok = await _formDialog(
      title: 'Record risk assessment',
      subtitle: 'Scores compute a low / moderate / high band; high risk is flagged.',
      children: (setDialogState) => [
        DropdownButtonFormField<Patient>(
          key: const ValueKey<String>('nursing-risk-patient'),
          initialValue: patient,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Patient', isDense: true),
          items: [
            for (final v in d.patients)
              DropdownMenuItem(value: v.patient, child: Text(v.patient.fullName, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setDialogState(() { patient = v; }),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: const ValueKey<String>('nursing-risk-type'),
          initialValue: type,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Assessment type', isDense: true),
          items: const [
            DropdownMenuItem(value: 'falls', child: Text('Falls')),
            DropdownMenuItem(value: 'pressure', child: Text('Pressure injury')),
            DropdownMenuItem(value: 'vte', child: Text('VTE')),
            DropdownMenuItem(value: 'news2', child: Text('NEWS2')),
            DropdownMenuItem(value: 'ewscore', child: Text('EWS')),
            DropdownMenuItem(value: 'nutrition', child: Text('Nutrition')),
          ],
          onChanged: (v) => setDialogState(() { type = v ?? 'falls'; }),
        ),
        const SizedBox(height: 8),
        _field('Score', score, type: TextInputType.number),
        const SizedBox(height: 8),
        _field('Findings', findings),
        const SizedBox(height: 8),
        _field('Actions', actions),
      ],
      validate: () {
        if (patient == null) return 'Select a patient';
        if (int.tryParse(score.text.trim()) == null) return 'Score must be a number';
        if ((int.tryParse(score.text.trim()) ?? 0) < 0) return 'Score cannot be negative';
        return null;
      },
      actionLabel: 'Record',
    );
    if (!ok) return;
    final chosen = patient!;
    await _run('Risk assessment recorded', chosen.id, () async {
      await widget.repo.recordRiskAssessment(
        patientId: chosen.id, assessmentType: type,
        score: int.parse(score.text.trim()), findings: findings.text,
        actions: actions.text, actor: widget.actorId,
      );
    });
  }

  Future<void> _openFluid(_NursingData d) async {
    Patient? patient = d.patients.isEmpty ? null : d.patients.first.patient;
    final intake = TextEditingController();
    final output = TextEditingController();
    final type = TextEditingController();
    String route = 'oral';
    final ok = await _formDialog(
      title: 'Record fluid balance',
      subtitle: 'Net balance is derived from intake minus output.',
      children: (setDialogState) => [
        DropdownButtonFormField<Patient>(
          key: const ValueKey<String>('nursing-fluid-patient'),
          initialValue: patient,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Patient', isDense: true),
          items: [
            for (final v in d.patients)
              DropdownMenuItem(value: v.patient, child: Text(v.patient.fullName, overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) => setDialogState(() { patient = v; }),
        ),
        const SizedBox(height: 8),
        _field('Intake (ml)', intake, type: TextInputType.number),
        const SizedBox(height: 8),
        _field('Output (ml)', output, type: TextInputType.number),
        const SizedBox(height: 8),
        _field('Fluid type', type),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: const ValueKey<String>('nursing-fluid-route'),
          initialValue: route,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Route', isDense: true),
          items: const [
            DropdownMenuItem(value: 'oral', child: Text('Oral')),
            DropdownMenuItem(value: 'iv', child: Text('IV')),
            DropdownMenuItem(value: 'urine', child: Text('Urine')),
            DropdownMenuItem(value: 'drain', child: Text('Drain')),
          ],
          onChanged: (v) => setDialogState(() { route = v ?? 'oral'; }),
        ),
      ],
      validate: () {
        if (patient == null) return 'Select a patient';
        final i = int.tryParse(intake.text.trim().isEmpty ? '0' : intake.text.trim());
        final o = int.tryParse(output.text.trim().isEmpty ? '0' : output.text.trim());
        if (i == null || o == null) return 'Volumes must be numbers';
        if (i == 0 && o == 0) return 'Enter an intake or output volume';
        return null;
      },
      actionLabel: 'Record',
    );
    if (!ok) return;
    final chosen = patient!;
    final i = int.tryParse(intake.text.trim().isEmpty ? '0' : intake.text.trim()) ?? 0;
    final o = int.tryParse(output.text.trim().isEmpty ? '0' : output.text.trim()) ?? 0;
    await _run('Fluid entry recorded', chosen.id, () async {
      await widget.repo.recordFluidEntry(
        patientId: chosen.id, intakeMl: i, outputMl: o,
        fluidType: type.text, route: route, actor: widget.actorId,
      );
    });
  }

  static Widget _field(String label, TextEditingController controller,
          {TextInputType? type}) =>
      TextFormField(
        controller: controller,
        keyboardType: type,
        decoration: InputDecoration(labelText: label, isDense: true),
      );

  static String _date(String? value) {
    if (value == null || value.isEmpty) return '—';
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return value;
    final d = parsed.toLocal();
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }
}

import 'package:flutter/material.dart';

import '../authz/authz_models.dart';
import '../data/app_repository.dart';
import '../design/components.dart';
import '../design/k_data_table.dart';
import '../design/klonn_tokens.dart';
import '../domain/clinical_templates.dart';
import '../domain/icd10_catalog.dart';
import '../domain/disease_programmes.dart';
import '../domain/models.dart';
import '../state/app_state.dart';
import '../features/patients/chart_data.dart';

/// Full patient chart. Every section is read from the local clinical record;
/// authorization remains explainable and field-level. Sensitive notes and
/// consent entries are withheld unless `viewSensitive` is explicitly allowed.
class ChartScreen extends StatefulWidget {
  final AppState app;
  final AppRepository repo;
  final String patientId;
  final AuthzDecision recordDecision;
  final AuthzDecision sensitiveDecision;
  final void Function(String msg) onToast;

  const ChartScreen({
    super.key,
    required this.app,
    required this.repo,
    required this.patientId,
    required this.recordDecision,
    required this.sensitiveDecision,
    required this.onToast,
  });

  @override
  State<ChartScreen> createState() => _ChartScreenState();
}

class _ChartScreenState extends State<ChartScreen> {
  late Future<ChartData> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = ChartData.load(widget.repo, widget.patientId);
    });
  }

  bool get canViewRecord => widget.recordDecision.allowed;
  bool get canViewSensitive => widget.sensitiveDecision.allowed;

  Future<void> _audit(String action, String reason) async {
    try {
      await widget.repo.appendAudit(
        actorId: widget.app.role.authzUserId,
        actorName: widget.app.role.name,
        action: action,
        patientId: widget.patientId,
        policyId: 'clinical-documentation',
        allowed: true,
        reason: reason,
        context: '{"source":"chart","node":"WS-04"}',
      );
    } catch (_) {
      // A failed audit write never blocks a clinical interaction.
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ChartData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError || snap.data == null) {
          return KEmptyState(
            icon: Icons.folder_off_outlined,
            title: 'Unable to open the chart',
            message: '${snap.error ?? 'Unknown error'}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final d = snap.data!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _header(d),
            const SizedBox(height: 14),
            _decisionStrip(),
            if (!canViewRecord) ...[
              const SizedBox(height: 14),
              _deniedPanel(),
            ] else ...[
              if (!canViewSensitive) ...[
                const SizedBox(height: 14),
                _sensitiveBanner(),
              ],
              const SizedBox(height: 14),
              _stats(d),
              const SizedBox(height: 16),
              _body(d),
              const SizedBox(height: 16),
              _timeline(d),
            ],
          ],
        );
      },
    );
  }

  Widget _header(ChartData d) {
    final encounter = d.encounters.isEmpty ? null : d.encounters.first;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(d.patient.fullName, style: KlonnText.title),
              const SizedBox(height: 3),
              Text(
                '${d.patient.mrn} · ${d.patient.age}y · ${d.patient.sex} · '
                '${encounter?.ward ?? 'No active encounter'}'
                '${encounter?.bed != null ? ' · Bed ${encounter!.bed}' : ''}',
                style: KlonnText.subtitle,
              ),
            ],
          ),
        ),
        KButton('Record vitals', icon: Icons.monitor_heart_outlined, onTap: () => _recordVitals(d)),
        const SizedBox(width: 8),
        KButton('New note', icon: Icons.note_add_outlined,
            kind: KButtonKind.primary, onTap: () => _newNote(d)),
      ],
    );
  }

  Widget _decisionStrip() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        KStatus('viewRecord · ${canViewRecord ? 'allow' : 'deny'}',
            tone: canViewRecord ? KTone.positive : KTone.critical),
        KStatus('viewSensitive · ${canViewSensitive ? 'allow' : 'deny'}',
            tone: canViewSensitive ? KTone.positive : KTone.warning),
        const SizedBox(width: 4),
        Text(
          '${widget.recordDecision.policyId} · ${widget.recordDecision.reason}',
          style: KlonnText.muted,
        ),
      ],
    );
  }

  Widget _deniedPanel() {
    return KPanel(
      title: 'Record access withheld',
      caption: 'The facility defines who may view which record',
      child: Row(
        children: [
          const Icon(Icons.lock_outline, size: 20, color: KlonnColors.red),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '${widget.recordDecision.reason} (${widget.recordDecision.policyId}). '
              'No clinical fields have been loaded. Emergency access remains available '
              'through break-glass and is audited.',
              style: KlonnText.body,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sensitiveBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: KlonnColors.goldSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFECD8A6)),
      ),
      child: Row(
        children: [
          const Icon(Icons.visibility_off_outlined, size: 16, color: KlonnColors.gold),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Sensitive fields withheld: ${widget.sensitiveDecision.reason} '
              '(${widget.sensitiveDecision.policyId}).',
              style: const TextStyle(fontSize: 12, color: Color(0xFF6D5212)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stats(ChartData d) {
    final v = d.latestVital;
    return KStatStrip(stats: [
      KStat(
        label: 'Latest BP',
        value: v?.systolic != null && v?.diastolic != null
            ? '${v!.systolic}/${v.diastolic}'
            : '—',
        detail: v == null ? 'No observations' : '${_when(v.recordedAt)} · mmHg',
        valueColor: v != null && v.needsReview ? KlonnColors.red : null,
        icon: Icons.monitor_heart_outlined,
      ),
      KStat(
        label: 'SpO₂',
        value: v?.spo2 != null ? '${v!.spo2}%' : '—',
        detail: v == null ? 'No observations' : 'Pulse oximetry',
        valueColor: v != null && (v.spo2 ?? 100) < 92 ? KlonnColors.red : null,
        icon: Icons.air_outlined,
      ),
      KStat(
        label: 'Active problems',
        value: '${d.activeProblems.length}',
        detail: '${d.problems.length} lifetime entries',
        icon: Icons.fact_check_outlined,
      ),
      KStat(
        label: 'Unsigned notes',
        value: '${d.unsignedNotes.length}',
        detail: '${d.notes.length} notes in chart',
        valueColor: d.unsignedNotes.isEmpty ? null : KlonnColors.gold,
        icon: Icons.edit_note_outlined,
      ),
      KStat(
        label: 'Valid consents',
        value: '${d.inForceConsents.length}',
        detail: '${d.consents.length} consent events',
        icon: Icons.verified_outlined,
      ),
    ]);
  }

  Widget _body(ChartData d) {
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 980;
      final left = Column(
        children: [
          _allergies(d),
          const SizedBox(height: 16),
          _problems(d),
          const SizedBox(height: 16),
          _carePlans(d),
          const SizedBox(height: 16),
          _consents(d),
          const SizedBox(height: 16),
          _documents(d),
        ],
      );
      final right = Column(
        children: [
          _vitals(d),
          const SizedBox(height: 16),
          _notes(d),
          const SizedBox(height: 16),
          _results(d),
        ],
      );
      if (wide) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            const SizedBox(width: 16),
            Expanded(child: right),
          ],
        );
      }
      return Column(children: [left, const SizedBox(height: 16), right]);
    });
  }

  Widget _carePlans(ChartData d) {
    final plans = d.activeCarePlans;
    final enrolments = d.activeEnrolments;
    return KPanel(
      title: 'Care plans & programmes',
      caption: 'Longitudinal goals and attributed follow-up',
      action: KButton('Open worklist', icon: Icons.open_in_new_outlined,
          onTap: () => widget.app.go('careplans')),
      child: plans.isEmpty && enrolments.isEmpty
          ? const Text('No active care plan or programme enrolment',
              style: KlonnText.muted)
          : Column(
              children: [
                for (final p in plans)
                  _row(
                    icon: Icons.assignment_outlined,
                    iconColor: p.isReviewDue ? KlonnColors.gold : KlonnColors.teal,
                    title: p.title,
                    subtitle: '${DiseaseProgrammeCatalog.label(p.programmeId)} · '
                        '${p.ownerId} · review ${p.nextReviewDate ?? 'not set'}',
                    trailing: KStatus(p.isReviewDue ? 'review due' : p.status,
                        tone: p.isReviewDue ? KTone.warning : KTone.positive),
                  ),
                for (final e in enrolments)
                  _row(
                    icon: Icons.health_and_safety_outlined,
                    iconColor: KlonnColors.blue,
                    title: DiseaseProgrammeCatalog.label(e.programmeId),
                    subtitle: '${e.stage} · ${e.riskTier} · next ${e.nextDueAt ?? 'not set'}',
                    trailing: KStatus(e.status, tone: KTone.positive),
                  ),
              ],
            ),
    );
  }

  Widget _allergies(ChartData d) {
    return KPanel(
      title: 'Allergies',
      caption: 'Safety-critical · verified by a named clinician',
      child: d.allergies.isEmpty
          ? const Text('No known allergies', style: KlonnText.muted)
          : Column(
              children: [
                for (final a in d.allergies)
                  _row(
                    icon: Icons.healing_outlined,
                    iconColor: a.severity == 'severe' ? KlonnColors.red : KlonnColors.gold,
                    title: a.substance,
                    subtitle: '${a.reaction} · ${a.severity} · ${a.verifiedBy ?? 'unverified'}',
                    trailing: KStatus(a.status,
                        tone: a.status == 'active' ? KTone.critical : KTone.neutral),
                  ),
              ],
            ),
    );
  }

  Widget _problems(ChartData d) {
    return KPanel(
      title: 'Problem list',
      caption: 'Longitudinal diagnoses · never silently deleted',
      action: KButton('Add', icon: Icons.add, onTap: () => _addProblem(d)),
      child: d.problems.isEmpty
          ? const Text('No problems recorded', style: KlonnText.muted)
          : Column(
              children: [
                for (final p in d.problems)
                  _row(
                    icon: Icons.fact_check_outlined,
                    iconColor: KlonnColors.ink3,
                    title: p.title,
                    subtitle: '${p.code ?? p.category} · ${p.severity}'
                        '${p.onsetDate != null ? ' · since ${p.onsetDate}' : ''}',
                    trailing: KStatus(p.status,
                        tone: p.status == 'active' ? KTone.info : KTone.neutral),
                  ),
              ],
            ),
    );
  }

  Widget _consents(ChartData d) {
    return KPanel(
      title: 'Consent register',
      caption: 'Events, not booleans · withdrawal retains the original grant',
      child: d.consents.isEmpty
          ? const Text('No consent events recorded', style: KlonnText.muted)
          : Column(
              children: [
                for (final c in d.consents)
                  _row(
                    icon: Icons.gavel_outlined,
                    iconColor: c.inForce ? KlonnColors.green : KlonnColors.ink3,
                    title: '${c.consentType} consent',
                    subtitle: '${c.purpose} · ${c.recordedBy}',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        KStatus(c.inForce ? 'in force' : 'withdrawn/expired',
                            tone: c.inForce ? KTone.positive : KTone.neutral),
                        if (c.inForce)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: KIconButton(
                              icon: Icons.cancel_outlined,
                              tooltip: 'Withdraw consent',
                              onTap: () => _withdrawConsent(c),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _documents(ChartData d) {
    return KPanel(
      title: 'Documents',
      caption: 'Local references with SHA-256 integrity digests',
      child: d.documents.isEmpty
          ? const Text('No documents attached', style: KlonnText.muted)
          : Column(
              children: [
                for (final doc in d.documents)
                  _row(
                    icon: Icons.description_outlined,
                    iconColor: KlonnColors.blue,
                    title: doc.title,
                    subtitle: '${doc.fileName} · ${doc.sizeLabel} · '
                        '${doc.sha256.substring(0, 10)}…',
                    trailing: KStatus(doc.status, tone: KTone.info),
                  ),
              ],
            ),
    );
  }

  Widget _vitals(ChartData d) {
    final v = d.latestVital;
    return KPanel(
      title: 'Vital signs',
      caption: '${d.vitals.length} observation sets · append-only',
      action: KButton('Record', icon: Icons.add, onTap: () => _recordVitals(d)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 20,
            runSpacing: 12,
            children: [
              _Vital('BP', v?.systolic != null && v?.diastolic != null
                  ? '${v!.systolic}/${v.diastolic}' : '—', 'mmHg'),
              _Vital('HR', v?.heartRate?.toString() ?? '—', 'bpm'),
              _Vital('Temp', v?.temperatureC?.toStringAsFixed(1) ?? '—', '°C'),
              _Vital('SpO₂', v?.spo2?.toString() ?? '—', '%'),
              _Vital('RR', v?.respiratoryRate?.toString() ?? '—', '/min'),
              if (v?.bmi != null) _Vital('BMI', v!.bmi!.toStringAsFixed(1), 'kg/m²'),
            ],
          ),
          const SizedBox(height: 14),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Text('SYSTOLIC TREND', style: KlonnText.cap),
          const SizedBox(height: 6),
          _VitalTrend(d.vitals.reversed.toList()),
          if (v?.notes.isNotEmpty == true) ...[
            const SizedBox(height: 8),
            Text('Latest note: ${v!.notes}', style: KlonnText.muted),
          ],
        ],
      ),
    );
  }

  Widget _notes(ChartData d) {
    final visible = canViewSensitive
        ? d.notes
        : d.notes.map((n) => n.sensitivity == 'normal'
            ? n
            : ClinicalNote(
                id: n.id,
                patientId: n.patientId,
                noteType: n.noteType,
                title: 'Restricted note',
                body: 'Sensitive field withheld by policy',
                authoredBy: n.authoredBy,
                authoredAt: n.authoredAt,
                status: n.status,
                sensitivity: n.sensitivity,
              )).toList();
    return KPanel(
      title: 'Clinical notes',
      caption: 'Signed notes are immutable; corrections are linked',
      action: KButton('Write', icon: Icons.edit_outlined, onTap: () => _newNote(d)),
      child: visible.isEmpty
          ? const Text('No notes recorded', style: KlonnText.muted)
          : Column(
              children: [
                for (final n in visible.take(5))
                  _row(
                    icon: n.amendedFrom == null ? Icons.article_outlined : Icons.link_outlined,
                    iconColor: n.status == 'signed' ? KlonnColors.green : KlonnColors.gold,
                    title: n.title,
                    subtitle: [
                      n.noteType,
                      n.amendedFrom == null ? null : 'amendment of ${_shortId(n.amendedFrom!)}',
                      '${n.signedBy ?? n.authoredBy} · ${_when(n.signedAt ?? n.authoredAt)}',
                    ].whereType<String>().join(' · '),
                    trailing: n.title == 'Restricted note'
                        ? KStatus(n.status, tone: KTone.neutral)
                        : n.status == 'draft'
                            ? Row(mainAxisSize: MainAxisSize.min, children: [
                                KButton('Edit', onTap: () => _editNote(d, n)),
                                const SizedBox(width: 6),
                                KButton('Sign', onTap: () => _signNote(d, n)),
                              ])
                            : _signedNoteActions(n),
                  ),
              ],
            ),
    );
  }

  Widget _signedNoteActions(ClinicalNote note) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      TextButton(
        onPressed: () => _showNarrative(note),
        child: const Text('View', style: TextStyle(fontSize: 11.5)),
      ),
      TextButton(
        onPressed: () => _amendNote(note),
        child: const Text('Amend', style: TextStyle(fontSize: 11.5)),
      ),
      const SizedBox(width: 4),
      KStatus(note.status, tone: KTone.positive),
    ]);
  }

  void _showNarrative(ClinicalNote note) {
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: KlonnColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600, maxHeight: 680),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(note.title,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('${note.noteType} · ${note.signedBy ?? note.authoredBy} · '
                    '${_when(note.signedAt ?? note.authoredAt)}', style: KlonnText.muted),
                if (note.amendedFrom != null) ...[
                  const SizedBox(height: 4),
                  Text('Linked amendment of ${note.amendedFrom}', style: KlonnText.muted),
                ],
                const SizedBox(height: 16),
                Flexible(child: SingleChildScrollView(child: SelectableText(note.body))),
                const SizedBox(height: 16),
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

  void _amendNote(ClinicalNote original) {
    final title = TextEditingController(text: '${original.title} — amendment');
    final body = TextEditingController();
    var busy = false;
    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) => Dialog(
          backgroundColor: KlonnColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Amend signed note',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text('The original stays unchanged. Your addition is signed and linked to it.',
                      style: KlonnText.muted),
                  const SizedBox(height: 12),
                  _field('Amendment title', title),
                  const SizedBox(height: 10),
                  TextField(
                    controller: body,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: 'What is being amended, and why?',
                      alignLabelWithHint: true, isDense: true,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 8),
                    KButton('Sign amendment', kind: KButtonKind.primary, onTap: busy ? null : () async {
                      if (body.text.trim().isEmpty) {
                        widget.onToast('Describe the correction before signing');
                        return;
                      }
                      setDialogState(() => busy = true);
                      try {
                        await widget.repo.amendNote(original.id,
                            title: title.text, body: body.text,
                            authoredBy: widget.app.role.authzUserId);
                        await _audit('amend_note', 'Signed amendment linked to ${original.id}');
                        if (context.mounted) Navigator.of(context).pop();
                        widget.onToast('Amendment signed · original note retained');
                        _reload();
                      } catch (error) {
                        setDialogState(() => busy = false);
                        widget.onToast('Could not amend: $error');
                      }
                    }),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _results(ChartData d) {
    return KPanel(
      title: 'Recent results',
      caption: 'Immutable · amendments retain the original row',
      child: d.results.isEmpty
          ? const Text('No results filed', style: KlonnText.muted)
          : Column(
              children: [
                for (final r in d.results.take(5))
                  _row(
                    icon: Icons.science_outlined,
                    iconColor: r.flag == 'critical' ? KlonnColors.red : KlonnColors.ink3,
                    title: '${r.testName} · ${r.value} ${r.unit}',
                    subtitle: '${r.flag} · ${_when(r.resultedAt)}',
                    trailing: KStatus(r.status,
                        tone: r.flag == 'critical' ? KTone.critical : KTone.info),
                  ),
              ],
            ),
    );
  }

  Widget _timeline(ChartData d) {
    final events = canViewSensitive
        ? d.timeline
        : d.timeline.map((e) {
            if (!e.sensitive) return e;
            return ClinicalEvent(
              id: e.id,
              patientId: e.patientId,
              kind: e.kind,
              title: 'Restricted clinical entry',
              detail: 'Sensitive field withheld by policy',
              at: e.at,
              status: 'withheld',
            );
          }).toList();
    return KPanel(
      title: 'Longitudinal timeline',
      caption: '${events.length} events from every module · newest first',
      padding: const EdgeInsets.all(0),
      child: KDataTable<ClinicalEvent>(
        rows: events,
        initialRowsPerPage: 6,
        searchHint: 'Search the chart timeline…',
        emptyTitle: 'No chart activity',
        emptyMessage: 'Clinical events appear here as they are recorded.',
        columns: [
          KColumn<ClinicalEvent>(
            label: 'Kind', width: 0.7,
            value: (e) => e.kind, filterKey: 'kind', filterOptionsLabel: 'Kind',
            cell: (e) => KStatus(e.kind, tone: _toneFor(e.kind)),
          ),
          KColumn<ClinicalEvent>(
            label: 'Event', width: 1.5,
            value: (e) => e.title,
            cell: (e) => Text(e.title,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ),
          KColumn<ClinicalEvent>(
            label: 'Detail', width: 2.0,
            value: (e) => e.detail,
            cell: (e) => Text(e.detail, style: KlonnText.muted),
          ),
          KColumn<ClinicalEvent>(
            label: 'When', width: 1.0,
            value: (e) => e.at,
            cell: (e) => Text(_when(e.at), style: KlonnText.muted),
          ),
          KColumn<ClinicalEvent>(
            label: 'Status', width: 0.9,
            value: (e) => e.status, filterKey: 'status', filterOptionsLabel: 'Status',
            cell: (e) => Text(e.status.isEmpty ? '—' : e.status),
          ),
        ],
      ),
    );
  }

  KTone _toneFor(String kind) => switch (kind) {
        'allergy' || 'result' => KTone.critical,
        'note' || 'vitals' => KTone.positive,
        'consent' || 'document' => KTone.info,
        'problem' || 'queue' => KTone.warning,
        _ => KTone.neutral,
      };

  Widget _row({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required Widget trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 17, color: iconColor),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis),
                Text(subtitle, style: KlonnText.muted, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          const SizedBox(width: 8),
          trailing,
        ],
      ),
    );
  }

  // ----------------------------------------------------------------- editors

  void _recordVitals(ChartData d) {
    final sys = TextEditingController(text: '128');
    final dia = TextEditingController(text: '82');
    final hr = TextEditingController(text: '76');
    final rr = TextEditingController(text: '16');
    final temp = TextEditingController(text: '37.1');
    final spo2 = TextEditingController(text: '98');
    final notes = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: KlonnColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Record vital signs · ${d.patient.fullName}',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text('Append-only observation · ${_nowLabel()}',
                      style: KlonnText.muted),
                  const SizedBox(height: 18),
                  Row(children: [
                    Expanded(child: _field('Systolic', sys)),
                    const SizedBox(width: 10),
                    Expanded(child: _field('Diastolic', dia)),
                    const SizedBox(width: 10),
                    Expanded(child: _field('Heart rate', hr)),
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(child: _field('Respiratory rate', rr)),
                    const SizedBox(width: 10),
                    Expanded(child: _field('Temperature °C', temp)),
                    const SizedBox(width: 10),
                    Expanded(child: _field('SpO₂ %', spo2)),
                  ]),
                  const SizedBox(height: 12),
                  _field('Observation note', notes),
                  const SizedBox(height: 22),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 8),
                    KButton('Save observation', kind: KButtonKind.primary, onTap: () async {
                      final navigator = Navigator.of(context);
                      final systolic = int.tryParse(sys.text.trim());
                      final diastolic = int.tryParse(dia.text.trim());
                      final heart = int.tryParse(hr.text.trim());
                      if (systolic == null || diastolic == null || heart == null) {
                        widget.onToast('BP and heart rate must be numbers');
                        return;
                      }
                      await _audit('record_vitals', 'Vitals recorded from patient chart');
                      await widget.repo.recordVitals(
                        patientId: widget.patientId,
                        recordedBy: widget.app.role.authzUserId,
                        systolic: systolic,
                        diastolic: diastolic,
                        heartRate: heart,
                        respiratoryRate: int.tryParse(rr.text.trim()),
                        temperatureC: double.tryParse(temp.text.trim()),
                        spo2: int.tryParse(spo2.text.trim()),
                        notes: notes.text,
                      );
                      navigator.pop();
                      widget.onToast('Vital signs recorded');
                      _reload();
                    }),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _newNote(ChartData d) {
    final title = TextEditingController();
    final reason = TextEditingController();
    final observations = TextEditingController();
    final assessment = TextEditingController();
    final plan = TextEditingController();
    final followUp = TextEditingController();
    final body = TextEditingController();
    var template = kSoapTemplates.first;
    var type = template.noteType;
    var sensitivity = 'normal';
    var structured = true;
    var busy = false;
    final checklist = <String>{};

    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) => Dialog(
          backgroundColor: KlonnColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720, maxHeight: 760),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('New clinical note · ${d.patient.fullName}',
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text('Saved as a draft · sign it when the record is ready.', style: KlonnText.muted),
                    const SizedBox(height: 14),
                    _field('Title', title),
                    const SizedBox(height: 12),
                    Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      SizedBox(width: 260, child: _dropdown('Template', template.id,
                          [for (final t in kSoapTemplates) t.id], (v) {
                        final next = kSoapTemplates.firstWhere((t) => t.id == v);
                        setDialogState(() {
                          template = next;
                          type = next.noteType;
                          if (structured) {
                            final drafted = StructuredNote(reason: reason.text, observations: observations.text,
                                assessment: assessment.text, plan: plan.text, followUp: followUp.text);
                            if (drafted.hasContent) {
                              body.text = drafted.narrative(next);
                            }
                          }
                        });
                      }, labels: {for (final t in kSoapTemplates) t.id: t.name})),
                      KButton(structured ? 'Use plain narrative' : 'Use structured fields',
                          icon: Icons.swap_horiz, onTap: () {
                        setDialogState(() {
                          if (structured) {
                            body.text = StructuredNote(reason: reason.text, observations: observations.text,
                                assessment: assessment.text, plan: plan.text, followUp: followUp.text).narrative(template);
                          } else if (StructuredNote.isStructured(body.text)) {
                            final parsed = StructuredNote.fromAnyTemplate(body.text, template);
                            reason.text = parsed.reason;
                            observations.text = parsed.observations;
                            assessment.text = parsed.assessment;
                            plan.text = parsed.plan;
                            followUp.text = parsed.followUp;
                          }
                          structured = !structured;
                        });
                        if (!structured) {
                          widget.onToast('Plain mode: nothing is converted unless you switch back to a recognised template');
                        }
                      }),
                    ]),
                    const SizedBox(height: 8),
                    Text(template.description, style: KlonnText.muted),
                    if (structured) ...[
                      const SizedBox(height: 8),
                      _soapField(template.reasonLabel, reason, minLines: 2),
                      _soapField(template.observationsLabel, observations, minLines: 2),
                      _soapField(template.assessmentLabel, assessment, minLines: 2),
                      _soapField(template.planLabel, plan, minLines: 2),
                      _soapField(template.followUpLabel, followUp, minLines: 1),
                      const SizedBox(height: 10),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final prompt in template.prompts)
                          FilterChip(
                            label: Text(prompt, style: const TextStyle(fontSize: 11)),
                            selected: checklist.contains(prompt),
                            onSelected: (selected) => setDialogState(() => selected ? checklist.add(prompt) : checklist.remove(prompt)),
                          ),
                      ]),
                      if (checklist.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text('Checked: ${checklist.join(' · ')}', style: KlonnText.muted),
                      ],
                    ] else ...[
                      const SizedBox(height: 8),
                      TextField(
                        controller: body,
                        maxLines: 8,
                        decoration: const InputDecoration(
                          labelText: 'Narrative note', alignLabelWithHint: true, isDense: true,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(spacing: 10, runSpacing: 10, children: [
                      SizedBox(width: 200, child: _dropdown('Type', type,
                          ['progress', 'nursing', 'specialist', 'discharge', 'consultation'],
                          (v) => setDialogState(() => type = v))),
                      SizedBox(width: 240, child: _dropdown('Sensitivity', sensitivity,
                          ['normal', 'behavioral_health', 'high_risk'],
                          (v) => setDialogState(() => sensitivity = v))),
                    ]),
                    const SizedBox(height: 20),
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                      const SizedBox(width: 8),
                      KButton('Save draft', kind: KButtonKind.primary, onTap: busy ? null : () async {
                        final drafted = StructuredNote(reason: reason.text, observations: observations.text,
                            assessment: assessment.text, plan: plan.text, followUp: followUp.text);
                        final narrative = structured ? drafted.narrative(template) : body.text.trim();
                        if (title.text.trim().isEmpty || narrative.isEmpty) {
                          widget.onToast('A note needs a title and content');
                          return;
                        }
                        setDialogState(() => busy = true);
                        try {
                          await widget.repo.createNote(
                            patientId: widget.patientId,
                            encounterId: d.encounters.isEmpty ? null : d.encounters.first.id,
                            noteType: type,
                            title: title.text,
                            body: narrative,
                            authoredBy: widget.app.role.authzUserId,
                            sensitivity: sensitivity,
                          );
                          await _audit('create_note', 'Clinical note drafted using ${structured ? template.name : 'free text'}');
                          if (context.mounted) Navigator.of(context).pop();
                          widget.onToast('Draft note saved');
                          _reload();
                        } catch (error) {
                          setDialogState(() => busy = false);
                          widget.onToast('Could not save note: $error');
                        }
                      }),
                    ]),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _soapField(String label, TextEditingController controller, {required int minLines}) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: TextField(
        controller: controller,
        minLines: minLines,
        maxLines: 5,
        decoration: InputDecoration(
          labelText: label,
          alignLabelWithHint: true,
          isDense: true,
        ),
      ),
    );
  }

  void _addProblem(ChartData d) {
    final title = TextEditingController();
    final code = TextEditingController();
    final onset = TextEditingController();
    var severity = 'moderate';
    var lookupQuery = '';
    var atLeastOneCheck = false;

    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) {
          final matches = IcdLookup.search(lookupQuery);
          final selectedCode = IcdLookup.exact(code.text);
          final invalidCode = code.text.trim().isNotEmpty && selectedCode == null;
          return Dialog(
            backgroundColor: KlonnColors.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600, maxHeight: 730),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Add problem · local ICD-10 reference',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      const Text('Optional code; the local list is not the complete WHO classification.',
                          style: KlonnText.muted),
                      const SizedBox(height: 16),
                      _field('Problem', title),
                      const SizedBox(height: 12),
                      _field('Reference code (optional)', code),
                      if (invalidCode) ...[
                        const SizedBox(height: 5),
                        const Text('No exact match. Select a reference row below or clear the code.',
                            style: TextStyle(fontSize: 11.5, color: KlonnColors.red)),
                      ],
                      const SizedBox(height: 10),
                      TextField(
                        key: const ValueKey<String>('icd-lookup'),
                        decoration: const InputDecoration(labelText: 'Find by code or diagnosis', isDense: true),
                        onChanged: (value) => setDialogState(() {
                          lookupQuery = value;
                          atLeastOneCheck = true;
                        }),
                      ),
                      if (atLeastOneCheck) ...[
                        const SizedBox(height: 6),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 180),
                          child: matches.isEmpty
                              ? const Padding(padding: EdgeInsets.all(8), child: Text('No matching local reference codes', style: KlonnText.muted))
                              : ListView.builder(
                                  shrinkWrap: true,
                                  itemCount: matches.length > 8 ? 8 : matches.length,
                                  itemBuilder: (_, i) {
                                    final item = matches[i];
                                    return ListTile(
                                      dense: true,
                                      selected: selectedCode?.code == item.code,
                                      onTap: () => setDialogState(() {
                                        code.text = item.code;
                                        if (title.text.trim().isEmpty) title.text = item.label;
                                      }),
                                      title: Text('${item.code}  ${item.label}', style: const TextStyle(fontSize: 12)),
                                    );
                                  },
                                ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(child: _field('Onset YYYY-MM-DD', onset)),
                        const SizedBox(width: 10),
                        Expanded(child: _dropdown('Severity', severity,
                            ['mild', 'moderate', 'severe'],
                            (v) => setDialogState(() => severity = v))),
                      ]),
                      const SizedBox(height: 20),
                      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                        KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                        const SizedBox(width: 8),
                        KButton('Add', kind: KButtonKind.primary, onTap: () async {
                          if (title.text.trim().isEmpty) {
                            widget.onToast('A problem needs a title');
                            return;
                          }
                          if (invalidCode) {
                            widget.onToast('Choose an exact code from the reference or clear it');
                            return;
                          }
                          final onsetValue = onset.text.trim();
                          if (onsetValue.isNotEmpty && DateTime.tryParse(onsetValue) == null) {
                            widget.onToast('Use YYYY-MM-DD for the onset date');
                            return;
                          }
                          try {
                            await widget.repo.createProblem(
                              patientId: widget.patientId,
                              title: title.text,
                              code: selectedCode?.code,
                              onsetDate: onsetValue.isEmpty ? null : onsetValue,
                              severity: severity,
                              recordedBy: widget.app.role.authzUserId,
                            );
                            await _audit('add_problem', 'Problem added to longitudinal list');
                            if (context.mounted) Navigator.of(context).pop();
                            widget.onToast('Problem added');
                            _reload();
                          } catch (error) {
                            widget.onToast('Problem not added: $error');
                          }
                        }),
                      ]),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _editNote(ChartData d, ClinicalNote note) {
    final title = TextEditingController(text: note.title);
    final body = TextEditingController(text: note.body);
    var type = note.noteType;
    var sensitivity = note.sensitivity;
    var structured = StructuredNote.isStructured(note.body);
    var template = kSoapTemplates.first;
    StructuredNote parsed = structured
        ? StructuredNote.fromAnyTemplate(note.body, template)
        : const StructuredNote(reason: '', observations: '', assessment: '', plan: '', followUp: '');
    final reason = TextEditingController(text: parsed.reason);
    final observations = TextEditingController(text: parsed.observations);
    final assessment = TextEditingController(text: parsed.assessment);
    final plan = TextEditingController(text: parsed.plan);
    final followUp = TextEditingController(text: parsed.followUp);
    var busy = false;

    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) => Dialog(
          backgroundColor: KlonnColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720, maxHeight: 760),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Edit draft · ${d.patient.fullName}',
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    const Text('Only the editable draft is changed. Signing makes the note immutable.',
                        style: KlonnText.muted),
                    const SizedBox(height: 14),
                    _field('Title', title),
                    if (structured) ...[
                      const SizedBox(height: 8),
                      SizedBox(width: 260, child: _dropdown('Template', template.id,
                          [for (final t in kSoapTemplates) t.id], (v) {
                        setDialogState(() {
                          template = kSoapTemplates.firstWhere((t) => t.id == v);
                          type = template.noteType;
                          body.text = StructuredNote(reason: reason.text, observations: observations.text,
                              assessment: assessment.text, plan: plan.text, followUp: followUp.text).narrative(template);
                        });
                      }, labels: {for (final t in kSoapTemplates) t.id: t.name})),
                      _soapField(template.reasonLabel, reason, minLines: 2),
                      _soapField(template.observationsLabel, observations, minLines: 2),
                      _soapField(template.assessmentLabel, assessment, minLines: 2),
                      _soapField(template.planLabel, plan, minLines: 2),
                      _soapField(template.followUpLabel, followUp, minLines: 1),
                    ] else ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: body, maxLines: 8,
                        decoration: const InputDecoration(labelText: 'Draft narrative', isDense: true),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(spacing: 10, runSpacing: 10, children: [
                      SizedBox(width: 200, child: _dropdown('Type', type,
                          ['progress', 'nursing', 'specialist', 'discharge', 'consultation'],
                          (v) => setDialogState(() => type = v))),
                      SizedBox(width: 240, child: _dropdown('Sensitivity', sensitivity,
                          ['normal', 'behavioral_health', 'high_risk'],
                          (v) => setDialogState(() => sensitivity = v))),
                    ]),
                    const SizedBox(height: 20),
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                      const SizedBox(width: 8),
                      KButton('Save changes', kind: KButtonKind.primary, onTap: busy ? null : () async {
                        final structuredDraft = StructuredNote(reason: reason.text, observations: observations.text,
                            assessment: assessment.text, plan: plan.text, followUp: followUp.text);
                        final narrative = structured ? structuredDraft.narrative(template) : body.text.trim();
                        if (title.text.trim().isEmpty || narrative.isEmpty) {
                          widget.onToast('A note needs a title and content');
                          return;
                        }
                        setDialogState(() => busy = true);
                        try {
                          await widget.repo.updateDraftNote(note.id, title: title.text, body: narrative,
                              noteType: type, sensitivity: sensitivity);
                          await _audit('edit_draft_note', 'Unsigned draft edited');
                          if (context.mounted) Navigator.of(context).pop();
                          widget.onToast('Draft updated');
                          _reload();
                        } catch (error) {
                          setDialogState(() => busy = false);
                          widget.onToast('Draft not changed: $error');
                          _reload();
                        }
                      }),
                    ]),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _signNote(ChartData d, ClinicalNote note) async {
    try {
      final signedBy = widget.app.role.authzUserId;
      await widget.repo.signNote(note.id, signedBy: signedBy);
      await _audit('sign_note', 'Clinical note signed by $signedBy');
      widget.onToast('Note signed · content is now immutable');
    } catch (error) {
      widget.onToast('Note not signed: $error');
    }
    _reload();
  }

  String _shortId(String id) => id.length <= 8 ? id : id.substring(0, 8);

  Future<void> _withdrawConsent(Consent consent) async {
    await _audit('withdraw_consent', '${consent.consentType} consent withdrawn');
    await widget.repo.withdrawConsent(consent.id, note: 'Withdrawn from patient chart');
    widget.onToast('Consent withdrawn · original grant retained');
    _reload();
  }

  Widget _field(String label, TextEditingController controller) => TextField(
        controller: controller,
        decoration: InputDecoration(labelText: label, isDense: true),
      );

  Widget _dropdown(String label, String value, List<String> options,
          ValueChanged<String> onChanged, {Map<String, String>? labels}) =>
      DropdownButtonFormField<String>(
        key: ValueKey('$label-$value-${labels?.hashCode}'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, isDense: true),
        items: [for (final o in options) DropdownMenuItem(value: o, child: Text(labels?[o] ?? o, overflow: TextOverflow.ellipsis))],
        onChanged: (v) => onChanged(v ?? options.first),
      );

  String _nowLabel() {
    final n = DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}-'
        '${n.day.toString().padLeft(2, '0')} ${n.hour.toString().padLeft(2, '0')}:'
        '${n.minute.toString().padLeft(2, '0')}';
  }

  String _when(String iso) {
    final at = DateTime.tryParse(iso);
    if (at == null) return iso.isEmpty ? '—' : iso.substring(0, iso.length.clamp(0, 10));
    final diff = DateTime.now().difference(at);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${at.year}-${at.month.toString().padLeft(2, '0')}-'
        '${at.day.toString().padLeft(2, '0')}';
  }
}

class _Vital extends StatelessWidget {
  final String label, value, unit;
  const _Vital(this.label, this.value, this.unit);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label.toUpperCase(), style: KlonnText.cap),
        const SizedBox(height: 2),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(value,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(width: 4),
            Text(unit, style: KlonnText.muted),
          ],
        ),
      ],
    );
  }
}

class _VitalTrend extends StatelessWidget {
  final List<Vital> vitals;
  const _VitalTrend(this.vitals);

  @override
  Widget build(BuildContext context) {
    final values = vitals
        .where((v) => v.systolic != null)
        .map((v) => v.systolic!.toDouble())
        .toList();
    if (values.length < 2) {
      return const SizedBox(
        height: 56,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text('Two or more readings are needed for a trend.',
              style: KlonnText.muted),
        ),
      );
    }
    return SizedBox(
      height: 64,
      child: CustomPaint(
        painter: _TrendPainter(values),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  final List<double> values;
  const _TrendPainter(this.values);

  @override
  void paint(Canvas canvas, Size size) {
    final min = values.reduce((a, b) => a < b ? a : b) - 6;
    final max = values.reduce((a, b) => a > b ? a : b) + 6;
    final span = (max - min) == 0 ? 1.0 : max - min;
    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1 ? 0.0 : i / (values.length - 1) * size.width;
      final y = size.height - ((values[i] - min) / span) * size.height;
      points.add(Offset(x, y.clamp(3.0, size.height - 3)));
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = KlonnColors.teal
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    for (final p in points) {
      canvas.drawCircle(
        p,
        3,
        Paint()..color = KlonnColors.teal,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) => oldDelegate.values != values;
}

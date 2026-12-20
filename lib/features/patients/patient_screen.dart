import 'package:flutter/material.dart';

import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';

/// Patient directory with identity quality, chart depth and registration risk
/// surfaced in the list. Registration never silently merges a possible
/// duplicate — it flags the record for a named reviewer.
class PatientScreen extends StatefulWidget {
  final AppRepository repo;
  final void Function(String msg) onToast;
  final void Function(String patientId) onOpenChart;

  const PatientScreen({
    super.key,
    required this.repo,
    required this.onToast,
    required this.onOpenChart,
  });

  @override
  State<PatientScreen> createState() => _PatientScreenState();
}

class _PatientScreenState extends State<PatientScreen> {
  late Future<_DirectoryData> _future;
  _DirectoryData? _directory;
  bool _duplicatesOnly = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = _DirectoryData.load(widget.repo);
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_DirectoryData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError || snap.data == null) {
          return KEmptyState(
            icon: Icons.people_outline,
            title: 'Unable to load patients',
            message: '${snap.error ?? 'Unknown error'}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        _directory = snap.data!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _head(),
            const SizedBox(height: 16),
            _stats(),
            const SizedBox(height: 16),
            _table(),
          ],
        );
      },
    );
  }

  Widget _head() {
    final d = _directory!;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Patients', style: KlonnText.title),
              const SizedBox(height: 3),
              Text(
                '${d.rows.length} records · ${d.duplicates.length} possible duplicate(s) · '
                'next MRN ${d.nextMrn}',
                style: KlonnText.subtitle,
              ),
            ],
          ),
        ),
        KButton('Add patient', icon: Icons.person_add_outlined,
            kind: KButtonKind.primary, onTap: () => _openEditor(null, d)),
        const SizedBox(width: 8),
        KButton('Emergency', icon: Icons.emergency_outlined,
            onTap: () => _openEmergencyDialog(d)),
      ],
    );
  }

  Widget _stats() {
    final d = _directory!;
    final rows = d.rows;
    final active = rows.where((r) => r.patient.status == 'active').length;
    final sensitive = rows.where((r) => r.patient.sensitivity != 'normal').length;
    final missing = rows.where((r) => r.needsIdentifier).length;
    final undocumented = rows.where((r) => r.needsDocumentation).length;
    final emergency = rows.where((r) => r.patient.isEmergency).length;
    return KStatStrip(stats: [
      KStat(label: 'Total patients', value: '${rows.length}', icon: Icons.people_outline),
      KStat(label: 'Active', value: '$active', valueColor: KlonnColors.green,
          icon: Icons.check_circle_outline),
      KStat(label: 'Emergency', value: '$emergency',
          valueColor: emergency == 0 ? null : KlonnColors.red,
          icon: Icons.emergency_outlined),
      KStat(label: 'Sensitivity flags', value: '$sensitive',
          valueColor: sensitive == 0 ? null : KlonnColors.gold,
          icon: Icons.flag_outlined),
      KStat(label: 'Missing identifiers', value: '$missing',
          valueColor: missing == 0 ? null : KlonnColors.gold,
          icon: Icons.badge_outlined),
      KStat(label: 'No clinical note', value: '$undocumented',
          valueColor: undocumented == 0 ? null : KlonnColors.gold,
          icon: Icons.description_outlined),
    ]);
  }

  Widget _table() {
    final d = _directory!;
    final rows = _duplicatesOnly
        ? d.rows.where((r) => r.hasDuplicateRisk).toList()
        : d.rows;
    return KDataTable<PatientRow>(
      rows: rows,
      searchHint: 'Search by name, MRN, phone…',
      onRowTap: (r) => _openDetail(r),
      toolbarActions: [
        KButton(
          _duplicatesOnly ? 'All patients' : 'Duplicates (${d.duplicates.length})',
          icon: _duplicatesOnly ? Icons.clear_all : Icons.person_search_outlined,
          kind: _duplicatesOnly ? KButtonKind.primary : KButtonKind.standard,
          onTap: () => setState(() => _duplicatesOnly = !_duplicatesOnly),
        ),
      ],
      emptyTitle: _duplicatesOnly ? 'No duplicate candidates' : 'No patients found',
      emptyMessage: _duplicatesOnly
          ? 'No records share a phone number or name and date of birth.'
          : 'Add a patient or adjust the search and filters.',
      columns: [
        KColumn<PatientRow>(
          label: 'Patient', width: 1.5,
          value: (r) => '${r.patient.fullName} ${r.patient.mrn}',
          cell: (r) => Row(children: [
            KAvatar(r.patient.initials, size: 30),
            const SizedBox(width: 10),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(r.patient.fullName,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                Text(r.patient.mrn, style: KlonnText.muted),
              ],
            )),
          ]),
        ),
        KColumn<PatientRow>(
          label: 'Age / Sex', width: 0.8,
          value: (r) => '${r.patient.age}', numeric: true,
          cell: (r) => Text('${r.patient.age} · ${r.patient.sex}'),
        ),
        KColumn<PatientRow>(
          label: 'Phone', width: 1.0,
          value: (r) => r.patient.phone, sortable: false,
          cell: (r) => Text(r.patient.phone.isEmpty ? '—' : r.patient.phone,
              style: KlonnText.muted),
        ),
        KColumn<PatientRow>(
          label: 'Identifiers', width: 0.9,
          value: (r) => '${r.identifierCount}', numeric: true,
          filterKey: 'identifiers', filterOptionsLabel: 'IDs',
          cell: (r) => KStatus('${r.identifierCount}',
              tone: r.needsIdentifier ? KTone.warning : KTone.neutral),
        ),
        KColumn<PatientRow>(
          label: 'Chart', width: 0.9,
          value: (r) => '${r.noteCount + r.documentCount}', numeric: true,
          cell: (r) => Text('${r.noteCount}n · ${r.documentCount}d',
              style: KlonnText.muted),
        ),
        KColumn<PatientRow>(
          label: 'Duplicate', width: 0.9,
          value: (r) => r.hasDuplicateRisk ? 'possible' : 'clear',
          filterKey: 'duplicate', filterOptionsLabel: 'Duplicate',
          cell: (r) => KStatus(r.hasDuplicateRisk ? 'possible' : 'clear',
              tone: r.hasDuplicateRisk ? KTone.warning : KTone.positive),
        ),
        KColumn<PatientRow>(
          label: 'Sensitivity', width: 0.9,
          value: (r) => r.patient.sensitivity,
          filterKey: 'sensitivity', filterOptionsLabel: 'Sensitivity',
          cell: (r) => KStatus(
            r.patient.sensitivity == 'normal' ? 'normal' : 'special',
            tone: r.patient.sensitivity == 'normal' ? KTone.neutral : KTone.warning,
          ),
        ),
        KColumn<PatientRow>(
          label: 'Status', width: 0.8,
          value: (r) => r.patient.status,
          filterKey: 'status', filterOptionsLabel: 'Status',
          cell: (r) => KStatus(r.patient.status,
              tone: r.patient.status == 'active' ? KTone.positive : KTone.neutral),
        ),
      ],
    );
  }

  Future<void> _openDetail(PatientRow row) async {
    final p = row.patient;
    final values = await Future.wait<dynamic>([
      widget.repo.allergiesFor(p.id),
      widget.repo.problemsFor(p.id),
      widget.repo.notesFor(p.id),
      widget.repo.documentsFor(p.id),
      widget.repo.consentsFor(p.id),
      widget.repo.identifiersFor(p.id),
      widget.repo.latestVital(p.id),
      widget.repo.aliasesFor(p.id),
      widget.repo.mergeHistory(survivorId: p.id),
    ]);
    if (!mounted) return;
    final allergies = values[0] as List<Allergy>;
    final problems = values[1] as List<Problem>;
    final notes = values[2] as List<ClinicalNote>;
    final documents = values[3] as List<PatientDocument>;
    final consents = values[4] as List<Consent>;
    final identifiers = values[5] as List<PatientIdentifier>;
    final latest = values[6] as Vital?;
    final aliases = values[7] as List<PatientAlias>;
    final merges = values[8] as List<MergeRecord>;

    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: KlonnColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 680),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  KAvatar(p.initials, size: 46),
                  const SizedBox(width: 14),
                  Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.fullName,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      Text(
                        p.isEmergency
                            ? '${p.mrn} · unidentified emergency record'
                            : '${p.mrn} · ${p.age}y · ${p.sex}',
                        style: KlonnText.muted,
                      ),
                    ],
                  )),
                  if (p.isEmergency)
                    const KStatus('emergency', tone: KTone.critical)
                  else
                    KStatus(p.status,
                        tone: p.status == 'active' ? KTone.positive : KTone.neutral),
                ]),
                if (p.isEmergency) ...[
                  const SizedBox(height: 12),
                  _warningBanner(
                      'Unidentified emergency registration. Treat clinically now; convert to a fully identified record once the patient can be verified.'),
                ],
                if (row.hasDuplicateRisk) ...[
                  const SizedBox(height: 12),
                  _warningBanner('Possible duplicate registration — verify identifiers before merging.'),
                ],
                const Divider(height: 26),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _detail('Date of birth', p.dateOfBirth),
                        _detail('Phone', p.phone),
                        _detail('Address', p.address),
                        _detail('Sensitivity', p.sensitivity),
                        const SizedBox(height: 14),
                        _sectionTitle('IDENTIFIERS'),
                        if (identifiers.isEmpty)
                          _detail('—', 'No alternate identifiers recorded')
                        else
                          for (final i in identifiers)
                            _detail(i.identifierType, '${i.value}${i.verified ? ' · verified' : ''}'),
                        const SizedBox(height: 14),
                        _sectionTitle('ALLERGIES'),
                        if (allergies.isEmpty)
                          _detail('—', 'No known allergies')
                        else
                          for (final a in allergies)
                            _detail(a.substance, '${a.reaction} · ${a.severity}'),
                        const SizedBox(height: 14),
                        _sectionTitle('ACTIVE PROBLEMS'),
                        if (problems.where((x) => x.status == 'active').isEmpty)
                          _detail('—', 'No active problems')
                        else
                          for (final pr in problems.where((x) => x.status == 'active'))
                            _detail(pr.code ?? 'problem', pr.title),
                        const SizedBox(height: 14),
                        _sectionTitle('LATEST VITALS'),
                        _detail('Observations', latest?.summary ?? 'No vitals recorded'),
                        if (latest?.bmi != null) _detail('BMI', latest!.bmi!.toStringAsFixed(1)),
                        const SizedBox(height: 14),
                        _sectionTitle('CHART DEPTH'),
                        _detail('Notes', '${notes.length} · ${notes.where((n) => n.status == 'draft').length} unsigned'),
                        _detail('Documents', '${documents.length}'),
                        _detail('Consents', '${consents.where((c) => c.inForce).length} in force'),
                        if (aliases.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          _sectionTitle('MERGED DUPLICATE ALIASES'),
                          for (final a in aliases)
                            _detail(a.aliasMrn.isEmpty ? 'alias' : a.aliasMrn,
                                '${a.aliasName} · merged by ${a.mergedBy}'),
                        ],
                        if (merges.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          _sectionTitle('MERGE HISTORY'),
                          for (final m in merges)
                            _detail('${m.absorbedMrn} → ${m.survivorMrn}',
                                '${m.reason} · ${m.reviewer} · ${m.totalMoved} rows moved'),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  KButton('Close', onTap: () => Navigator.of(context).pop()),
                  const SizedBox(width: 8),
                  if (p.isEmergency) ...[
                    KButton('Convert to identified', icon: Icons.verified_user_outlined, onTap: () {
                      Navigator.of(context).pop();
                      _openConvertDialog(p, _directory!);
                    }),
                    const SizedBox(width: 8),
                  ] else if (row.hasDuplicateRisk) ...[
                    KButton('Merge duplicate', icon: Icons.merge_type, onTap: () {
                      Navigator.of(context).pop();
                      _openMergeDialog(p, _directory!);
                    }),
                    const SizedBox(width: 8),
                  ],
                  KButton('Edit', onTap: () {
                    Navigator.of(context).pop();
                    _openEditor(p, _directory!);
                  }),
                  const SizedBox(width: 8),
                  KButton('Open chart', kind: KButtonKind.primary, onTap: () {
                    Navigator.of(context).pop();
                    widget.onOpenChart(p.id);
                  }),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openEditor(Patient? existing, _DirectoryData d) {
    final first = TextEditingController(text: existing?.firstName ?? '');
    final last = TextEditingController(text: existing?.lastName ?? '');
    final dob = TextEditingController(text: existing?.dateOfBirth ?? '1990-01-01');
    final phone = TextEditingController(text: existing?.phone ?? '');
    final addr = TextEditingController(text: existing?.address ?? '');
    final nhis = TextEditingController();
    String sex = existing?.sex ?? 'M';
    String sensitivity = existing?.sensitivity ?? 'normal';
    String status = existing?.status ?? 'active';
    bool overrideDuplicate = false;
    bool showDuplicateWarning = false;

    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) => Dialog(
          backgroundColor: KlonnColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(existing == null ? 'Register patient' : 'Edit patient',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text('MRN ${existing?.mrn ?? d.nextMrn}',
                      style: KlonnText.muted),
                  const SizedBox(height: 16),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Expanded(child: _input('First name', first)),
                            const SizedBox(width: 12),
                            Expanded(child: _input('Last name', last)),
                          ]),
                          const SizedBox(height: 12),
                          Row(children: [
                            Expanded(child: _input('Date of birth (YYYY-MM-DD)', dob)),
                            const SizedBox(width: 12),
                            Expanded(child: _dropdown('Sex', sex, ['M', 'F'],
                                (v) => setDialogState(() => sex = v))),
                          ]),
                          const SizedBox(height: 12),
                          _input('Phone', phone),
                          const SizedBox(height: 12),
                          _input('Address', addr),
                          const SizedBox(height: 12),
                          Row(children: [
                            Expanded(child: _input('NHIS number (optional)', nhis)),
                            const SizedBox(width: 12),
                            Expanded(child: _dropdown('Sensitivity', sensitivity,
                                ['normal', 'behavioral_health', 'high_risk'],
                                (v) => setDialogState(() => sensitivity = v))),
                          ]),
                          const SizedBox(height: 12),
                          Row(children: [
                            Expanded(child: _dropdown('Record status', status,
                                ['active', 'inactive'],
                                (v) => setDialogState(() => status = v))),
                          ]),
                          if (showDuplicateWarning) ...[
                            const SizedBox(height: 14),
                            _warningBanner(
                              'A record with this phone, or name and date of birth, already exists. '
                              'No merge is automatic. Confirm only after checking identifiers.',
                            ),
                            CheckboxListTile(
                              value: overrideDuplicate,
                              onChanged: (v) => setDialogState(() => overrideDuplicate = v ?? false),
                              title: const Text('Register separately after verification',
                                  style: TextStyle(fontSize: 12)),
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 8),
                    KButton('Save', kind: KButtonKind.primary, onTap: () async {
                      final navigator = Navigator.of(context);
                      final firstName = first.text.trim();
                      final lastName = last.text.trim();
                      final birth = dob.text.trim();
                      if (firstName.isEmpty || lastName.isEmpty) {
                        widget.onToast('First and last name are required');
                        return;
                      }
                      if (DateTime.tryParse(birth) == null) {
                        widget.onToast('Enter a valid date of birth');
                        return;
                      }
                      final possibleDuplicate = d.rows.any((r) =>
                        r.patient.id != existing?.id &&
                        ((phone.text.trim().isNotEmpty &&
                                r.patient.phone.trim().toLowerCase() ==
                                    phone.text.trim().toLowerCase()) ||
                            (r.patient.dateOfBirth == birth &&
                                r.patient.firstName.toLowerCase() == firstName.toLowerCase() &&
                                r.patient.lastName.toLowerCase() == lastName.toLowerCase())));
                      if (possibleDuplicate && !overrideDuplicate) {
                        setDialogState(() => showDuplicateWarning = true);
                        return;
                      }

                      final now = DateTime.now().toIso8601String();
                      final patient = Patient(
                        id: existing?.id ??
                            'p-${DateTime.now().microsecondsSinceEpoch}',
                        mrn: existing?.mrn ?? d.nextMrn,
                        firstName: firstName,
                        lastName: lastName,
                        dateOfBirth: birth,
                        sex: sex,
                        phone: phone.text.trim(),
                        address: addr.text.trim(),
                        sensitivity: sensitivity,
                        status: status,
                        primaryProviderId: existing?.primaryProviderId,
                        version: existing?.version ?? 1,
                        updatedAt: now,
                      );
                      try {
                        if (existing == null) {
                          await widget.repo.insertPatient(patient);
                        } else {
                          await widget.repo.updatePatient(patient);
                        }
                        if (nhis.text.trim().isNotEmpty) {
                          await widget.repo.addIdentifier(
                            patientId: patient.id,
                            identifierType: 'nhis',
                            value: nhis.text.trim(),
                            verified: true,
                          );
                        }
                      } on StateError catch (e) {
                        widget.onToast(e.message);
                        return;
                      } catch (_) {
                        widget.onToast('That MRN or identifier is already in use');
                        return;
                      }
                      navigator.pop();
                      widget.onToast(existing == null
                          ? 'Patient registered'
                          : 'Patient updated');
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

  // ------------------------------------------------- emergency registration
  void _openEmergencyDialog(_DirectoryData d) {
    final label = TextEditingController(text: 'Unknown ');
    final phone = TextEditingController();
    final notes = TextEditingController();
    final actor = TextEditingController(text: 'ED triage nurse');

    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) => Dialog(
          backgroundColor: KlonnColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 640),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Register emergency patient',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(
                      'Creates an unidentified record with an EM- number so care can start immediately. No guessed identity is stored.',
                      style: KlonnText.muted),
                  const SizedBox(height: 16),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _input('Emergency label', label),
                          const SizedBox(height: 12),
                          _input('Phone if known (optional)', phone),
                          const SizedBox(height: 12),
                          _input('Notes (optional)', notes),
                          const SizedBox(height: 12),
                          _input('Recorded by', actor),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 8),
                    KButton('Register emergency', kind: KButtonKind.danger, onTap: () async {
                      final navigator = Navigator.of(context);
                      if (label.text.trim().length < 3) {
                        widget.onToast('Enter a descriptive emergency label');
                        return;
                      }
                      if (actor.text.trim().isEmpty) {
                        widget.onToast('Record the staff member registering this record');
                        return;
                      }
                      final em = await widget.repo.registerEmergencyPatient(
                        label: label.text.trim(),
                        phone: phone.text.trim().isEmpty ? null : phone.text.trim(),
                        notes: notes.text.trim(),
                        recordedBy: actor.text.trim(),
                      );
                      navigator.pop();
                      widget.onToast('Emergency record ${em.mrn} created');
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

  // ------------------------------------------------------- conversion dialog
  void _openConvertDialog(Patient p, _DirectoryData d) {
    final first = TextEditingController();
    final last = TextEditingController();
    final dob = TextEditingController();
    final phone = TextEditingController(text: p.phone);
    final addr = TextEditingController();
    final actor = TextEditingController(text: 'ED registration officer');
    String sex = 'M';

    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) => Dialog(
          backgroundColor: KlonnColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 540, maxHeight: 680),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Convert to identified patient',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(
                      '${p.mrn} · ${p.fullName} → a new MRN ${d.nextMrn} is assigned and the full timeline is kept.',
                      style: KlonnText.muted),
                  const SizedBox(height: 16),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Expanded(child: _input('Verified first name', first)),
                            const SizedBox(width: 12),
                            Expanded(child: _input('Verified last name', last)),
                          ]),
                          const SizedBox(height: 12),
                          Row(children: [
                            Expanded(child: _input('Date of birth (YYYY-MM-DD)', dob)),
                            const SizedBox(width: 12),
                            Expanded(child: _dropdown('Sex', sex, ['M', 'F', 'U'],
                                (v) => setDialogState(() => sex = v))),
                          ]),
                          const SizedBox(height: 12),
                          _input('Phone', phone),
                          const SizedBox(height: 12),
                          _input('Address', addr),
                          const SizedBox(height: 12),
                          _input('Converted by', actor),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 8),
                    KButton('Convert', kind: KButtonKind.primary, onTap: () async {
                      final navigator = Navigator.of(context);
                      if (first.text.trim().isEmpty || last.text.trim().isEmpty) {
                        widget.onToast('Verified first and last name are required');
                        return;
                      }
                      if (DateTime.tryParse(dob.text.trim()) == null) {
                        widget.onToast('Enter a valid date of birth (YYYY-MM-DD)');
                        return;
                      }
                      if (actor.text.trim().isEmpty) {
                        widget.onToast('Record who verified this identity');
                        return;
                      }
                      try {
                        final updated = await widget.repo.convertEmergencyPatient(
                          patientId: p.id,
                          firstName: first.text.trim(),
                          lastName: last.text.trim(),
                          dateOfBirth: dob.text.trim(),
                          sex: sex,
                          phone: phone.text.trim(),
                          address: addr.text.trim(),
                          convertedBy: actor.text.trim(),
                        );
                        navigator.pop();
                        widget.onToast('Converted — ${updated.fullName} is now ${updated.mrn}');
                        _reload();
                      } on StateError catch (e) {
                        widget.onToast(e.message);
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

  // ---------------------------------------------------------- merge dialog
  Future<void> _openMergeDialog(Patient p, _DirectoryData d) async {
    final candidates = d.duplicates
        .where((q) => q.id != p.id && !q.isEmergency)
        .toList();
    if (candidates.isEmpty) {
      widget.onToast('No duplicate candidate available to merge');
      return;
    }
    final reason = TextEditingController();
    final reviewer = TextEditingController(text: 'Registration supervisor');
    String target = candidates.first.id;

    await showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) => Dialog(
          backgroundColor: KlonnColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 700),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Merge duplicate record',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(
                    'Survivor ${p.mrn} · ${p.fullName} stays canonical. The absorbed record is kept as an alias; no row is deleted.',
                    style: KlonnText.muted,
                  ),
                  const SizedBox(height: 14),
                  const Text('ABSORB INTO THIS RECORD', style: KlonnText.cap),
                  const SizedBox(height: 6),
                  for (final q in candidates)
                    InkWell(
                      onTap: () => setDialogState(() => target = q.id),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                        child: Row(children: [
                          Icon(
                            target == q.id
                                ? Icons.radio_button_checked
                                : Icons.radio_button_unchecked,
                            size: 18,
                            color: target == q.id ? KlonnColors.teal : KlonnColors.ink3,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${q.fullName} · ${q.mrn}',
                                    style: const TextStyle(fontSize: 12.5)),
                                Text('${q.dateOfBirth} · ${q.phone}', style: KlonnText.muted),
                              ],
                            ),
                          ),
                        ]),
                      ),
                    ),
                  const SizedBox(height: 12),
                  _input('Justification (at least 10 characters)', reason),
                  const SizedBox(height: 12),
                  _input('Reviewer', reviewer),
                  const SizedBox(height: 18),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 8),
                    KButton('Confirm merge', kind: KButtonKind.danger, onTap: () async {
                      final navigator = Navigator.of(context);
                      if (reason.text.trim().length < 10) {
                        widget.onToast('Give a clear merge justification');
                        return;
                      }
                      if (reviewer.text.trim().isEmpty) {
                        widget.onToast('A named reviewer is required');
                        return;
                      }
                      try {
                        final outcome = await widget.repo.mergePatients(
                          survivorId: p.id,
                          absorbedId: target,
                          reason: reason.text.trim(),
                          reviewer: reviewer.text.trim(),
                        );
                        navigator.pop();
                        widget.onToast(
                            'Merged · ${outcome.totalMoved} rows moved to ${p.mrn}');
                        _reload();
                      } on StateError catch (e) {
                        widget.onToast(e.message);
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

  Widget _warningBanner(String message) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: KlonnColors.goldSoft,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFFECD8A6)),
        ),
        child: Row(children: [
          const Icon(Icons.warning_amber_outlined, size: 16, color: KlonnColors.gold),
          const SizedBox(width: 9),
          Expanded(child: Text(message, style: const TextStyle(
              fontSize: 11.5, color: Color(0xFF6D5212)))),
        ]),
      );

  Widget _sectionTitle(String label) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(label, style: KlonnText.cap),
      );

  Widget _detail(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 120, child: Text(label, style: KlonnText.muted)),
            Expanded(child: Text(value.isEmpty ? '—' : value, style: KlonnText.body)),
          ],
        ),
      );

  Widget _input(String label, TextEditingController controller) => TextField(
        controller: controller,
        decoration: InputDecoration(labelText: label, isDense: true),
      );

  Widget _dropdown(String label, String value, List<String> options,
          ValueChanged<String> onChanged) =>
      DropdownButtonFormField<String>(
        initialValue: value,
        decoration: InputDecoration(labelText: label, isDense: true),
        items: [for (final o in options) DropdownMenuItem(value: o, child: Text(o))],
        onChanged: (v) => onChanged(v ?? options.first),
      );
}

class _DirectoryData {
  final List<PatientRow> rows;
  final List<Patient> duplicates;
  final String nextMrn;

  const _DirectoryData({
    required this.rows,
    required this.duplicates,
    required this.nextMrn,
  });

  static Future<_DirectoryData> load(AppRepository repo) async {
    final values = await Future.wait<dynamic>([
      repo.patientRows(),
      repo.duplicateCandidates(),
      repo.nextMrn(),
    ]);
    return _DirectoryData(
      rows: values[0] as List<PatientRow>,
      duplicates: values[1] as List<Patient>,
      nextMrn: values[2] as String,
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/disease_programmes.dart';
import '../../domain/models.dart';

/// Longitudinal care plans and disease-programme registers.
///
/// This is an actionable worklist, not a static summary: every status movement
/// is explicit, attributed to a named actor, written to the local record and
/// reflected in the chart timeline. The screen never infers progress from a
/// date or a clock tick.
class CareProgrammesScreen extends StatefulWidget {
  final AppRepository repo;
  final void Function(String message) onToast;
  final void Function(String patientId) onOpenChart;
  final String actorId;
  final bool Function(String patientId) canWrite;

  const CareProgrammesScreen({
    super.key,
    required this.repo,
    required this.onToast,
    required this.onOpenChart,
    required this.actorId,
    required this.canWrite,
  });

  static Widget _field(String label, TextEditingController controller,
      {TextInputAction action = TextInputAction.next}) {
    return TextFormField(
      controller: controller,
      textInputAction: action,
      decoration: InputDecoration(labelText: label, isDense: true),
    );
  }

  @override
  State<CareProgrammesScreen> createState() => _CareProgrammesScreenState();
}

class _CareProgrammesScreenState extends State<CareProgrammesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late Future<_CareData> _future;
  bool _busy = false;
  String _programmeFilter = 'All';

  @override
  void initState() {
    super.initState();
    // Eager creation: the shell can dispose this page while its first load is
    // still running, and a lazy controller would then use a dead context.
    _tabs = TabController(length: 2, vsync: this);
    _future = _CareData.load(widget.repo);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() => _future = _CareData.load(widget.repo));
  }

  Future<bool> _run(
    String success,
    String patientId,
    Future<void> Function() change,
  ) async {
    if (_busy) return false;
    if (patientId.isNotEmpty && !widget.canWrite(patientId)) {
      widget.onToast('Care-plan changes are not permitted for this patient');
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
    return FutureBuilder<_CareData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError || snap.data == null) {
          return KEmptyState(
            icon: Icons.folder_off_outlined,
            title: 'Unable to load care programmes',
            message: '${snap.error ?? 'Unknown error'}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final data = snap.data!;
        final plans = _programmeFilter == 'All'
            ? data.plans
            : data.plans
                .where((p) => p.programmeId == _programmeFilter)
                .toList();
        final enrolments = _programmeFilter == 'All'
            ? data.enrolments
            : data.enrolments
                .where((e) => e.programmeId == _programmeFilter)
                .toList();
        final active = data.plans.where((p) => p.isActive).toList();
        final due = active.where((p) => p.isReviewDue).toList();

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
                      Text('Care plans & programmes', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text(
                        'Longitudinal plans, named goals and attributed programme follow-up · local record',
                        style: KlonnText.subtitle,
                      ),
                    ],
                  ),
                ),
                KButton('Enrol patient', icon: Icons.group_add_outlined,
                    onTap: _busy ? null : () => _openEnrolment(data)),
                const SizedBox(width: 8),
                KButton('New care plan', icon: Icons.add_task_outlined,
                    kind: KButtonKind.primary,
                    onTap: _busy ? null : () => _openNewPlan(data)),
              ],
            ),
            const SizedBox(height: 14),
            KStatStrip(
              stats: [
                KStat(label: 'Active plans', value: '${active.length}',
                    detail: '${data.plans.length} all-time plans',
                    icon: Icons.assignment_outlined),
                KStat(label: 'Review due', value: '${due.length}',
                    detail: 'Within 7 days or overdue',
                    valueColor: due.isEmpty ? null : KlonnColors.gold,
                    icon: Icons.event_busy_outlined),
                KStat(label: 'Programme enrolments', value: '${data.activeEnrolments.length}',
                    detail: '${data.enrolments.length} all-time',
                    icon: Icons.health_and_safety_outlined),
                KStat(label: 'Patients on a programme', value: '${data.activeEnrolments.map((e) => e.patientId).toSet().length}',
                    detail: 'Distinct patients', icon: Icons.people_outline),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Programme:', style: KlonnText.muted),
                for (final p in ['All', ...DiseaseProgrammeCatalog.all.map((e) => e.id)])
                  ChoiceChip(
                    label: Text(p == 'All' ? 'All' : DiseaseProgrammeCatalog.label(p)),
                    selected: _programmeFilter == p,
                    onSelected: (_) => setState(() => _programmeFilter = p),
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
                Tab(text: 'Care plans (${plans.length})'),
                Tab(text: 'Programme register (${enrolments.length})'),
              ],
            ),
            const SizedBox(height: 12),
            AnimatedBuilder(
              animation: _tabs,
              builder: (context, _) => _tabs.index == 0
                  ? _planTable(data, plans)
                  : _enrolmentTable(data, enrolments),
            ),
          ],
        );
      },
    );
  }

  Widget _planTable(_CareData data, List<CarePlan> plans) {
    return KDataTable<CarePlan>(
      key: const ValueKey<String>('care-plans-table'),
      rows: plans,
      searchHint: 'Search patient, plan, programme or owner…',
      onRowTap: (row) => _openPlan(data, row),
      trailingWidth: 180,
      emptyTitle: 'No care plans yet',
      emptyMessage: 'Start a plan to track goals, actions and review dates.',
      columns: [
        KColumn<CarePlan>(
          label: 'Patient',
          width: 1.2,
          value: (p) => data.patientLabel(p.patientId),
          cell: (p) => Text(data.patientLabel(p.patientId),
              overflow: TextOverflow.ellipsis),
        ),
        KColumn<CarePlan>(
          label: 'Plan',
          width: 1.6,
          value: (p) => '${p.title} ${p.description}',
          cell: (p) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p.title, overflow: TextOverflow.ellipsis),
              if (p.description.isNotEmpty)
                Text(p.description, style: KlonnText.muted,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
        KColumn<CarePlan>(
          label: 'Programme',
          width: 1.1,
          value: (p) => DiseaseProgrammeCatalog.label(p.programmeId),
          filterKey: 'programme',
          filterOptionsLabel: 'Programme',
          cell: (p) => Text(DiseaseProgrammeCatalog.label(p.programmeId),
              overflow: TextOverflow.ellipsis),
        ),
        KColumn<CarePlan>(
          label: 'Owner',
          width: 0.9,
          value: (p) => p.ownerId,
          cell: (p) => Text(p.ownerId, overflow: TextOverflow.ellipsis),
        ),
        KColumn<CarePlan>(
          label: 'Next review',
          width: 0.9,
          value: (p) => p.nextReviewDate ?? '',
          cell: (p) => Text(_date(p.nextReviewDate),
              overflow: TextOverflow.ellipsis),
        ),
        KColumn<CarePlan>(
          label: 'Status',
          width: 0.8,
          value: (p) => p.status,
          filterKey: 'status',
          filterOptionsLabel: 'Status',
          cell: (p) => KStatus(p.status, tone: _tone(p.status)),
        ),
      ],
      trailingActions: (p) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          KButton('Open', onTap: () => _openPlan(data, p)),
          const SizedBox(width: 6),
          KIconButton(icon: Icons.person_outline, tooltip: 'Open chart',
              onTap: () => widget.onOpenChart(p.patientId)),
        ],
      ),
    );
  }

  Widget _enrolmentTable(_CareData data, List<ProgrammeEnrolment> rows) {
    return KDataTable<ProgrammeEnrolment>(
      key: const ValueKey<String>('programme-register-table'),
      rows: rows,
      searchHint: 'Search patient, programme, stage or risk…',
      onRowTap: (row) => _openEnrolmentUpdate(data, row),
      trailingWidth: 190,
      emptyTitle: 'No programme enrolments',
      emptyMessage: 'Enrol a patient to start a disease-programme register.',
      columns: [
        KColumn<ProgrammeEnrolment>(
          label: 'Patient',
          width: 1.25,
          value: (e) => data.patientLabel(e.patientId),
          cell: (e) => Text(data.patientLabel(e.patientId),
              overflow: TextOverflow.ellipsis),
        ),
        KColumn<ProgrammeEnrolment>(
          label: 'Programme',
          width: 1.3,
          value: (e) => DiseaseProgrammeCatalog.label(e.programmeId),
          filterKey: 'programme',
          filterOptionsLabel: 'Programme',
          cell: (e) => Text(DiseaseProgrammeCatalog.label(e.programmeId),
              overflow: TextOverflow.ellipsis),
        ),
        KColumn<ProgrammeEnrolment>(
          label: 'Stage',
          width: 0.9,
          value: (e) => e.stage,
          cell: (e) => Text(e.stage, overflow: TextOverflow.ellipsis),
        ),
        KColumn<ProgrammeEnrolment>(
          label: 'Risk',
          width: 0.7,
          value: (e) => e.riskTier,
          filterKey: 'risk',
          filterOptionsLabel: 'Risk',
          cell: (e) => KStatus(e.riskTier,
              tone: e.riskTier == 'high' ? KTone.critical : KTone.neutral),
        ),
        KColumn<ProgrammeEnrolment>(
          label: 'Next due',
          width: 0.85,
          value: (e) => e.nextDueAt ?? '',
          cell: (e) => Text(_date(e.nextDueAt), overflow: TextOverflow.ellipsis),
        ),
        KColumn<ProgrammeEnrolment>(
          label: 'Status',
          width: 0.8,
          value: (e) => e.status,
          filterKey: 'status',
          filterOptionsLabel: 'Status',
          cell: (e) => KStatus(e.status, tone: _tone(e.status)),
        ),
      ],
      trailingActions: (e) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          KButton('Update', onTap: () => _openEnrolmentUpdate(data, e)),
          const SizedBox(width: 6),
          KIconButton(icon: Icons.person_outline, tooltip: 'Open chart',
              onTap: () => widget.onOpenChart(e.patientId)),
        ],
      ),
    );
  }

  Future<void> _openNewPlan(_CareData data) async {
    Patient? patient;
    var programme = 'general';
    final title = TextEditingController();
    final description = TextEditingController();
    final owner = TextEditingController(text: widget.actorId);
    final targetDate = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Start a care plan'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<Patient?>(
                    key: ValueKey<String>('plan-patient-${patient?.id ?? 'new'}'),
                    initialValue: patient,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Patient'),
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
                  DropdownButtonFormField<String>(
                    key: ValueKey<String>('plan-programme-$programme'),
                    initialValue: programme,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Programme'),
                    items: [
                      for (final p in DiseaseProgrammeCatalog.all)
                        DropdownMenuItem<String>(
                          value: p.id,
                          child: Text(p.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setDialogState(() => programme = v ?? 'general'),
                  ),
                  const SizedBox(height: 10),
                  _field('Title', title),
                  const SizedBox(height: 10),
                  _field('Description (optional)', description),
                  const SizedBox(height: 10),
                  _field('Owner', owner),
                  const SizedBox(height: 10),
                  _field('Target review date (YYYY-MM-DD)', targetDate),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel')),
            TextButton(
              onPressed: () {
                if (patient == null) {
                  widget.onToast('Choose a patient');
                  return;
                }
                if (title.text.trim().isEmpty) {
                  widget.onToast('A care plan needs a title');
                  return;
                }
                if (targetDate.text.trim().isNotEmpty &&
                    DateTime.tryParse(targetDate.text.trim()) == null) {
                  widget.onToast('Enter a valid review date');
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Create plan'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || patient == null) return;
    await _run(
      'Care plan started',
      patient!.id,
      () => widget.repo.createCarePlan(
        patientId: patient!.id,
        title: title.text,
        description: description.text,
        programmeId: programme,
        ownerId: owner.text.trim().isEmpty ? widget.actorId : owner.text.trim(),
        createdBy: widget.actorId,
        targetReviewDate: targetDate.text.trim().isEmpty
            ? null
            : targetDate.text.trim(),
      ),
    );
  }

  Future<void> _openEnrolment(_CareData data) async {
    Patient? patient;
    var programme = DiseaseProgrammeCatalog.all.first.id;
    var stage = DiseaseProgrammeCatalog.all.first.stages.first;
    var risk = 'routine';
    final nextDue = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final catalogue = DiseaseProgrammeCatalog.byId(programme);
          return AlertDialog(
            title: const Text('Enrol patient in a programme'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<Patient?>(
                      key: ValueKey<String>('enrol-patient-${patient?.id ?? 'new'}'),
                      initialValue: patient,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Patient'),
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
                    DropdownButtonFormField<String>(
                      key: ValueKey<String>('enrol-programme-$programme'),
                      initialValue: programme,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Programme'),
                      items: [
                        for (final p in DiseaseProgrammeCatalog.all)
                          DropdownMenuItem<String>(
                            value: p.id,
                            child: Text(p.name, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (v) => setDialogState(() {
                        programme = v ?? programme;
                        stage = DiseaseProgrammeCatalog.byId(programme).stages.first;
                      }),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      key: ValueKey<String>('enrol-stage-$stage'),
                      initialValue: stage,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Stage'),
                      items: [
                        for (final s in catalogue.stages)
                          DropdownMenuItem<String>(value: s, child: Text(s)),
                      ],
                      onChanged: (v) => setDialogState(() => stage = v ?? stage),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      key: ValueKey<String>('enrol-risk-$risk'),
                      initialValue: risk,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Risk tier'),
                      items: const [
                        DropdownMenuItem(value: 'routine', child: Text('routine')),
                        DropdownMenuItem(value: 'moderate', child: Text('moderate')),
                        DropdownMenuItem(value: 'high', child: Text('high')),
                      ],
                      onChanged: (v) => setDialogState(() => risk = v ?? 'routine'),
                    ),
                    const SizedBox(height: 10),
                    _field('Next due (YYYY-MM-DD, optional)', nextDue),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('Cancel')),
              TextButton(
                onPressed: () {
                  if (patient == null) {
                    widget.onToast('Choose a patient');
                    return;
                  }
                  if (nextDue.text.trim().isNotEmpty &&
                      DateTime.tryParse(nextDue.text.trim()) == null) {
                    widget.onToast('Enter a valid due date');
                    return;
                  }
                  Navigator.pop(dialogContext, true);
                },
                child: const Text('Enrol'),
              ),
            ],
          );
        },
      ),
    );
    if (ok != true || patient == null) return;
    await _run(
      'Patient enrolled in ${DiseaseProgrammeCatalog.label(programme)}',
      patient!.id,
      () => widget.repo.enrolInProgramme(
        patientId: patient!.id,
        programmeId: programme,
        stage: stage,
        riskTier: risk,
        nextDueAt: nextDue.text.trim().isEmpty ? null : nextDue.text.trim(),
        enrolledBy: widget.actorId,
      ),
    );
  }

  Future<void> _openEnrolmentUpdate(
      _CareData data, ProgrammeEnrolment enrolment) async {
    var stage = enrolment.stage;
    var status = enrolment.status;
    final nextDue = TextEditingController(text: enrolment.nextDueAt ?? '');
    final note = TextEditingController();
    final catalogue = DiseaseProgrammeCatalog.byId(enrolment.programmeId);
    final stages = <String>{enrolment.stage, ...catalogue.stages}.toList();

    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Programme follow-up'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(data.patientLabel(enrolment.patientId),
                      style: KlonnText.subtitle),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    key: ValueKey<String>('update-stage-$stage'),
                    initialValue: stages.contains(stage) ? stage : stages.first,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Stage'),
                    items: [
                      for (final s in stages)
                        DropdownMenuItem<String>(value: s, child: Text(s)),
                    ],
                    onChanged: (v) => setDialogState(() => stage = v ?? stage),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    key: ValueKey<String>('enrol-status-$status'),
                    initialValue: status,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: const [
                      DropdownMenuItem(value: 'active', child: Text('active')),
                      DropdownMenuItem(value: 'completed', child: Text('completed')),
                      DropdownMenuItem(value: 'exited', child: Text('exited')),
                    ],
                    onChanged: (v) => setDialogState(() => status = v ?? 'active'),
                  ),
                  const SizedBox(height: 10),
                  _field('Next due (YYYY-MM-DD)', nextDue),
                  const SizedBox(height: 10),
                  _field('Reason / note', note),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel')),
            TextButton(
              onPressed: () {
                if (status != 'active' && note.text.trim().isEmpty) {
                  widget.onToast('Ending a programme needs a reason');
                  return;
                }
                if (nextDue.text.trim().isNotEmpty &&
                    DateTime.tryParse(nextDue.text.trim()) == null) {
                  widget.onToast('Enter a valid due date');
                  return;
                }
                Navigator.pop(dialogContext, true);
              },
              child: const Text('Save follow-up'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _run(
      'Programme follow-up saved',
      enrolment.patientId,
      () => widget.repo.updateProgrammeEnrolment(
        enrolment.id,
        stage: stage,
        status: status == enrolment.status ? null : status,
        nextDueAt: nextDue.text.trim().isEmpty ? null : nextDue.text.trim(),
        note: note.text,
        actor: widget.actorId,
      ),
    );
  }

  Future<void> _openPlan(_CareData data, CarePlan plan) async {
    await showDialog<void>(
      context: context,
      builder: (_) => CarePlanDialog(
        repo: widget.repo,
        plan: plan,
        patientLabel: data.patientLabel(plan.patientId),
        actorId: widget.actorId,
        canWrite: widget.canWrite,
        onToast: widget.onToast,
        onChanged: _reload,
      ),
    );
  }

  static Widget _field(String label, TextEditingController controller,
      {TextInputAction action = TextInputAction.next}) {
    return TextFormField(
      controller: controller,
      textInputAction: action,
      decoration: InputDecoration(labelText: label, isDense: true),
    );
  }
}

class _CareData {
  final List<Patient> patients;
  final List<CarePlan> plans;
  final List<ProgrammeEnrolment> enrolments;

  const _CareData({
    required this.patients,
    required this.plans,
    required this.enrolments,
  });

  List<ProgrammeEnrolment> get activeEnrolments =>
      enrolments.where((e) => e.isActive).toList();

  String patientLabel(String id) {
    final p = patients.where((e) => e.id == id).toList();
    if (p.isEmpty) return id;
    return '${p.first.fullName} · ${p.first.mrn}';
  }

  static Future<_CareData> load(AppRepository repo) async {
    final results = await Future.wait([
      repo.patients(),
      repo.allCarePlans(),
      repo.programmeEnrolments(),
    ]);
    return _CareData(
      patients: results[0] as List<Patient>,
      plans: results[1] as List<CarePlan>,
      enrolments: results[2] as List<ProgrammeEnrolment>,
    );
  }
}

/// Detail workspace for one plan: goals, interventions and the append-only
/// status history. Each tab is backed by the durable local record.
class CarePlanDialog extends StatefulWidget {
  final AppRepository repo;
  final CarePlan plan;
  final String patientLabel;
  final String actorId;
  final bool Function(String patientId) canWrite;
  final void Function(String message) onToast;
  final VoidCallback onChanged;

  const CarePlanDialog({
    super.key,
    required this.repo,
    required this.plan,
    required this.patientLabel,
    required this.actorId,
    required this.canWrite,
    required this.onToast,
    required this.onChanged,
  });

  @override
  State<CarePlanDialog> createState() => _CarePlanDialogState();
}

class _PlanDetail {
  final List<CarePlanGoal> goals;
  final List<CarePlanIntervention> interventions;
  final List<CarePlanStatusEvent> history;

  const _PlanDetail({
    required this.goals,
    required this.interventions,
    required this.history,
  });

  static Future<_PlanDetail> load(AppRepository repo, String planId) async {
    final results = await Future.wait([
      repo.carePlanGoals(planId),
      repo.carePlanInterventions(planId),
      repo.carePlanHistory(planId),
    ]);
    return _PlanDetail(
      goals: results[0] as List<CarePlanGoal>,
      interventions: results[1] as List<CarePlanIntervention>,
      history: results[2] as List<CarePlanStatusEvent>,
    );
  }
}

class _CarePlanDialogState extends State<CarePlanDialog>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late Future<_PlanDetail> _future;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _future = _PlanDetail.load(widget.repo, widget.plan.id);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() => _future = _PlanDetail.load(widget.repo, widget.plan.id));
    widget.onChanged();
  }

  Future<bool> _run(String success, Future<void> Function() change) async {
    if (_busy) return false;
    if (!widget.canWrite(widget.plan.patientId)) {
      widget.onToast('Care-plan changes are not permitted for this patient');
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
    return Dialog(
      child: SizedBox(
        width: 940,
        height: 660,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 16, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.plan.title,
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 3),
                        Text(
                          '${widget.patientLabel} · '
                          '${DiseaseProgrammeCatalog.label(widget.plan.programmeId)} · '
                          'started ${_date(widget.plan.startedOn)} · '
                          'next review ${_date(widget.plan.nextReviewDate)}',
                          style: KlonnText.muted,
                        ),
                      ],
                    ),
                  ),
                  KStatus(widget.plan.status, tone: _tone(widget.plan.status)),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_outlined),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: Wrap(
                spacing: 7,
                runSpacing: 7,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (widget.plan.isActive) ...[
                    KButton('Add goal', icon: Icons.flag_outlined,
                        onTap: _busy ? null : _addGoal),
                    KButton('Add action', icon: Icons.task_alt_outlined,
                        onTap: _busy ? null : _addIntervention),
                    KButton('Record review', icon: Icons.fact_check_outlined,
                        onTap: _busy ? null : _recordReview),
                    KButton('Close plan', icon: Icons.archive_outlined,
                        kind: KButtonKind.danger,
                        onTap: _busy ? null : _closePlan),
                  ] else
                    Text(
                      'Closed ${_date(widget.plan.closedAt)} · ${widget.plan.closedReason ?? '—'}',
                      style: KlonnText.muted,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            TabBar(
              controller: _tabs,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: KlonnColors.ink2,
              unselectedLabelColor: KlonnColors.ink3,
              indicatorColor: KlonnColors.teal,
              tabs: const [
                Tab(text: 'Goals'),
                Tab(text: 'Actions'),
                Tab(text: 'History'),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: AnimatedBuilder(
                animation: _tabs,
                builder: (context, _) => FutureBuilder<_PlanDetail>(
                  future: _future,
                  builder: (context, snap) {
                    if (snap.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snap.hasError || snap.data == null) {
                      return KEmptyState(
                        icon: Icons.error_outline,
                        title: 'Unable to load plan detail',
                        message: '${snap.error ?? 'Unknown error'}',
                        action: KButton('Retry', onTap: _reload),
                      );
                    }
                    final detail = snap.data!;
                    return switch (_tabs.index) {
                      0 => _goalTable(detail),
                      1 => _interventionTable(detail),
                      _ => _historyTable(detail),
                    };
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _goalTable(_PlanDetail detail) {
    return KDataTable<CarePlanGoal>(
      key: const ValueKey<String>('care-goals-table'),
      rows: detail.goals,
      searchHint: 'Search goals…',
      trailingWidth: 190,
      emptyTitle: 'No goals recorded',
      emptyMessage: 'Add a measurable goal to make this plan actionable.',
      columns: [
        KColumn<CarePlanGoal>(
          label: 'Goal',
          width: 2,
          value: (g) => '${g.description} ${g.measure}',
          cell: (g) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(g.description, overflow: TextOverflow.ellipsis),
              if (g.measure.isNotEmpty)
                Text(g.measure, style: KlonnText.muted,
                    overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
        KColumn<CarePlanGoal>(
          label: 'Baseline → target',
          width: 1.2,
          value: (g) => '${g.baseline} ${g.targetValue} ${g.unit}',
          cell: (g) => Text(
            g.baseline.isEmpty && g.targetValue.isEmpty
                ? '—'
                : '${g.baseline} → ${g.targetValue} ${g.unit}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
        KColumn<CarePlanGoal>(
          label: 'Target date',
          width: 0.8,
          value: (g) => g.targetDate ?? '',
          cell: (g) => Text(_date(g.targetDate), overflow: TextOverflow.ellipsis),
        ),
        KColumn<CarePlanGoal>(
          label: 'Status',
          width: 0.8,
          value: (g) => g.status,
          filterKey: 'status',
          filterOptionsLabel: 'Status',
          cell: (g) => KStatus(g.status, tone: _tone(g.status)),
        ),
      ],
      trailingActions: (g) {
        if (!g.isActive || !widget.plan.isActive) {
          return const SizedBox.shrink();
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            KButton('Achieve',
                onTap: () => _run('Goal achieved', () => widget.repo
                    .setCarePlanGoalStatus(g.id, 'achieved',
                        actor: widget.actorId))),
            const SizedBox(width: 6),
            KButton('Stop',
                onTap: () => _run('Goal discontinued', () => widget.repo
                    .setCarePlanGoalStatus(g.id, 'discontinued',
                        actor: widget.actorId))),
          ],
        );
      },
    );
  }

  Widget _interventionTable(_PlanDetail detail) {
    return KDataTable<CarePlanIntervention>(
      key: const ValueKey<String>('care-interventions-table'),
      rows: detail.interventions,
      searchHint: 'Search actions…',
      trailingWidth: 250,
      emptyTitle: 'No actions recorded',
      emptyMessage: 'Add an action so the plan can be carried out.',
      columns: [
        KColumn<CarePlanIntervention>(
          label: 'Action',
          width: 2,
          value: (i) => '${i.description} ${i.frequency}',
          cell: (i) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(i.description, overflow: TextOverflow.ellipsis),
              if (i.frequency.isNotEmpty)
                Text(i.frequency, style: KlonnText.muted,
                    overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
        KColumn<CarePlanIntervention>(
          label: 'Type',
          width: 0.8,
          value: (i) => i.type,
          filterKey: 'type',
          filterOptionsLabel: 'Type',
          cell: (i) => Text(i.type, overflow: TextOverflow.ellipsis),
        ),
        KColumn<CarePlanIntervention>(
          label: 'Due',
          width: 0.8,
          value: (i) => i.dueDate ?? '',
          cell: (i) => Text(_date(i.dueDate), overflow: TextOverflow.ellipsis),
        ),
        KColumn<CarePlanIntervention>(
          label: 'Assigned',
          width: 0.9,
          value: (i) => i.assignedTo,
          cell: (i) => Text(i.assignedTo.isEmpty ? '—' : i.assignedTo,
              overflow: TextOverflow.ellipsis),
        ),
        KColumn<CarePlanIntervention>(
          label: 'Status',
          width: 0.8,
          value: (i) => i.status,
          filterKey: 'status',
          filterOptionsLabel: 'Status',
          cell: (i) => KStatus(i.status, tone: _tone(i.status)),
        ),
      ],
      trailingActions: (i) {
        if (i.isTerminal || !widget.plan.isActive) {
          return const SizedBox.shrink();
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (i.status != 'in_progress')
              KButton('Start',
                  onTap: () => _run('Action started', () => widget.repo
                      .setCarePlanInterventionStatus(i.id, 'in_progress',
                          completedBy: widget.actorId,
                          actor: widget.actorId))),
            if (i.status != 'in_progress') const SizedBox(width: 6),
            KButton('Done',
                onTap: () => _run('Action completed', () => widget.repo
                    .setCarePlanInterventionStatus(i.id, 'done',
                        completedBy: widget.actorId, actor: widget.actorId))),
            const SizedBox(width: 6),
            KButton(i.status == 'deferred' ? 'Resume' : 'Defer',
                onTap: () => _run(
                    i.status == 'deferred' ? 'Action resumed' : 'Action deferred',
                    () => widget.repo.setCarePlanInterventionStatus(
                      i.id,
                      i.status == 'deferred' ? 'in_progress' : 'deferred',
                      completedBy: widget.actorId,
                      actor: widget.actorId,
                    ))),
          ],
        );
      },
    );
  }

  Widget _historyTable(_PlanDetail detail) {
    return KDataTable<CarePlanStatusEvent>(
      key: const ValueKey<String>('care-history-table'),
      rows: detail.history,
      searchHint: 'Search transitions, actors or reasons…',
      trailingWidth: 40,
      emptyTitle: 'No transitions yet',
      emptyMessage: 'Status changes and reviews are appended here with a reason.',
      columns: [
        KColumn<CarePlanStatusEvent>(
          label: 'When',
          width: 1,
          value: (e) => e.changedAt,
          cell: (e) => Text(_date(e.changedAt), overflow: TextOverflow.ellipsis),
        ),
        KColumn<CarePlanStatusEvent>(
          label: 'Transition',
          width: 1,
          value: (e) => '${e.fromStatus} → ${e.toStatus}',
          cell: (e) => Text('${e.fromStatus} → ${e.toStatus}',
              overflow: TextOverflow.ellipsis),
        ),
        KColumn<CarePlanStatusEvent>(
          label: 'Actor',
          width: 0.9,
          value: (e) => e.changedBy,
          cell: (e) => Text(e.changedBy, overflow: TextOverflow.ellipsis),
        ),
        KColumn<CarePlanStatusEvent>(
          label: 'Reason',
          width: 2,
          value: (e) => e.reason,
          cell: (e) => Text(e.reason.isEmpty ? '—' : e.reason,
              overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }

  Future<void> _addGoal() async {
    final description = TextEditingController();
    final measure = TextEditingController();
    final baseline = TextEditingController();
    final target = TextEditingController();
    final unit = TextEditingController();
    final targetDate = TextEditingController();
    final ok = await _formDialog(
      title: 'Add a goal',
      children: (_) => [
        CareProgrammesScreen._field('Goal', description),
        const SizedBox(height: 10),
        CareProgrammesScreen._field('Measure (e.g. HbA1c)', measure),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: CareProgrammesScreen._field('Baseline', baseline)),
          const SizedBox(width: 8),
          Expanded(child: CareProgrammesScreen._field('Target', target)),
          const SizedBox(width: 8),
          Expanded(child: CareProgrammesScreen._field('Unit', unit)),
        ]),
        const SizedBox(height: 10),
        CareProgrammesScreen._field('Target date (YYYY-MM-DD)', targetDate),
      ],
      validate: () {
        if (description.text.trim().isEmpty) return 'A goal needs a description';
        if (targetDate.text.trim().isNotEmpty &&
            DateTime.tryParse(targetDate.text.trim()) == null) {
          return 'Enter a valid target date';
        }
        return null;
      },
      actionLabel: 'Add goal',
    );
    if (!ok) return;
    await _run('Goal added', () => widget.repo.addCarePlanGoal(
          planId: widget.plan.id,
          description: description.text,
          measure: measure.text,
          baseline: baseline.text,
          targetValue: target.text,
          unit: unit.text,
          targetDate: targetDate.text.trim().isEmpty
              ? null
              : targetDate.text.trim(),
          sequence: 0,
          actor: widget.actorId,
        ));
  }

  Future<void> _addIntervention() async {
    var type = 'task';
    final description = TextEditingController();
    final frequency = TextEditingController();
    final dueDate = TextEditingController();
    final assigned = TextEditingController();
    final ok = await _formDialog(
      title: 'Add an action',
      children: (setDialogState) => [
        CareProgrammesScreen._field('Action', description),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          key: ValueKey<String>('action-type-$type'),
          initialValue: type,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Type', isDense: true),
          items: const [
            DropdownMenuItem(value: 'task', child: Text('task')),
            DropdownMenuItem(value: 'medication', child: Text('medication')),
            DropdownMenuItem(value: 'lab', child: Text('lab')),
            DropdownMenuItem(value: 'education', child: Text('education')),
            DropdownMenuItem(value: 'referral', child: Text('referral')),
          ],
          onChanged: (v) => setDialogState(() => type = v ?? 'task'),
        ),
        const SizedBox(height: 10),
        CareProgrammesScreen._field('Frequency (e.g. daily)', frequency),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: CareProgrammesScreen._field('Due date (YYYY-MM-DD)', dueDate)),
          const SizedBox(width: 8),
          Expanded(child: CareProgrammesScreen._field('Assigned to', assigned)),
        ]),
      ],
      validate: () {
        if (description.text.trim().isEmpty) return 'An action needs a description';
        if (dueDate.text.trim().isNotEmpty &&
            DateTime.tryParse(dueDate.text.trim()) == null) {
          return 'Enter a valid due date';
        }
        return null;
      },
      actionLabel: 'Add action',
    );
    if (!ok) return;
    await _run('Action added', () => widget.repo.addCarePlanIntervention(
          planId: widget.plan.id,
          description: description.text,
          type: type,
          frequency: frequency.text,
          dueDate: dueDate.text.trim().isEmpty ? null : dueDate.text.trim(),
          assignedTo: assigned.text,
          actor: widget.actorId,
        ));
  }

  Future<void> _recordReview() async {
    final outcome = TextEditingController();
    final nextDate = TextEditingController(
      text: widget.plan.nextReviewDate ?? '',
    );
    final notes = TextEditingController();
    final ok = await _formDialog(
      title: 'Record a care-plan review',
      children: (_) => [
        CareProgrammesScreen._field('Outcome', outcome),
        const SizedBox(height: 10),
        CareProgrammesScreen._field('Next review (YYYY-MM-DD)', nextDate),
        const SizedBox(height: 10),
        CareProgrammesScreen._field('Notes', notes),
      ],
      validate: () {
        if (outcome.text.trim().isEmpty) return 'A review needs an outcome';
        if (nextDate.text.trim().isNotEmpty &&
            DateTime.tryParse(nextDate.text.trim()) == null) {
          return 'Enter a valid review date';
        }
        return null;
      },
      actionLabel: 'Record review',
    );
    if (!ok) return;
    await _run('Review recorded', () => widget.repo.recordCarePlanReview(
          widget.plan.id,
          reviewer: widget.actorId,
          outcome: outcome.text,
          nextReviewAt: nextDate.text.trim().isEmpty
              ? null
              : nextDate.text.trim(),
          notes: notes.text,
        ));
  }

  Future<void> _closePlan() async {
    var status = 'completed';
    final reason = TextEditingController();
    final ok = await _formDialog(
      title: 'Close care plan',
      children: (setDialogState) => [
        DropdownButtonFormField<String>(
          key: ValueKey<String>('close-status-$status'),
          initialValue: status,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Status', isDense: true),
          items: const [
            DropdownMenuItem(value: 'completed', child: Text('completed')),
            DropdownMenuItem(value: 'cancelled', child: Text('cancelled')),
          ],
          onChanged: (v) => setDialogState(() => status = v ?? 'completed'),
        ),
        const SizedBox(height: 10),
        CareProgrammesScreen._field('Reason', reason),
      ],
      validate: () => reason.text.trim().isEmpty
          ? 'Closing a plan needs a reason'
          : null,
      actionLabel: 'Close plan',
    );
    if (!ok) return;
    final closed = await _run('Care plan closed', () => widget.repo
        .updateCarePlanStatus(widget.plan.id,
            status: status,
            reason: reason.text,
            actor: widget.actorId));
    if (closed && mounted) Navigator.of(context).pop();
  }

  Future<bool> _formDialog({
    required String title,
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
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children(setDialogState),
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
}

String _date(String? value) {
  if (value == null || value.isEmpty) return '—';
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return value;
  final d = parsed.toLocal();
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

KTone _tone(String status) => switch (status) {
      'active' || 'achieved' || 'done' || 'completed' => KTone.positive,
      'cancelled' || 'discontinued' || 'exited' => KTone.neutral,
      'in_progress' || 'reviewed' || 'deferred' => KTone.info,
      _ => KTone.warning,
    };

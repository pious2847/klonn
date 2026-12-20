import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';
import 'triage_data.dart';

/// Triage and outpatient worklist tied directly to the local clinical record.
/// Appointments are booked in clinic time; check-in, calling and completion are
/// separate, explicit steps. No state change is inferred from a clock tick.
class TriageScreen extends StatefulWidget {
  final AppRepository repo;
  final void Function(String message) onToast;
  final void Function(String patientId) onOpenChart;
  final String actorName;
  final String actorId;
  final bool allowSensitiveDetails;

  const TriageScreen({
    super.key,
    required this.repo,
    required this.onToast,
    required this.onOpenChart,
    required this.actorName,
    required this.actorId,
    this.allowSensitiveDetails = true,
  });

  @override
  State<TriageScreen> createState() => _TriageScreenState();
}

class _TriageScreenState extends State<TriageScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late Future<_TriageData> _future;
  String _department = 'All';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Initialize eagerly: the screen can be disposed before its loading
    // future completes, and a lazily created controller would then be built
    // from an already deactivated context.
    _tabs = TabController(length: 2, vsync: this);
    _future = _TriageData.load(widget.repo);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() {
      _future = _TriageData.load(widget.repo);
    });
  }

  String _departmentOf(QueueView entry) => entry.department;
  String _departmentOfAppointment(AppointmentView entry) => entry.department;

  bool get _allVisible => _department == 'All';

  Future<void> _run(
    String success,
    String action,
    FutureOr<void> Function() change, {
    required String patientId,
    Map<String, Object?> context = const {},
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await change();
      await widget.repo.logClinicalAction(
        actor: widget.actorId,
        action: action,
        patientId: patientId,
        reason: success,
        context: {'department': _department, ...context},
      );
      widget.onToast(success);
    } catch (error) {
      widget.onToast('Action not completed: $error');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _reload();
      }
    }
  }

  Future<void> _setAppointment(AppointmentView appointment, String to) async {
    final reason = switch (to) {
      'checked_in' => 'Appointment checked in',
      'completed' => 'Appointment completed',
      'cancelled' => 'Appointment cancelled',
      'no_show' => 'Recorded as no show',
      _ => 'Appointment updated',
    };
    String? queueEntryId;
    if (to == 'checked_in') {
      // Clicking Check in twice must not create a duplicate active entry. If
      // this booking already created a queue row, reuse that row on retry.
      try {
        final active = await widget.repo.queueFor(
          department: appointment.department,
          activeOnly: true,
        );
        if (!active.any((q) => q.patientId == appointment.patientId)) {
          final row = await widget.repo.checkInToQueue(
            patientId: appointment.patientId,
            department: appointment.department,
            queueType: appointment.appointmentType == 'emergency'
                ? 'emergency'
                : 'outpatient',
            notes: 'Checked in from appointment ${appointment.id}',
          );
          queueEntryId = row.id;
        }
      } catch (error) {
        // Do not mark the appointment as attended when creating its waitlist
        // row failed: the receptionist needs to see and resolve the conflict.
        widget.onToast('Not checked in: $error');
        return;
      }
    }
    await _run(
      reason,
      'appointment_$to',
      () async {
        await widget.repo.setAppointmentStatus(appointment.id, to);
      },
      patientId: appointment.patientId,
      context: {
        'appointment_id': appointment.id,
        'queue_entry_id': ?queueEntryId,
      },
    );
  }

  Future<void> _callNext() async {
    if (_department == 'All') {
      widget.onToast('Choose a department before calling the next patient');
      return;
    }
    await _run(
      'Called the next waiting patient',
      'queue_called',
      () async {
        final called = await widget.repo.callNextInQueue(_department);
        if (called == null) {
          throw StateError('No patient is waiting in $_department');
        }
      },
      patientId: '',
      context: {'corridor_display': true},
    );
  }

  Future<void> _openBooking(_TriageData data) async {
    final patient = ValueNotifier<Patient?>(null);
    final department = TextEditingController(
      text: _department == 'All' ? 'Clinic' : _department,
    );
    final provider = TextEditingController();
    final reason = TextEditingController();
    var date = DateTime.now();
    var time = TimeOfDay.now();
    final duration = ValueNotifier<int>(30);
    var type = 'consultation';
    var busy = false;
    String? validation;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final when = DateTime(
            date.year,
            date.month,
            date.day,
            time.hour,
            time.minute,
          );
          return Dialog(
            backgroundColor: KlonnColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620, maxHeight: 760),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Book appointment',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'Appointments start as booked. The patient may be checked in from the appointments table.',
                        style: KlonnText.muted,
                      ),
                      const SizedBox(height: 16),
                      ValueListenableBuilder<Patient?>(
                        valueListenable: patient,
                        builder: (_, selected, _) {
                          return DropdownButtonFormField<Patient?>(
                            key: ValueKey(
                              'book-patient-${selected?.id ?? "none"}',
                            ),
                            initialValue: selected,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Patient (name or MRN)',
                              isDense: true,
                            ),
                            items: [
                              for (final p in data.patients)
                                DropdownMenuItem<Patient?>(
                                  value: p,
                                  child: Text(
                                    '${p.fullName} · ${p.mrn}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (p) =>
                                setDialogState(() => patient.value = p),
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      // Fixed 410/145 boxes overflowed the dialog by 5px when
                      // the accessibility font scale was raised. Derive the
                      // widths from the available space instead.
                      LayoutBuilder(
                        builder: (_, constraints) {
                          const gap = 12.0;
                          final clinicWidth =
                              (constraints.maxWidth - gap) * 0.72;
                          final typeWidth =
                              constraints.maxWidth - gap - clinicWidth;
                          return Wrap(
                            spacing: gap,
                            runSpacing: 12,
                            children: [
                              SizedBox(
                                width: clinicWidth,
                                child: _field(
                                  'Clinic / department',
                                  department,
                                ),
                              ),
                              SizedBox(
                                width: typeWidth,
                                child: DropdownButtonFormField<String>(
                                  initialValue: type,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Visit type',
                                    isDense: true,
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'consultation',
                                      child: Text(
                                        'Consultation',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: 'follow_up',
                                      child: Text(
                                        'Follow-up',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: 'emergency',
                                      child: Text(
                                        'Emergency',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    DropdownMenuItem(
                                      value: 'procedure',
                                      child: Text(
                                        'Procedure',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                  onChanged: (v) =>
                                      setDialogState(() => type = v ?? type),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          KButton(
                            'Choose date',
                            icon: Icons.calendar_today_outlined,
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: date,
                                firstDate: DateTime(2020),
                                lastDate: DateTime(2100),
                              );
                              if (picked != null) {
                                setDialogState(() => date = picked);
                              }
                            },
                          ),
                          Text('${_dateLabel(date)} · ${time.format(context)}'),
                          KButton(
                            'Choose time',
                            icon: Icons.schedule_outlined,
                            onTap: () async {
                              final picked = await showTimePicker(
                                context: context,
                                initialTime: time,
                              );
                              if (picked != null) {
                                setDialogState(() => time = picked);
                              }
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<int>(
                        initialValue: duration.value,
                        decoration: const InputDecoration(
                          labelText: 'Slot length',
                          isDense: true,
                        ),
                        items: [
                          for (final m in [15, 20, 30, 45, 60])
                            DropdownMenuItem(
                              value: m,
                              child: Text('$m minutes'),
                            ),
                        ],
                        onChanged: (v) => setDialogState(
                          () => duration.value = v ?? duration.value,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _field('Provider ID (optional, exact)', provider),
                      const SizedBox(height: 10),
                      _field('Reason for visit (optional)', reason),
                      if (validation != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          validation!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: KlonnColors.red,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        alignment: WrapAlignment.end,
                        children: [
                          KButton(
                            'Cancel',
                            onTap: () {
                              if (!busy) Navigator.of(context).pop();
                            },
                          ),
                          KButton(
                            'Book',
                            kind: KButtonKind.primary,
                            onTap: busy
                                ? null
                                : () async {
                                    if (patient.value == null) {
                                      setDialogState(
                                        () => validation =
                                            'Choose the patient before booking',
                                      );
                                      return;
                                    }
                                    if (department.text.trim().isEmpty) {
                                      setDialogState(
                                        () => validation =
                                            'Enter the clinic or department',
                                      );
                                      return;
                                    }
                                    setDialogState(() {
                                      busy = true;
                                      validation = null;
                                    });
                                    try {
                                      final booked = await widget.repo
                                          .createAppointment(
                                            patientId: patient.value!.id,
                                            department: department.text.trim(),
                                            scheduledAt: when.toIso8601String(),
                                            appointmentType: type,
                                            durationMinutes: duration.value,
                                            providerId:
                                                provider.text.trim().isEmpty
                                                ? null
                                                : provider.text.trim(),
                                            reason: reason.text,
                                          );
                                      await widget.repo.logClinicalAction(
                                        actor: widget.actorId,
                                        action: 'appointment_booked',
                                        patientId: booked.patientId,
                                        reason: 'Appointment booked',
                                        context: {
                                          'appointment_id': booked.id,
                                          'department': booked.department,
                                        },
                                      );
                                      if (!mounted || !dialogContext.mounted) {
                                        return;
                                      }
                                      final bookedMessage =
                                          'Appointment booked for ${_dateLabel(when)} at ${time.format(dialogContext)}';
                                      Navigator.of(dialogContext).pop();
                                      widget.onToast(bookedMessage);
                                      _reload();
                                    } catch (error) {
                                      setDialogState(() {
                                        busy = false;
                                        validation = '$error';
                                      });
                                    }
                                  },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    patient.dispose();
    duration.dispose();
    department.dispose();
    provider.dispose();
    reason.dispose();
  }

  Future<void> _openCheckIn(_TriageData data) async {
    Patient? selected;
    final department = TextEditingController(
      text: _department == 'All' ? 'Clinic' : _department,
    );
    final notes = TextEditingController();
    var priority = 'routine';
    var busy = false;
    String? validation;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => Dialog(
          backgroundColor: KlonnColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Check in a walk-in visit',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    const Text(
                      'This creates a waiting entry only. Call, start and complete are separate steps.',
                      style: KlonnText.muted,
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<Patient?>(
                      key: const ValueKey('walkin-patient'),
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Patient (name or MRN)',
                        isDense: true,
                      ),
                      items: [
                        for (final p in data.patients)
                          DropdownMenuItem<Patient?>(
                            value: p,
                            child: Text(
                              '${p.fullName} · ${p.mrn}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (p) => setDialogState(() => selected = p),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        SizedBox(
                          width: 300,
                          child: _field('Clinic / department', department),
                        ),
                        SizedBox(
                          width: 210,
                          child: DropdownButtonFormField<String>(
                            initialValue: priority,
                            decoration: const InputDecoration(
                              labelText: 'Priority',
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'routine',
                                child: Text('Routine'),
                              ),
                              DropdownMenuItem(
                                value: 'urgent',
                                child: Text('Urgent'),
                              ),
                            ],
                            onChanged: (v) =>
                                setDialogState(() => priority = v ?? priority),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _field('Arrival note (optional)', notes),
                    if (priority == 'urgent') ...[
                      const SizedBox(height: 9),
                      const Text(
                        'Urgent changes the call order, not the clinical triage score.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: KlonnColors.gold,
                        ),
                      ),
                    ],
                    if (validation != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        validation!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: KlonnColors.red,
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 10,
                      alignment: WrapAlignment.end,
                      children: [
                        KButton(
                          'Cancel',
                          onTap: () {
                            if (!busy) Navigator.of(context).pop();
                          },
                        ),
                        KButton(
                          'Check in',
                          kind: KButtonKind.primary,
                          onTap: busy
                              ? null
                              : () async {
                                  if (selected == null ||
                                      department.text.trim().isEmpty) {
                                    setDialogState(
                                      () => validation =
                                          'Choose a patient and enter the department',
                                    );
                                    return;
                                  }
                                  setDialogState(() {
                                    busy = true;
                                    validation = null;
                                  });
                                  try {
                                    final row = await widget.repo
                                        .checkInToQueue(
                                          patientId: selected!.id,
                                          department: department.text.trim(),
                                          queueType: 'walk_in',
                                          priority: priority,
                                          notes: notes.text,
                                        );
                                    await widget.repo.logClinicalAction(
                                      actor: widget.actorId,
                                      action: 'queue_checked_in',
                                      patientId: selected!.id,
                                      reason: 'Walk-in checked in',
                                      context: {
                                        'queue_entry_id': row.id,
                                        'priority': priority,
                                      },
                                    );
                                    final rowDepartment = row.department;
                                    final checkedInMessage =
                                        'Checked in to $rowDepartment';
                                    if (!mounted || !dialogContext.mounted) {
                                      return;
                                    }
                                    Navigator.of(dialogContext).pop();
                                    widget.onToast(checkedInMessage);
                                    _reload();
                                  } catch (error) {
                                    setDialogState(() {
                                      busy = false;
                                      validation = '$error';
                                    });
                                  }
                                },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    department.dispose();
    notes.dispose();
  }

  Widget _field(String label, TextEditingController controller) => TextField(
    controller: controller,
    decoration: InputDecoration(labelText: label, isDense: true),
  );

  String _dateLabel(DateTime date) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${date.year}-${two(date.month)}-${two(date.day)}';
  }

  String _clock(String iso) {
    final at = DateTime.tryParse(iso);
    if (at == null) return '—';
    String two(int n) => n.toString().padLeft(2, '0');
    final sameDay =
        DateTime.now().year == at.year &&
        DateTime.now().month == at.month &&
        DateTime.now().day == at.day;
    return '${sameDay ? '' : '${two(at.month)}-${two(at.day)} '}${two(at.hour)}:${two(at.minute)}';
  }

  String _durationLabel(Duration duration) {
    final minutes = duration.inMinutes;
    if (minutes < 60) return '${minutes}m';
    return '${minutes ~/ 60}h ${minutes % 60}m';
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_TriageData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final data = snap.data;
        if (snap.hasError || data == null) {
          return KEmptyState(
            icon: Icons.event_busy_outlined,
            title: 'Unable to open triage and appointments',
            message: '${snap.error ?? 'The local worklist was unavailable'}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final queue = _allVisible
            ? data.activeQueue
            : data.activeQueue
                  .where((e) => _departmentOf(e) == _department)
                  .toList();
        final appointments = data.appointments;
        final departments = {
          'All',
          ...data.activeQueue.map(_departmentOf),
          ...appointments.map(_departmentOfAppointment),
        }.toList()..sort();
        final waiting = queue.where((e) => e.status == 'waiting').toList();
        final inRoom = queue
            .where((e) => e.status == 'called' || e.status == 'in_progress')
            .length;
        final urgent = waiting.where((e) => e.priority == 'urgent').length;
        final longest = waiting.fold<Duration>(
          Duration.zero,
          (max, e) => e.currentWait > max ? e.currentWait : max,
        );
        final closed = data.queue
            .where((e) => e.status == 'completed' || e.status == 'cancelled')
            .toList();
        final closedWait = closed.isEmpty
            ? Duration.zero
            : Duration(
                microseconds:
                    closed.fold<int>(
                      0,
                      (sum, e) => sum + e.currentWait.inMicroseconds,
                    ) ~/
                    closed.length,
              );
        final today = DateTime.now();
        final liveToday = appointments
            .where(
              (a) =>
                  a.scheduled != null &&
                  a.scheduled!.year == today.year &&
                  a.scheduled!.month == today.month &&
                  a.scheduled!.day == today.day &&
                  (a.status == 'booked' || a.status == 'checked_in'),
            )
            .length;
        final visibleAppointments = _allVisible
            ? appointments
            : appointments
                  .where((a) => _departmentOfAppointment(a) == _department)
                  .toList();
        final containsSensitivePatient = _allVisible
            ? data.patients.any((p) => p.sensitivity != 'normal')
            : queue.any((q) => q.sensitivity != 'normal') ||
                  visibleAppointments.any(
                    (a) =>
                        a.sensitivity != 'normal' &&
                        (a.status == 'booked' || a.status == 'checked_in'),
                  );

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
                      Text('Triage & Queue', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text(
                        'Clinic worklist & appointments · local time · ${widget.actorName}',
                        style: KlonnText.subtitle,
                      ),
                    ],
                  ),
                ),
                KButton(
                  'Book appointment',
                  icon: Icons.event_available_outlined,
                  onTap: () => _openBooking(data),
                ),
                const SizedBox(width: 8),
                KButton(
                  'Check in walk-in',
                  icon: Icons.person_add_alt_outlined,
                  kind: KButtonKind.primary,
                  onTap: () => _openCheckIn(data),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Clinic scope', style: KlonnText.muted),
                ChoiceChip(
                  label: const Text('All'),
                  selected: _allVisible,
                  onSelected: (_) => setState(() => _department = 'All'),
                ),
                for (final department in departments.where((d) => d != 'All'))
                  ChoiceChip(
                    label: Text(department),
                    selected: _department == department,
                    onSelected: (_) => setState(() => _department = department),
                  ),
              ],
            ),
            if (containsSensitivePatient) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: KlonnColors.goldSoft,
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: const Color(0xFFECD8A6)),
                ),
                child: Text(
                  widget.allowSensitiveDetails
                      ? 'This worklist includes patients with a sensitive record flag. Open the chart only for care purposes; access is logged.'
                      : 'This worklist includes sensitive patients. Their chart access remains restricted by policy.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF6D5212),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            KStatStrip(
              stats: [
                KStat(
                  label: 'Waiting',
                  value: '${waiting.length}',
                  detail: '$urgent urgent',
                  valueColor: urgent == 0 ? null : KlonnColors.red,
                  icon: Icons.hourglass_top_outlined,
                ),
                KStat(
                  label: 'Called / in room',
                  value: '$inRoom',
                  detail: 'Contact underway',
                  icon: Icons.record_voice_over_outlined,
                ),
                KStat(
                  label: 'Longest current wait',
                  value: _durationLabel(longest),
                  detail: 'Arrival to clinician start or now',
                  icon: Icons.timelapse_outlined,
                ),
                KStat(
                  label: 'Today / upcoming',
                  value: '$liveToday',
                  detail: 'Active booked or checked in',
                  icon: Icons.event_note_outlined,
                ),
                KStat(
                  label: 'Avg completed wait',
                  value: closed.isEmpty ? '—' : _durationLabel(closedWait),
                  detail: '${closed.length} closed visit(s)',
                  icon: Icons.task_alt_outlined,
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TabBar(
                    controller: _tabs,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    labelColor: KlonnColors.ink2,
                    unselectedLabelColor: KlonnColors.ink3,
                    indicatorColor: KlonnColors.teal,
                    tabs: [
                      Tab(text: 'Waiting room (${queue.length})'),
                      Tab(text: 'Appointments (${visibleAppointments.length})'),
                    ],
                  ),
                ),
                if (_tabs.index == 0)
                  KButton(
                    'Call next',
                    icon: Icons.campaign_outlined,
                    kind: KButtonKind.primary,
                    onTap: _busy || _allVisible ? null : _callNext,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            AnimatedBuilder(
              animation: _tabs,
              builder: (context, _) => _tabs.index == 0
                  ? _queueTable(queue)
                  : _appointmentsTable(visibleAppointments),
            ),
          ],
        );
      },
    );
  }

  Widget _queueTable(List<QueueView> queue) {
    return KDataTable<QueueView>(
      key: const ValueKey<String>('triage-queue-table'),
      rows: queue,
      searchHint: 'Search patient, MRN, clinic or status…',
      onRowTap: (row) => widget.onOpenChart(row.patientId),
      emptyTitle: 'No active patients',
      emptyMessage:
          'Check in a walk-in or check in an appointment from the Appointments tab.',
      columns: [
        KColumn<QueueView>(
          label: 'Patient',
          width: 1.55,
          value: (q) => '${q.patientName} ${q.mrn}',
          cell: (q) => Text(
            '${q.patientName} · ${q.mrn}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
        KColumn<QueueView>(
          label: 'Clinic',
          width: 1.0,
          value: (q) => q.department,
          filterKey: 'clinic',
          filterOptionsLabel: 'Clinic',
          cell: (q) => Text(q.department, overflow: TextOverflow.ellipsis),
        ),
        KColumn<QueueView>(
          label: 'Priority',
          width: 0.8,
          value: (q) => q.priority,
          filterKey: 'priority',
          filterOptionsLabel: 'Priority',
          cell: (q) => KStatus(
            q.priority,
            tone: q.priority == 'urgent' ? KTone.critical : KTone.neutral,
          ),
        ),
        KColumn<QueueView>(
          label: 'Arrived',
          width: 0.8,
          numeric: true,
          value: (q) => q.checkedInAt,
          cell: (q) => Text(_clock(q.checkedInAt)),
        ),
        KColumn<QueueView>(
          label: 'Waited',
          width: 0.8,
          value: (q) => '${q.currentWait.inMinutes}',
          cell: (q) => Text(_durationLabel(q.currentWait)),
        ),
        KColumn<QueueView>(
          label: 'Status',
          width: 0.95,
          value: (q) => q.status,
          filterKey: 'queue-status',
          filterOptionsLabel: 'Status',
          cell: (q) => KStatus(
            q.status.replaceAll('_', ' '),
            tone: q.status == 'called'
                ? KTone.info
                : q.status == 'in_progress'
                ? KTone.brand
                : KTone.warning,
          ),
        ),
      ],
      trailingActions: (q) => _queueActions(q),
      trailingWidth: 250,
    );
  }

  Widget _queueActions(QueueView q) {
    final targets =
        AppRepository.queueTransitions[q.status] ?? const <String>[];
    final primary = switch (q.status) {
      'waiting' when targets.contains('called') => ('Call', 'called'),
      'called' when targets.contains('in_progress') => ('Start', 'in_progress'),
      'in_progress' when targets.contains('completed') => (
        'Complete',
        'completed',
      ),
      _ => null,
    };
    final buttons = <Widget>[];
    if (primary != null) {
      final (label, to) = primary;
      buttons.add(
        KButton(
          label,
          kind: KButtonKind.primary,
          onTap: _busy
              ? null
              : () => _advanceQueue(
                  q,
                  to,
                  'Queue updated · ${label.toLowerCase()}',
                ),
        ),
      );
    }
    if (targets.contains('cancelled')) {
      buttons.add(
        Padding(
          padding: const EdgeInsets.only(left: 5),
          child: KButton(
            'Cancel',
            kind: KButtonKind.standard,
            onTap: _busy
                ? null
                : () => _advanceQueue(q, 'cancelled', 'Queue visit cancelled'),
          ),
        ),
      );
    }
    if (buttons.isEmpty) return const SizedBox.shrink();
    return Row(mainAxisSize: MainAxisSize.min, children: buttons);
  }

  Future<void> _advanceQueue(QueueView q, String to, String message) async {
    if (to == 'cancelled') {
      final yes = await showDialog<bool>(
        context: context,
        builder: (builderContext) => AlertDialog(
          title: const Text('Cancel this queue visit?'),
          content: Text(
            'This marks ${q.patientName} as cancelled. The waitlist history is kept; a new check-in is needed for another visit.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(builderContext).pop(false),
              child: const Text('Keep waiting'),
            ),
            TextButton(
              onPressed: () => Navigator.of(builderContext).pop(true),
              child: const Text('Cancel visit'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    await _run(
      message,
      'queue_${to == 'in_progress' ? 'started' : to}',
      () => widget.repo.setQueueStatus(q.id, to),
      patientId: q.patientId,
      context: {'queue_entry_id': q.id, 'from': q.status, 'to': to},
    );
  }

  Widget _appointmentsTable(List<AppointmentView> appointments) {
    return KDataTable<AppointmentView>(
      key: const ValueKey<String>('triage-appointments-table'),
      rows: appointments,
      searchHint: 'Search patient, clinic, time or status…',
      onRowTap: (row) => widget.onOpenChart(row.patientId),
      emptyTitle: 'No appointments',
      emptyMessage: 'Book an appointment and it will appear here.',
      columns: [
        KColumn<AppointmentView>(
          label: 'When',
          width: 0.9,
          numeric: true,
          value: (a) => a.scheduledAt,
          cell: (a) => Text(
            '${_clock(a.scheduledAt)}\n${a.durationMinutes}m',
            style: const TextStyle(fontSize: 12),
          ),
        ),
        KColumn<AppointmentView>(
          label: 'Patient',
          width: 1.4,
          value: (a) => '${a.patientName} ${a.mrn}',
          cell: (a) => Text(
            '${a.patientName} · ${a.mrn}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
        KColumn<AppointmentView>(
          label: 'Clinic',
          width: 1.0,
          value: (a) => a.department,
          filterKey: 'clinic',
          filterOptionsLabel: 'Clinic',
          cell: (a) => Text(a.department, overflow: TextOverflow.ellipsis),
        ),
        KColumn<AppointmentView>(
          label: 'Type',
          width: 0.9,
          value: (a) => a.appointmentType,
          cell: (a) => Text(
            a.providerName == null
                ? a.appointmentType
                : '${a.appointmentType} · ${a.providerName}',
            overflow: TextOverflow.ellipsis,
          ),
        ),
        KColumn<AppointmentView>(
          label: 'Status',
          width: 0.95,
          value: (a) => a.status,
          filterKey: 'appointment-status',
          filterOptionsLabel: 'Status',
          cell: (a) => KStatus(
            a.status.replaceAll('_', ' '),
            tone: a.status == 'booked'
                ? KTone.info
                : a.status == 'checked_in'
                ? KTone.brand
                : a.status == 'completed'
                ? KTone.positive
                : KTone.neutral,
          ),
        ),
      ],
      trailingActions: (a) => _appointmentActions(a),
      trailingWidth: 190,
    );
  }

  Widget _appointmentActions(AppointmentView a) {
    final targets =
        AppRepository.appointmentTransitions[a.status] ?? const <String>[];
    final to = a.status == 'checked_in' ? 'completed' : 'checked_in';
    if (targets.contains('cancelled') && a.status == 'booked') {
      // Booked visits offer a second, explicit terminal outcome. The action
      // uses full names so it is unambiguous in the narrow trailing column.
      return Padding(
        padding: const EdgeInsets.only(left: 4, right: 4),
        child: Align(
          alignment: Alignment.centerLeft,
          child: PopupMenuButton<String>(
            tooltip: 'Appointment actions',
            enabled: !_busy,
            onSelected: (value) => _confirmAppointment(a, value),
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'checked_in', child: Text('Check in')),
              const PopupMenuItem(value: 'cancelled', child: Text('Cancel')),
              if (targets.contains('no_show'))
                const PopupMenuItem(
                  value: 'no_show',
                  child: Text('Record no show'),
                ),
            ],
            child: const Icon(
              Icons.more_horiz,
              size: 20,
              color: KlonnColors.ink2,
            ),
          ),
        ),
      );
    }
    if (!targets.contains(to)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: KButton(
        a.status == 'checked_in' ? 'Complete' : 'Check in',
        kind: KButtonKind.primary,
        onTap: _busy ? null : () => _confirmAppointment(a, to),
      ),
    );
  }

  Future<void> _confirmAppointment(AppointmentView a, String to) async {
    if (to == 'cancelled' || to == 'no_show') {
      final yes = await showDialog<bool>(
        context: context,
        builder: (builderContext) => AlertDialog(
          title: Text(
            to == 'no_show' ? 'Record as no show?' : 'Cancel this appointment?',
          ),
          content: const Text(
            'The booking stays in history. This outcome cannot be changed later; rebook a new slot if needed.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(builderContext).pop(false),
              child: const Text('Go back'),
            ),
            TextButton(
              onPressed: () => Navigator.of(builderContext).pop(true),
              child: Text(
                to == 'no_show' ? 'Record no show' : 'Cancel appointment',
              ),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    await _setAppointment(a, to);
  }
}

class _TriageData {
  final List<Patient> patients;
  final List<QueueView> queue;
  final List<AppointmentView> appointments;

  const _TriageData(this.patients, this.queue, this.appointments);

  List<QueueView> get activeQueue => queue
      .where(
        (q) =>
            q.status == 'waiting' ||
            q.status == 'called' ||
            q.status == 'in_progress',
      )
      .toList();

  static Future<_TriageData> load(AppRepository repo) async {
    final patients = await repo.patients();
    final queue = await repo.queueViews();
    final appointments = await repo.appointmentViews();
    return _TriageData(patients, queue, appointments);
  }
}

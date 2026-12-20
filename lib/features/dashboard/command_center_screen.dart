import 'package:flutter/material.dart';

import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';
import '../../state/app_state.dart';
import 'dashboard_data.dart';

/// Command Center — the landing page for every role.
///
/// It is intentionally an operational console, not a wall of decorative cards.
/// Every number and row comes from the local database or the live engine.
class CommandCenterScreen extends StatefulWidget {
  final AppState app;
  final AppRepository repo;
  final void Function(String msg) onToast;
  final VoidCallback onOpenPatients;
  final VoidCallback onOpenChart;
  final VoidCallback onOpenConflicts;
  final VoidCallback onOpenOrders;
  final VoidCallback onOpenResults;
  final VoidCallback onOpenBilling;

  const CommandCenterScreen({
    super.key,
    required this.app,
    required this.repo,
    required this.onToast,
    required this.onOpenPatients,
    required this.onOpenChart,
    required this.onOpenConflicts,
    required this.onOpenOrders,
    required this.onOpenResults,
    required this.onOpenBilling,
  });

  @override
  State<CommandCenterScreen> createState() => _CommandCenterScreenState();
}

class _CommandCenterScreenState extends State<CommandCenterScreen> {
  late Future<DashboardData> _future;

  @override
  void initState() {
    super.initState();
    _future = DashboardData.load(widget.repo);
  }

  void _reload() {
    setState(() {
      _future = DashboardData.load(widget.repo);
    });
  }

  @override
  Widget build(BuildContext context) {
    final roleId = widget.app.roleId;
    return FutureBuilder<DashboardData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError || snap.data == null) {
          return KEmptyState(
            icon: Icons.monitor_heart_outlined,
            title: 'Unable to load the command center',
            message: '${snap.error ?? 'Unknown error'}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final d = snap.data!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _head(roleId, d),
            const SizedBox(height: 18),
            _stats(roleId, d),
            const SizedBox(height: 18),
            _roleSection(roleId, d),
          ],
        );
      },
    );
  }

  Widget _head(String roleId, DashboardData d) {
    final hour = DateTime.now().hour;
    final greet = hour < 12 ? 'Good morning' : hour < 17 ? 'Good afternoon' : 'Good evening';
    final last = widget.app.role.name.split(' ').last;
    final now = DateTime.now();
    final date = '${_weekday(now.weekday)}, ${now.day} ${_month(now.month)} ${now.year}';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$greet, $last', style: KlonnText.title),
              const SizedBox(height: 3),
              Text(
                '$date · ${widget.app.role.role} · ${d.totalPatients} patients on this node',
                style: KlonnText.subtitle,
              ),
            ],
          ),
        ),
        KButton('Refresh', icon: Icons.refresh, onTap: _reload),
      ],
    );
  }

  Widget _stats(String roleId, DashboardData d) {
    final stats = <KStat>[];
    switch (roleId) {
      case 'physician':
        stats.addAll([
          KStat(label: 'Active patients', value: '${d.activeEncounters}',
              detail: '${d.totalPatients} registered', icon: Icons.people_outline),
          KStat(label: 'Critical results', value: '${d.criticalResults}',
              detail: 'Need acknowledgement', valueColor: KlonnColors.red,
              icon: Icons.warning_amber_outlined),
          KStat(label: 'Pending orders', value: '${d.pendingOrders}',
              detail: 'Awaiting action', icon: Icons.edit_note_outlined),
          KStat(label: 'Stale vitals', value: '${d.staleVitals.length}',
              detail: 'No reading in 24h', valueColor: KlonnColors.gold,
              icon: Icons.monitor_heart_outlined),
          KStat(label: 'Open conflicts', value: '${d.openConflicts}',
              detail: 'Held for review', icon: Icons.balance_outlined),
        ]);
        break;
      case 'nurse':
        stats.addAll([
          KStat(label: 'Beds occupied', value: '${d.activeEncounters}',
              detail: '${d.encounterViews.length} live encounters',
              icon: Icons.king_bed_outlined),
          KStat(label: 'Meds due', value: '${d.pendingOrders}',
              detail: 'Order worklist', valueColor: KlonnColors.gold,
              icon: Icons.medication_outlined),
          KStat(label: 'Queue active', value: '${d.activeQueue.length}',
              detail: 'Waiting / called / in progress',
              icon: Icons.groups_outlined),
          KStat(label: 'Critical results', value: '${d.criticalResults}',
              detail: 'Unacknowledged', valueColor: KlonnColors.red,
              icon: Icons.warning_amber_outlined),
          KStat(label: 'Unsigned notes', value: '${d.clinical['draft_notes'] ?? 0}',
              detail: 'Need sign-off', icon: Icons.edit_note_outlined),
        ]);
        break;
      case 'biller':
        stats.addAll([
          KStat(label: 'Open claims', value: '${d.totalClaims}',
              detail: 'This period', icon: Icons.receipt_long_outlined),
          KStat(label: 'Claims value', value: 'GH₵ ${d.claimsValue.toStringAsFixed(0)}',
              detail: 'All schemes', icon: Icons.account_balance_wallet_outlined),
          KStat(label: 'Unbilled charges', value: '${d.unbilledCharges}',
              detail: 'Not yet grouped', valueColor: KlonnColors.gold,
              icon: Icons.playlist_add_check_outlined),
          KStat(label: 'Submitted', value: '${d.claimsByStatus['submitted'] ?? 0}',
              detail: 'Awaiting payment', valueColor: KlonnColors.green,
              icon: Icons.send_outlined),
          KStat(label: 'Pending', value: '${d.claimsByStatus['pending'] ?? 0}',
              detail: 'Needs review', icon: Icons.pending_actions_outlined),
        ]);
        break;
      case 'director':
        stats.addAll([
          KStat(label: 'Patients', value: '${d.totalPatients}',
              detail: 'Registered', icon: Icons.people_outline),
          KStat(label: 'Occupancy', value: '${d.activeEncounters}',
              detail: 'Active encounters', icon: Icons.king_bed_outlined),
          KStat(label: 'Critical results', value: '${d.criticalResults}',
              detail: 'Safety signal', valueColor: KlonnColors.red,
              icon: Icons.warning_amber_outlined),
          KStat(label: 'Doc gaps', value: '${d.documentationGaps.length}',
              detail: 'No note in 24h', valueColor: KlonnColors.gold,
              icon: Icons.description_outlined),
          KStat(label: 'Revenue', value: 'GH₵ ${d.claimsValue.toStringAsFixed(0)}',
              detail: 'Claims total', icon: Icons.account_balance_wallet_outlined),
        ]);
        break;
      case 'lab':
        stats.addAll([
          KStat(label: 'Results filed', value: '${d.resultsByFlag.values.fold(0, (a, b) => a + b)}',
              detail: 'All time', icon: Icons.science_outlined),
          KStat(label: 'Critical', value: '${d.criticalResults}',
              detail: 'Immediate callback', valueColor: KlonnColors.red,
              icon: Icons.warning_amber_outlined),
          KStat(label: 'High', value: '${d.resultsByFlag['high'] ?? 0}',
              detail: 'Flagged', valueColor: KlonnColors.gold,
              icon: Icons.arrow_upward),
          KStat(label: 'Pending orders', value: '${d.pendingOrders}',
              detail: 'Worklist', icon: Icons.edit_note_outlined),
          KStat(label: 'Conflicts', value: '${d.openConflicts}',
              detail: 'Never auto-resolved', icon: Icons.balance_outlined),
        ]);
        break;
      default:
        stats.addAll([
          KStat(label: 'Patients', value: '${d.totalPatients}', icon: Icons.people_outline),
          KStat(label: 'Encounters', value: '${d.activeEncounters}', icon: Icons.king_bed_outlined),
        ]);
    }
    return KStatStrip(stats: stats);
  }

  Widget _roleSection(String roleId, DashboardData d) {
    return switch (roleId) {
      'biller' => _billerView(d),
      'lab' => _labView(d),
      'director' => _directorView(d),
      _ => _clinicalView(d),
    };
  }

  // ------------------------------------------------------------- clinical view

  Widget _clinicalView(DashboardData d) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 1000;
          final attention = _attentionPanel(d);
          const spacer = SizedBox(height: 16);
          final queue = _queuePanel(d);
          if (wide) {
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: attention), spacer, Expanded(child: queue),
            ]);
          }
          return Column(children: [attention, spacer, queue]);
        }),
        const SizedBox(height: 16),
        _encounterTable(d),
        const SizedBox(height: 16),
        _followUpPanel(d),
      ],
    );
  }

  Widget _attentionPanel(DashboardData d) {
    final signals = <Widget>[];
    if (d.criticalResults > 0) {
      signals.add(_signal(
        icon: Icons.warning_amber_rounded,
        iconColor: KlonnColors.red,
        title: '${d.criticalResults} critical result(s) need acknowledgement',
        detail: 'Callback is required before the result is considered reviewed.',
        status: 'Immediate',
        tone: KTone.critical,
        onTap: widget.onOpenResults,
      ));
    }
    if (d.staleVitals.isNotEmpty) {
      signals.add(_signal(
        icon: Icons.monitor_heart_outlined,
        iconColor: KlonnColors.gold,
        title: '${d.staleVitals.length} active patient(s) without recent vitals',
        detail: 'Last observation is older than 24 hours or missing.',
        status: 'Review',
        tone: KTone.warning,
        onTap: widget.onOpenPatients,
      ));
    }
    if ((d.clinical['draft_notes'] ?? 0) > 0) {
      signals.add(_signal(
        icon: Icons.edit_note_outlined,
        iconColor: KlonnColors.ink3,
        title: '${d.clinical['draft_notes']} unsigned clinical note(s)',
        detail: 'Drafts are visible, but only signed notes are accountable.',
        status: 'Sign',
        tone: KTone.info,
        onTap: widget.onOpenChart,
      ));
    }
    if (d.openConflicts > 0) {
      signals.add(_signal(
        icon: Icons.balance_outlined,
        iconColor: KlonnColors.gold,
        title: '${d.openConflicts} conflict(s) held for human review',
        detail: 'The arbiter only advises. A named reviewer must decide.',
        status: 'Open',
        tone: KTone.warning,
        onTap: widget.onOpenConflicts,
      ));
    }
    if (d.duplicateCandidates.isNotEmpty) {
      signals.add(_signal(
        icon: Icons.person_search_outlined,
        iconColor: KlonnColors.gold,
        title: '${d.duplicateCandidates.length} possible duplicate registration(s)',
        detail: 'Matched on phone, or name and date of birth. No automatic merge.',
        status: 'Check',
        tone: KTone.warning,
        onTap: widget.onOpenPatients,
      ));
    }
    if (signals.isEmpty) {
      return const KPanel(
        title: 'Attention required',
        caption: 'Live safety and documentation signals',
        child: KEmptyState(
          icon: Icons.check_circle_outline,
          title: 'No active safety signals',
          message: 'Critical results, stale vitals, unsigned notes and conflicts are clear.',
        ),
      );
    }
    return KPanel(
      title: 'Attention required',
      caption: 'Live safety and documentation signals',
      child: Column(children: signals),
    );
  }

  Widget _queuePanel(DashboardData d) {
    final rows = d.activeQueue.take(6).toList();
    return KPanel(
      title: 'Queue now',
      caption: '${d.activeQueue.length} active · ${d.upcomingAppointments.length} upcoming appointments',
      action: KButton('Patients', onTap: widget.onOpenPatients),
      child: rows.isEmpty
          ? const KEmptyState(
              icon: Icons.event_available_outlined,
              title: 'No active queue',
              message: 'Checked-in patients will appear here in priority order.',
            )
          : Column(
              children: [
                for (final q in rows)
                  _signal(
                    icon: Icons.view_list_outlined,
                    iconColor: q.priority == 'urgent' ? KlonnColors.red : KlonnColors.ink3,
                    title: '${q.department} · position ${q.position}',
                    detail: '${q.queueType} · checked in ${_when(q.checkedInAt)}',
                    status: q.status.replaceAll('_', ' '),
                    tone: q.priority == 'urgent' ? KTone.critical : KTone.info,
                    onTap: widget.onOpenPatients,
                  ),
              ],
            ),
    );
  }

  Widget _encounterTable(DashboardData d) {
    return KPanel(
      title: 'Active encounters',
      caption: '${d.encounterViews.length} patients currently on the ward or in clinic',
      padding: const EdgeInsets.all(0),
      action: KButton('Chart', onTap: widget.onOpenChart),
      child: KDataTable<EncounterView>(
        rows: d.encounterViews,
        initialRowsPerPage: 6,
        searchHint: 'Search active encounters…',
        emptyTitle: 'No active encounters',
        emptyMessage: 'Admissions and clinic encounters appear here while open.',
        columns: [
          KColumn<EncounterView>(
            label: 'Patient', width: 1.4,
            value: (e) => e.patientName,
            cell: (e) => Row(children: [
              KAvatar(_initials(e.patientName), size: 27),
              const SizedBox(width: 8),
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(e.patientName,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  Text(e.mrn, style: KlonnText.muted),
                ],
              )),
            ]),
          ),
          KColumn<EncounterView>(
            label: 'Location', width: 1.0,
            value: (e) => '${e.ward ?? ''} ${e.bed ?? ''}',
            filterKey: 'ward', filterOptionsLabel: 'Ward',
            cell: (e) => Text('${e.ward ?? '—'} · ${e.bed ?? '—'}'),
          ),
          KColumn<EncounterView>(
            label: 'Type', width: 1.0,
            value: (e) => e.type,
            filterKey: 'type', filterOptionsLabel: 'Type',
            cell: (e) => Text(e.type),
          ),
          KColumn<EncounterView>(
            label: 'Admitted', width: 1.0,
            value: (e) => e.admittedAt,
            cell: (e) => Text(_when(e.admittedAt), style: KlonnText.muted),
          ),
          KColumn<EncounterView>(
            label: 'Status', width: 0.8,
            value: (e) => e.status,
            cell: (e) => KStatus(e.status, tone: KTone.positive),
          ),
        ],
      ),
    );
  }

  Widget _followUpPanel(DashboardData d) {
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 900;
      final gaps = KPanel(
        title: 'Documentation gaps',
        caption: 'Active patients with no note in the last 24 hours',
        child: d.documentationGaps.isEmpty
            ? const Text('Charts are up to date.', style: KlonnText.muted)
            : Column(
                children: [
                  for (final p in d.documentationGaps.take(5))
                    _signal(
                      icon: Icons.description_outlined,
                      iconColor: KlonnColors.ink3,
                      title: p.fullName,
                      detail: '${p.mrn} · ${p.age}y · ${p.sex}',
                      status: 'Open chart',
                      tone: KTone.info,
                      onTap: widget.onOpenChart,
                    ),
                ],
              ),
      );
      const spacer = SizedBox(height: 16);
      final appts = KPanel(
        title: 'Upcoming appointments',
        caption: 'Booked or checked in on this node',
        child: d.upcomingAppointments.isEmpty
            ? const Text('No upcoming appointments.', style: KlonnText.muted)
            : Column(
                children: [
                  for (final a in d.upcomingAppointments.take(5))
                    _signal(
                      icon: Icons.calendar_today_outlined,
                      iconColor: KlonnColors.blue,
                      title: '${a.appointmentType} · ${a.department}',
                      detail: '${_when(a.scheduledAt)} · ${a.patientId}',
                      status: a.status.replaceAll('_', ' '),
                      tone: a.status == 'checked_in' ? KTone.positive : KTone.info,
                      onTap: widget.onOpenPatients,
                    ),
                ],
              ),
      );
      if (wide) {
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: gaps), spacer, Expanded(child: appts),
        ]);
      }
      return Column(children: [gaps, spacer, appts]);
    });
  }

  // ------------------------------------------------------------------- biller

  Widget _billerView(DashboardData d) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KPanel(
          title: 'Claims by status',
          caption: 'Facility-scoped · ${d.totalClaims} claims · GH₵ ${d.claimsValue.toStringAsFixed(2)}',
          child: Column(
            children: [
              for (final e in d.claimsByStatus.entries) _barRow(e.key, e.value, d.totalClaims),
              const SizedBox(height: 8),
              _metricRow('Unbilled charge lines', '${d.unbilledCharges}'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        KPanel(
          title: 'Recent claims',
          caption: 'NHIA / NHIS / Cash / Private',
          padding: const EdgeInsets.all(0),
          action: KButton('Open billing', onTap: widget.onOpenBilling),
          child: KDataTable<Claim>(
            rows: d.claims,
            initialRowsPerPage: 6,
            searchHint: 'Search claim number or scheme…',
            emptyTitle: 'No claims',
            emptyMessage: 'Capture charges and group them into claims to see them here.',
            columns: [
              KColumn<Claim>(label: 'Claim', width: 1.2, value: (c) => c.claimNumber,
                  cell: (c) => Text(c.claimNumber,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
              KColumn<Claim>(label: 'Scheme', width: 1.0, value: (c) => c.scheme,
                  filterKey: 'scheme', filterOptionsLabel: 'Scheme',
                  cell: (c) => Text(c.scheme)),
              KColumn<Claim>(label: 'Amount', width: 0.9,
                  value: (c) => c.amount.toStringAsFixed(2), numeric: true,
                  cell: (c) => Text('GH₵ ${c.amount.toStringAsFixed(2)}')),
              KColumn<Claim>(label: 'Status', width: 0.9, value: (c) => c.status,
                  filterKey: 'status', filterOptionsLabel: 'Status',
                  cell: (c) => KStatus(c.status, tone: _claimTone(c.status))),
            ],
          ),
        ),
      ],
    );
  }

  KTone _claimTone(String status) => switch (status) {
        'submitted' => KTone.positive,
        'approved' || 'paid' => KTone.brand,
        'pending' || 'draft' => KTone.warning,
        'rejected' => KTone.critical,
        _ => KTone.neutral,
      };

  // ---------------------------------------------------------------------- lab

  Widget _labView(DashboardData d) {
    final total = d.resultsByFlag.values.fold(0, (a, b) => a + b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KPanel(
          title: 'Result flag distribution',
          caption: 'All filed results · immutable with retained originals',
          child: Column(children: [
            for (final e in d.resultsByFlag.entries) _barRow(e.key, e.value, total),
          ]),
        ),
        const SizedBox(height: 16),
        KPanel(
          title: 'Critical results',
          caption: 'Immediate callback · never silently acknowledged',
          padding: const EdgeInsets.all(0),
          action: KButton('Open results', onTap: widget.onOpenResults),
          child: KDataTable<LabResult>(
            rows: d.criticalList,
            initialRowsPerPage: 6,
            searchHint: 'Search test…',
            emptyTitle: 'No critical results',
            emptyMessage: 'Critical flags appear here the moment they are filed.',
            columns: [
              KColumn<LabResult>(label: 'Test', width: 1.4, value: (r) => r.testName,
                  cell: (r) => Text(r.testName,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
              KColumn<LabResult>(label: 'Value', width: 0.9,
                  value: (r) => '${r.value} ${r.unit}',
                  cell: (r) => Text('${r.value} ${r.unit}')),
              KColumn<LabResult>(label: 'Patient', width: 1.0, value: (r) => r.patientId,
                  cell: (r) => Text(r.patientId, style: KlonnText.muted)),
              KColumn<LabResult>(label: 'Filed', width: 1.0, value: (r) => r.resultedAt,
                  cell: (r) => Text(_when(r.resultedAt), style: KlonnText.muted)),
              KColumn<LabResult>(label: 'Flag', width: 0.8, value: (r) => r.flag,
                  cell: (r) => KStatus(r.flag, tone: KTone.critical)),
            ],
          ),
        ),
      ],
    );
  }

  // ----------------------------------------------------------------- director

  Widget _directorView(DashboardData d) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 1000;
          final ops = KPanel(
            title: 'Operations snapshot',
            caption: 'Live from the local database',
            child: Column(children: [
              _metricRow('Active encounters', '${d.activeEncounters}'),
              _metricRow('Registered patients', '${d.totalPatients}'),
              _metricRow('Pending orders', '${d.pendingOrders}'),
              _metricRow('Active queue', '${d.activeQueue.length}'),
              _metricRow('Signed notes', '${d.clinical['signed_notes'] ?? 0}'),
              _metricRow('Documents indexed', '${d.clinical['documents'] ?? 0}'),
              _metricRow('Claims value', 'GH₵ ${d.claimsValue.toStringAsFixed(0)}'),
            ]),
          );
          final safety = KPanel(
            title: 'Safety & compliance',
            caption: 'Items needing leadership attention',
            child: Column(children: [
              _staticRow('Critical results unacknowledged', '${d.criticalResults}',
                  d.criticalResults == 0 ? KTone.positive : KTone.critical),
              _staticRow('Conflicts held for review', '${d.openConflicts}',
                  d.openConflicts == 0 ? KTone.positive : KTone.warning),
              _staticRow('Documentation gaps', '${d.documentationGaps.length}',
                  d.documentationGaps.isEmpty ? KTone.positive : KTone.warning),
              _staticRow('Possible duplicates', '${d.duplicateCandidates.length}',
                  d.duplicateCandidates.isEmpty ? KTone.positive : KTone.warning),
              _staticRow('Entitlement', widget.app.entitlement,
                  widget.app.expired ? KTone.warning : KTone.positive),
              _staticRow('Audit log', 'append-only', KTone.info),
            ]),
          );
          if (wide) {
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: ops), const SizedBox(width: 16), Expanded(child: safety),
            ]);
          }
          return Column(children: [ops, const SizedBox(height: 16), safety]);
        }),
        const SizedBox(height: 16),
        _capacityPanel(d),
        const SizedBox(height: 16),
        _syncPanel(d),
      ],
    );
  }

  Widget _capacityPanel(DashboardData d) {
    final byWard = <String, int>{};
    for (final e in d.encounterViews) {
      final ward = e.ward ?? 'Unassigned';
      byWard[ward] = (byWard[ward] ?? 0) + 1;
    }
    return KPanel(
      title: 'Capacity by location',
      caption: '${d.encounterViews.length} active encounters',
      child: byWard.isEmpty
          ? const Text('No active encounters.', style: KlonnText.muted)
          : Column(children: [
              for (final e in byWard.entries.toList()
                ..sort((a, b) => b.value.compareTo(a.value)))
                _barRow(e.key, e.value, d.encounterViews.length),
            ]),
    );
  }

  Widget _syncPanel(DashboardData d) {
    return KPanel(
      title: 'Replication posture',
      caption: 'Local-first · cloud node is a bridge, not an authority',
      child: Wrap(
        spacing: 24,
        runSpacing: 12,
        children: [
          _metricCell('Nodes', '${d.syncSummary['nodes'] ?? 0}'),
          _metricCell('Online', '${d.syncSummary['online'] ?? 0}'),
          _metricCell('Offline', '${d.syncSummary['offline'] ?? 0}'),
          _metricCell('Quarantined', '${d.syncSummary['quarantined'] ?? 0}'),
          _metricCell('Outbox pending', '${d.syncSummary['pending'] ?? 0}'),
          _metricCell('Active users', '${d.userStats['active'] ?? 0}'),
        ],
      ),
    );
  }

  Widget _metricCell(String label, String value) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label.toUpperCase(), style: KlonnText.cap),
          const SizedBox(height: 3),
          Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        ],
      );

  // ----------------------------------------------------------------- helpers

  Widget _signal({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String detail,
    required String status,
    required KTone tone,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            Icon(icon, size: 18, color: iconColor),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis),
                  Text(detail, style: KlonnText.muted, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            const SizedBox(width: 8),
            KStatus(status, tone: tone),
          ],
        ),
      ),
    );
  }

  Widget _staticRow(String label, String value, KTone tone) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            Expanded(child: Text(label, style: KlonnText.body)),
            KStatus(value, tone: tone),
          ],
        ),
      );

  Widget _barRow(String label, int value, int total) {
    final pct = total == 0 ? 0.0 : value / total;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          SizedBox(width: 110, child: Text(label, style: KlonnText.body,
              overflow: TextOverflow.ellipsis)),
          Expanded(
            child: Container(
              height: 8,
              decoration: BoxDecoration(
                color: KlonnColors.surfaceHover,
                borderRadius: BorderRadius.circular(100),
              ),
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: pct.clamp(0.0, 1.0),
                child: Container(
                  decoration: BoxDecoration(
                    color: label == 'critical' || label == 'rejected'
                        ? KlonnColors.red
                        : KlonnColors.teal,
                    borderRadius: BorderRadius.circular(100),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(width: 30, child: Text('$value', textAlign: TextAlign.right,
              style: KlonnText.body)),
        ],
      ),
    );
  }

  Widget _metricRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            Expanded(child: Text(label, style: KlonnText.body)),
            Text(value,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          ],
        ),
      );

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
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

  String _weekday(int d) => const ['', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][d];
  String _month(int m) => const ['', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][m];
}

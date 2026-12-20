import 'package:flutter/material.dart';

import '../../conflict/conflict_arbiter.dart';
import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';

/// Conflict Review — the human queue. The registry arbiter advises, but only
/// an accountable reviewer can resolve a case, and a note is mandatory.
/// This module stays fully available when the licence has expired.
class ConflictsScreen extends StatefulWidget {
  final AppRepository repo;
  final void Function(String msg) onToast;

  const ConflictsScreen({
    super.key,
    required this.repo,
    required this.onToast,
  });

  @override
  State<ConflictsScreen> createState() => _ConflictsScreenState();
}

class _ConflictsScreenState extends State<ConflictsScreen> {
  late Future<List<ConflictCase>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = widget.repo.conflictCases();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ConflictCase>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return KEmptyState(
            icon: Icons.error_outline,
            title: 'Unable to load the review queue',
            message: '${snap.error}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final rows = snap.data ?? [];
        final open = rows.where((c) => c.status == 'open').length;
        final held = rows.where(
          (c) => c.status != 'resolved' && c.arbiterResult == ConflictArbiter.review,
        ).length;
        final suggested = rows.where(
          (c) => c.status != 'resolved' &&
              c.arbiterResult != null &&
              c.arbiterResult != ConflictArbiter.review,
        ).length;
        final resolved = rows.where((c) => c.status == 'resolved').length;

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
                      Text('Conflict Review', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text(
                        'Safety conflicts abstain to an accountable reviewer — never auto-resolved',
                        style: KlonnText.subtitle,
                      ),
                    ],
                  ),
                ),
                KButton(
                  'Dry-run all',
                  icon: Icons.play_arrow_outlined,
                  onTap: () => _dryRunAll(rows),
                ),
              ],
            ),
            const SizedBox(height: 16),
            KStatStrip(stats: [
              KStat(
                label: 'Open',
                value: '$open',
                detail: 'Awaiting triage',
                valueColor: KlonnColors.gold,
                icon: Icons.inbox_outlined,
              ),
              KStat(
                label: 'Held for human',
                value: '$held',
                detail: 'Arbiter abstained',
                valueColor: KlonnColors.red,
                icon: Icons.pan_tool_alt_outlined,
              ),
              KStat(
                label: 'Suggested',
                value: '$suggested',
                detail: 'Still needs a decision',
                valueColor: KlonnColors.blue,
                icon: Icons.rule_outlined,
              ),
              KStat(
                label: 'Resolved',
                value: '$resolved',
                detail: 'With named reviewer + note',
                valueColor: KlonnColors.green,
                icon: Icons.check_circle_outline,
              ),
            ]),
            const SizedBox(height: 14),
            _mechanismPanel(),
            const SizedBox(height: 16),
            _table(rows),
          ],
        );
      },
    );
  }

  Widget _mechanismPanel() => KPanel(
        title: 'Three mechanisms, kept separate',
        caption: 'A transport conflict, a clinical disagreement and an amendment are not the same event',
        child: LayoutBuilder(builder: (context, constraints) {
          final cells = <Widget>[
            _mechanismCell(
              'Transport conflict',
              'Two replicas wrote the same field while partitioned. Resolve at sync with version + rule — never wall-clock last-write-wins.',
            ),
            _mechanismCell(
              'Reconciliation',
              'Two sources disagree about a clinical fact. Side-by-side review with no automatic winner on safety fields.',
            ),
            _mechanismCell(
              'Amendment',
              'A finalized entry is corrected. The original stays readable and a linked, provenance-bearing record is added.',
            ),
          ];
          if (constraints.maxWidth >= 760) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < cells.length; i++) ...[
                  if (i > 0) const VerticalDivider(width: 26, color: KlonnColors.line),
                  Expanded(child: cells[i]),
                ],
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final cell in cells)
                Padding(padding: const EdgeInsets.only(bottom: 14), child: cell),
            ],
          );
        }),
      );

  Widget _mechanismCell(String title, String body) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                    color: KlonnColors.teal, shape: BoxShape.circle),
              ),
              const SizedBox(width: 7),
              Text(title.toUpperCase(), style: KlonnText.cap),
            ],
          ),
          const SizedBox(height: 7),
          Text(body, style: KlonnText.muted.copyWith(height: 1.5)),
        ],
      );

  Widget _table(List<ConflictCase> rows) {
    return KDataTable<ConflictCase>(
      rows: rows,
      searchHint: 'Search case, patient, rule…',
      onRowTap: _openDetail,
      columns: [
        KColumn<ConflictCase>(
          label: 'Case',
          width: 1.6,
          value: (c) => c.summary,
          cell: (c) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(c.summary, overflow: TextOverflow.ellipsis),
              Text(c.dataType, style: KlonnText.muted),
            ],
          ),
        ),
        KColumn<ConflictCase>(
          label: 'Patient',
          width: 1.1,
          value: (c) => c.patientName ?? c.patientId ?? '',
          cell: (c) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(c.patientName ?? 'Unknown',
                  overflow: TextOverflow.ellipsis),
              Text(c.patientId ?? '', style: KlonnText.muted),
            ],
          ),
        ),
        KColumn<ConflictCase>(
          label: 'Mechanism',
          width: 1.2,
          value: (c) => c.mechanism ?? '',
          filterKey: 'mechanism',
          filterOptionsLabel: 'Mechanism',
          cell: (c) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              KStatus(c.mechanism ?? '—', tone: KTone.info),
              Text(c.ruleId ?? '', style: KlonnText.muted),
            ],
          ),
        ),
        KColumn<ConflictCase>(
          label: 'Arbiter',
          width: 1.0,
          value: (c) => _arbiterLabel(c),
          cell: (c) => KStatus(
            _arbiterLabel(c),
            tone: _arbiterTone(c),
          ),
        ),
        KColumn<ConflictCase>(
          label: 'Reviewer',
          width: 1.0,
          value: (c) => c.assignedTo ?? c.reviewRole ?? '',
          cell: (c) => Text(
            c.assignedTo ?? c.reviewRole ?? 'unassigned',
            style: KlonnText.muted,
          ),
        ),
        KColumn<ConflictCase>(
          label: 'Status',
          width: 0.9,
          value: (c) => c.status,
          filterKey: 'status',
          filterOptionsLabel: 'Status',
          cell: (c) => KStatus(c.status, tone: _statusTone(c.status)),
        ),
        KColumn<ConflictCase>(
          label: 'Updated',
          width: 0.9,
          value: (c) => c.updatedAt,
          cell: (c) => Text(
            c.updatedAt.isEmpty ? '—' : c.updatedAt.substring(0, 10),
            style: KlonnText.muted,
          ),
        ),
      ],
      trailingActions: (c) => PopupMenuButton<String>(
        tooltip: 'Review actions',
        icon: const Icon(Icons.more_vert, size: 16, color: KlonnColors.ink3),
        onSelected: (v) {
          if (v == 'review') _openReview(c);
          if (v == 'dry') _openDryRun(c);
          if (v == 'assign') _openAssign(c);
          if (v == 'detail') _openDetail(c);
        },
        itemBuilder: (_) => [
          if (c.status != 'resolved') ...[
            const PopupMenuItem(value: 'review', child: Text('Resolve as reviewer')),
            if (c.status == 'open')
              const PopupMenuItem(value: 'assign', child: Text('Assign reviewer')),
          ],
          const PopupMenuItem(value: 'dry', child: Text('Dry-run arbiter')),
          const PopupMenuItem(value: 'detail', child: Text('View case')),
        ],
      ),
      emptyTitle: 'No conflicts in the queue',
      emptyMessage: 'Cases arrive here when replicas disagree or a rule abstains.',
    );
  }

  String _arbiterLabel(ConflictCase c) {
    if (c.arbiterResult == null) return 'not run';
    if (c.arbiterResult == ConflictArbiter.review) return 'human review';
    return c.arbiterResult!;
  }

  KTone _arbiterTone(ConflictCase c) => switch (c.arbiterResult) {
        ConflictArbiter.review => KTone.critical,
        null => KTone.neutral,
        _ => KTone.positive,
      };

  KTone _statusTone(String status) => switch (status) {
        'open' => KTone.warning,
        'in_review' => KTone.info,
        'resolved' => KTone.positive,
        _ => KTone.neutral,
      };

  Future<void> _resolve(
    ConflictCase c, {
    required String reviewer,
    required String decision,
    required String note,
  }) async {
    try {
      await widget.repo.resolveConflictWithReview(
        c.id, reviewer: reviewer, decision: decision, note: note,
      );
      if (mounted) Navigator.of(context).pop();
      widget.onToast('Conflict resolved by $reviewer · note recorded');
      _reload();
    } catch (e) {
      widget.onToast('$e');
    }
  }

  Future<void> _assign(ConflictCase c, String reviewer) async {
    try {
      await widget.repo.assignConflict(c.id, reviewer);
      if (mounted) Navigator.of(context).pop();
      widget.onToast('Reviewer $reviewer assigned');
      _reload();
    } catch (e) {
      widget.onToast('$e');
    }
  }

  Widget _candidateCell(ConflictCandidate c, int index) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: KlonnColors.surfaceAlt,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: KlonnColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('CANDIDATE ${index + 1}', style: KlonnText.cap),
            const SizedBox(height: 7),
            Text(c.describe(),
                style: const TextStyle(
                    fontSize: 12.5, fontWeight: FontWeight.w600)),
            const SizedBox(height: 7),
            Text('source ${c.source ?? '—'} · t=${c.time}',
                style: KlonnText.muted),
          ],
        ),
      );

  void _openReview(ConflictCase c) {
    final reviewer =
        TextEditingController(text: c.assignedTo ?? c.reviewRole ?? '');
    final decision = TextEditingController(
      text: c.arbiterResult == null ||
              c.arbiterResult == ConflictArbiter.review
          ? ''
          : c.arbiterResult!,
    );
    final note = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: KlonnColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700, maxHeight: 720),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.summary,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 5),
                Text('${c.ruleId ?? 'no rule'} · ${c.mechanism ?? '—'} · review role: ${c.reviewRole ?? 'clinician'}',
                    style: KlonnText.subtitle),
                const SizedBox(height: 16),
                Text('CANDIDATES — BOTH RETAINED', style: KlonnText.cap),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < c.candidates.length; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(child: _candidateCell(c.candidates[i], i)),
                    ],
                  ],
                ),
                const SizedBox(height: 16),
                Text('ARBITER DRY RUN — ADVISORY ONLY', style: KlonnText.cap),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: KlonnColors.surfaceHover,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      KStatus(_arbiterLabel(c), tone: _arbiterTone(c)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(c.arbiterDetail ?? 'No arbiter detail',
                            style: KlonnText.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: reviewer,
                  decoration: const InputDecoration(
                      labelText: 'Named reviewer', isDense: true),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: decision,
                  decoration: const InputDecoration(
                      labelText: 'Decision (value to keep)', isDense: true),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: note,
                  maxLines: 3,
                  decoration: const InputDecoration(
                      labelText: 'Resolution note (required)', isDense: true),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 8),
                    KButton(
                      'Resolve',
                      kind: KButtonKind.primary,
                      onTap: () => _resolve(
                        c,
                        reviewer: reviewer.text.trim(),
                        decision: decision.text.trim(),
                        note: note.text.trim(),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      reviewer.dispose();
      decision.dispose();
      note.dispose();
    });
  }

  void _openDryRun(ConflictCase c) {
    final future = widget.repo.dryRunConflict(c.id);
    showDialog<void>(
      context: context,
      builder: (_) => FutureBuilder<Arbitration>(
        future: future,
        builder: (context, snap) {
          final result = snap.data;
          return Dialog(
            backgroundColor: KlonnColors.surface,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Arbiter dry run',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 5),
                    Text(c.summary, style: KlonnText.subtitle),
                    const SizedBox(height: 18),
                    if (snap.connectionState == ConnectionState.waiting)
                      const LinearProgressIndicator()
                    else if (snap.hasError)
                      Text('${snap.error}', style: KlonnText.muted)
                    else ...[
                      KStatus(
                        result!.needsReview
                            ? 'HUMAN_REVIEW'
                            : '${result.resolution}',
                        tone: result.needsReview ? KTone.critical : KTone.positive,
                      ),
                      const SizedBox(height: 12),
                      Text(result.detail, style: KlonnText.body),
                    ],
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 11, vertical: 9),
                      decoration: BoxDecoration(
                        color: KlonnColors.surfaceHover,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'Dry run only. Nothing was saved — a human reviewer still decides.',
                        style: TextStyle(
                            fontSize: 11, color: KlonnColors.ink2, height: 1.4),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Align(
                      alignment: Alignment.centerRight,
                      child: KButton('Close',
                          onTap: () => Navigator.of(context).pop()),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _dryRunAll(List<ConflictCase> rows) {
    final open = rows.where((c) => c.status != 'resolved').toList();
    if (open.isEmpty) {
      widget.onToast('No open cases to dry-run');
      return;
    }
    final results = <String, Arbitration>{};
    Future.wait([
      for (final c in open) widget.repo.dryRunConflict(c.id),
    ]).then((values) {
      for (var i = 0; i < open.length; i++) {
        results[open[i].id] = values[i];
      }
      final held = values.where((r) => r.needsReview).length;
      widget.onToast(
        'Dry-run complete · $held of ${values.length} abstained to human review',
      );
    }).catchError((e) {
      widget.onToast('$e');
      return null;
    });
  }

  void _openAssign(ConflictCase c) {
    final reviewer = TextEditingController(text: c.reviewRole ?? '');
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: KlonnColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Assign reviewer',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(c.summary, style: KlonnText.subtitle),
                const SizedBox(height: 18),
                TextField(
                  controller: reviewer,
                  decoration: const InputDecoration(
                      labelText: 'Named reviewer', isDense: true),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 8),
                    KButton('Assign',
                        kind: KButtonKind.primary,
                        onTap: () => _assign(c, reviewer.text.trim())),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(reviewer.dispose);
  }

  void _openDetail(ConflictCase c) {
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: KlonnColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 640),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(c.summary,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 5),
                Text('${c.ruleId ?? '—'} · ${c.dataType}',
                    style: KlonnText.subtitle),
                const SizedBox(height: 14),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _detail('Patient', c.patientName ?? c.patientId ?? '—'),
                        _detail('Mechanism', c.mechanism ?? '—'),
                        _detail('Review role', c.reviewRole ?? '—'),
                        _detail('Status', c.status),
                        _detail('Arbiter', _arbiterLabel(c)),
                        _detail('Arbiter detail', c.arbiterDetail ?? '—'),
                        if (c.resolution != null)
                          _detail('Resolution', c.resolution!),
                        if (c.resolutionNote != null)
                          _detail('Note', c.resolutionNote!),
                        if (c.resolvedBy != null)
                          _detail('Resolved by', c.resolvedBy!),
                        if (c.resolvedAt != null)
                          _detail('Resolved at', c.resolvedAt!.substring(0, 16)),
                        _detail('Version', '${c.version}'),
                        const SizedBox(height: 12),
                        Text('CANDIDATES', style: KlonnText.cap),
                        const SizedBox(height: 8),
                        for (var i = 0; i < c.candidates.length; i++) ...[
                          _candidateCell(c.candidates[i], i),
                          const SizedBox(height: 8),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: KButton('Close',
                      onTap: () => Navigator.of(context).pop()),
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

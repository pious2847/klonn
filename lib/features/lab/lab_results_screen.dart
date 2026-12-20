import 'package:flutter/material.dart';

import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';

/// Lab Results module — immutable results with amendment (never overwrite),
/// critical flags and acknowledgement, backed by the local database.
class LabResultsScreen extends StatefulWidget {
  final AppRepository repo;
  final void Function(String msg) onToast;
  final VoidCallback? onOpenSpecimens;

  const LabResultsScreen({
    super.key,
    required this.repo,
    required this.onToast,
    this.onOpenSpecimens,
  });

  @override
  State<LabResultsScreen> createState() => _LabResultsScreenState();
}

class _LabResultsScreenState extends State<LabResultsScreen> {
  late Future<List<LabResultView>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = widget.repo.labResultViews();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<LabResultView>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return KEmptyState(
            icon: Icons.error_outline,
            title: 'Unable to load results',
            message: '${snap.error}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final rows = snap.data ?? [];
        final critical = rows.where((r) => r.flag == 'critical').length;
        final abnormal = rows.where((r) => r.flag == 'high' || r.flag == 'low').length;
        final amended = rows.where((r) => r.status == 'amended' || r.status == 'corrected').length;
        final normal = rows.where((r) => r.flag == 'normal').length;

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
                      Text('Lab Results', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text('Immutable results · corrections are amendments with retained originals',
                          style: KlonnText.subtitle),
                    ],
                  ),
                ),
                if (widget.onOpenSpecimens != null)
                  KButton('Specimen worklist', icon: Icons.biotech_outlined,
                      onTap: widget.onOpenSpecimens),
                if (widget.onOpenSpecimens != null) const SizedBox(width: 8),
                KButton('+ Enter result', icon: Icons.add,
                    kind: KButtonKind.primary, onTap: _openEntry),
              ],
            ),
            const SizedBox(height: 16),
            KStatStrip(stats: [
              KStat(label: 'Critical', value: '$critical', detail: 'Immediate callback', valueColor: KlonnColors.red, icon: Icons.warning_amber_outlined),
              KStat(label: 'Abnormal', value: '$abnormal', detail: 'High / low flags', valueColor: KlonnColors.gold, icon: Icons.arrow_upward),
              KStat(label: 'Normal', value: '$normal', detail: 'Within range', valueColor: KlonnColors.green, icon: Icons.check_circle_outline),
              KStat(label: 'Amended', value: '$amended', detail: 'Originals retained', valueColor: KlonnColors.blue, icon: Icons.history),
            ]),
            const SizedBox(height: 16),
            Expanded(child: _table(rows)),
          ],
        );
      },
    );
  }

  Widget _table(List<LabResultView> rows) {
    return KDataTable<LabResultView>(
      rows: rows,
      searchHint: 'Search test, patient, MRN…',
      onRowTap: (r) => _openDetail(r),
      columns: [
        KColumn<LabResultView>(
          label: 'Test',
          width: 1.6,
          value: (r) => r.testName,
          cell: (r) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(r.testName, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(r.testCode, style: KlonnText.muted),
            ],
          ),
        ),
        KColumn<LabResultView>(
          label: 'Patient',
          width: 1.4,
          value: (r) => r.patientName,
          cell: (r) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(r.patientName, overflow: TextOverflow.ellipsis),
              Text(r.mrn, style: KlonnText.muted),
            ],
          ),
        ),
        KColumn<LabResultView>(
          label: 'Value',
          width: 1.0,
          value: (r) => r.value,
          cell: (r) => Text('${r.value} ${r.unit}',
              style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: r.flag == 'critical' ? KlonnColors.red : KlonnColors.ink)),
        ),
        KColumn<LabResultView>(
          label: 'Flag',
          width: 0.9,
          value: (r) => r.flag,
          filterKey: 'flag',
          filterOptionsLabel: 'Flag',
          cell: (r) => KStatus(r.flag, tone: _flagTone(r.flag)),
        ),
        KColumn<LabResultView>(
          label: 'Status',
          width: 1.0,
          value: (r) => r.status,
          filterKey: 'status',
          filterOptionsLabel: 'Status',
          cell: (r) => KStatus(r.status,
              tone: r.status == 'final'
                  ? KTone.neutral
                  : r.status == 'amended'
                      ? KTone.warning
                      : KTone.info),
        ),
        KColumn<LabResultView>(
          label: 'Resulted',
          width: 1.0,
          value: (r) => r.resultedAt,
          cell: (r) => Text(
            r.resultedAt.isEmpty ? '—' : r.resultedAt.substring(0, 10),
            style: KlonnText.muted,
          ),
        ),
      ],
      trailingActions: (r) => PopupMenuButton<String>(
        tooltip: 'Result actions',
        icon: const Icon(Icons.more_vert, size: 16, color: KlonnColors.ink3),
        onSelected: (v) {
          if (v == 'amend') _openAmend(r);
          if (v == 'ack') _acknowledge(r);
          if (v == 'detail') _openDetail(r);
        },
        itemBuilder: (_) => [
          if (r.flag == 'critical' && r.status == 'final')
            const PopupMenuItem(value: 'ack', child: Text('Acknowledge critical')),
          if (r.status == 'final')
            const PopupMenuItem(value: 'amend', child: Text('Amend result')),
          const PopupMenuItem(value: 'detail', child: Text('View details')),
        ],
      ),
      emptyTitle: 'No results found',
      emptyMessage: 'Enter a result or adjust the search and filters.',
    );
  }

  KTone _flagTone(String flag) => switch (flag) {
        'critical' => KTone.critical,
        'high' || 'low' => KTone.warning,
        _ => KTone.positive,
      };

  void _acknowledge(LabResultView r) {
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: KlonnColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Acknowledge critical result?',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text('${r.testName} · ${r.value} ${r.unit} · ${r.patientName}',
                  style: KlonnText.subtitle),
              const SizedBox(height: 8),
              const Text('This records who cleared the callback. The result itself is unchanged.',
                  style: KlonnText.muted),
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                  const SizedBox(width: 8),
                  KButton('Acknowledge', kind: KButtonKind.danger, onTap: () async {
                    final navigator = Navigator.of(context);
                    await widget.repo.acknowledgeResult(r.id);
                    navigator.pop();
                    widget.onToast('Critical result acknowledged · logged');
                    _reload();
                  }),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openDetail(LabResultView r) {
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: KlonnColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.science_outlined, size: 20, color: KlonnColors.teal),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(r.testName,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
                const Divider(height: 22),
                _detail('Patient', '${r.patientName} · ${r.mrn}'),
                _detail('Value', '${r.value} ${r.unit}'),
                if (r.referenceRange.isNotEmpty) _detail('Reference', r.referenceRange),
                _detail('Flag', r.flag),
                _detail('Status', r.status),
                if (r.amendedFrom != null) _detail('Amends', r.amendedFrom!),
                if (r.amendmentReason != null) _detail('Reason', r.amendmentReason!),
                _detail('Resulted', r.resultedAt.isEmpty ? '—' : r.resultedAt.substring(0, 16)),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                  decoration: BoxDecoration(
                    color: KlonnColors.surfaceHover,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'Results are immutable. A correction creates a new linked record and retains the original.',
                    style: TextStyle(fontSize: 11, color: KlonnColors.ink2, height: 1.4),
                  ),
                ),
                const SizedBox(height: 18),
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

  Widget _detail(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 90, child: Text(label, style: KlonnText.muted)),
            Expanded(child: Text(value, style: KlonnText.body)),
          ],
        ),
      );

  void _openAmend(LabResultView r) {
    final value = TextEditingController(text: r.value);
    final reason = TextEditingController();
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: KlonnColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Amend result',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text('${r.testName} · original value ${r.value} ${r.unit}',
                    style: KlonnText.subtitle),
                const SizedBox(height: 8),
                const Text('The original is retained; a linked correction record is created.',
                    style: KlonnText.muted),
                const SizedBox(height: 18),
                TextField(
                  controller: value,
                  decoration: InputDecoration(labelText: 'Corrected value', isDense: true),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reason,
                  maxLines: 2,
                  decoration: InputDecoration(labelText: 'Reason for amendment (required)', isDense: true),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                    const SizedBox(width: 8),
                    KButton('Amend', kind: KButtonKind.primary, onTap: () async {
                      if (reason.text.trim().isEmpty) {
                        widget.onToast('A reason is required for an amendment');
                        return;
                      }
                      final navigator = Navigator.of(context);
                      await widget.repo.amendResult(
                        originalId: r.id,
                        newValue: value.text.trim(),
                        reason: reason.text.trim(),
                      );
                      navigator.pop();
                      widget.onToast('Result amended · original retained');
                      _reload();
                    }),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openEntry() {
    final patientsFuture = widget.repo.patients();
    final testName = TextEditingController();
    final testCode = TextEditingController();
    final value = TextEditingController();
    final unit = TextEditingController();
    String flag = 'normal';
    String? patientId;

    showDialog<void>(
      context: context,
      builder: (_) => FutureBuilder<List<Patient>>(
        future: patientsFuture,
        builder: (context, snap) {
          final patients = snap.data ?? [];
          patientId ??= patients.isNotEmpty ? patients.first.id : null;
          return Dialog(
            backgroundColor: KlonnColors.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Enter result',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 18),
                    if (snap.connectionState == ConnectionState.waiting)
                      const LinearProgressIndicator()
                    else
                      DropdownButtonFormField<String>(
                        initialValue: patientId,
                        decoration: const InputDecoration(labelText: 'Patient'),
                        items: [for (final p in patients) DropdownMenuItem(value: p.id, child: Text('${p.fullName} · ${p.mrn}'))],
                        onChanged: (v) => patientId = v,
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: testName, decoration: const InputDecoration(labelText: 'Test name', isDense: true))),
                        const SizedBox(width: 12),
                        Expanded(child: TextField(controller: testCode, decoration: const InputDecoration(labelText: 'Code (LOINC)', isDense: true))),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: value, decoration: const InputDecoration(labelText: 'Value', isDense: true))),
                        const SizedBox(width: 12),
                        Expanded(child: TextField(controller: unit, decoration: const InputDecoration(labelText: 'Unit', isDense: true))),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: flag,
                      decoration: const InputDecoration(labelText: 'Flag'),
                      items: const [
                        DropdownMenuItem(value: 'normal', child: Text('Normal')),
                        DropdownMenuItem(value: 'high', child: Text('High')),
                        DropdownMenuItem(value: 'low', child: Text('Low')),
                        DropdownMenuItem(value: 'critical', child: Text('Critical')),
                      ],
                      onChanged: (v) => flag = v ?? 'normal',
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                        const SizedBox(width: 8),
                        KButton('File result', kind: KButtonKind.primary, onTap: () async {
                          if (patientId == null || testName.text.trim().isEmpty || value.text.trim().isEmpty) {
                            widget.onToast('Patient, test name and value are required');
                            return;
                          }
                          await widget.repo.createResult(
                            patientId: patientId!,
                            testCode: testCode.text.trim().isEmpty ? '—' : testCode.text.trim(),
                            testName: testName.text.trim(),
                            value: value.text.trim(),
                            unit: unit.text.trim(),
                            flag: flag,
                          );
                          if (context.mounted) Navigator.of(context).pop();
                          widget.onToast(flag == 'critical' ? 'Critical result filed · callback required' : 'Result filed');
                          _reload();
                        }),
                      ],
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
}

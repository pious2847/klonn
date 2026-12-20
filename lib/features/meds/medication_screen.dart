import 'package:flutter/material.dart';

import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';

/// Medication Administration Record (MAR) module.
/// Administration is gated on the five rights — a patient-safety control that
/// cannot be bypassed — and every administration is recorded with timestamp
/// and administrator.
class MedicationScreen extends StatefulWidget {
  final AppRepository repo;
  final void Function(String msg) onToast;
  const MedicationScreen({super.key, required this.repo, required this.onToast});

  @override
  State<MedicationScreen> createState() => _MedicationScreenState();
}

class _MedicationScreenState extends State<MedicationScreen> {
  late Future<List<MedView>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = widget.repo.medViews();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<MedView>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return KEmptyState(
            icon: Icons.error_outline,
            title: 'Unable to load the MAR',
            message: '${snap.error}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final rows = snap.data ?? [];
        final due = rows.where((m) => m.status == 'due').length;
        final inProgress = rows.where((m) => m.status == 'in_progress').length;
        final given = rows.where((m) => m.status == 'given').length;
        final overdue = rows.where((m) => m.status == 'due' && _isPast(m.scheduledAt)).length;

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
                      Text('Medication Administration', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text('Medication Administration Record · five rights verified on every administration',
                          style: KlonnText.subtitle),
                    ],
                  ),
                ),
                KButton('Refresh', icon: Icons.refresh, onTap: _reload),
              ],
            ),
            const SizedBox(height: 16),
            KStatStrip(stats: [
              KStat(label: 'Due', value: '$due', detail: 'Scheduled this shift', icon: Icons.schedule_outlined),
              KStat(label: 'Overdue', value: '$overdue', detail: 'Past scheduled time', valueColor: KlonnColors.red, icon: Icons.warning_amber_outlined),
              KStat(label: 'In progress', value: '$inProgress', detail: 'Being administered', valueColor: KlonnColors.blue, icon: Icons.autorenew_outlined),
              KStat(label: 'Given', value: '$given', detail: 'Recorded', valueColor: KlonnColors.green, icon: Icons.check_circle_outline),
            ]),
            const SizedBox(height: 16),
            Expanded(child: _table(rows)),
          ],
        );
      },
    );
  }

  Widget _table(List<MedView> rows) {
    return KDataTable<MedView>(
      rows: rows,
      searchHint: 'Search medication, patient, MRN…',
      onRowTap: (m) => _openDetail(m),
      columns: [
        KColumn<MedView>(
          label: 'Patient',
          width: 1.5,
          value: (m) => m.patientName,
          cell: (m) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(m.patientName, overflow: TextOverflow.ellipsis),
              Text(m.mrn, style: KlonnText.muted),
            ],
          ),
        ),
        KColumn<MedView>(
          label: 'Medication',
          width: 1.6,
          value: (m) => m.medication,
          cell: (m) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(m.medication, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('${m.dose} · ${m.route}', style: KlonnText.muted),
            ],
          ),
        ),
        KColumn<MedView>(
          label: 'Scheduled',
          width: 1.0,
          value: (m) => m.scheduledAt,
          cell: (m) => Text(_time(m.scheduledAt)),
        ),
        KColumn<MedView>(
          label: 'Status',
          width: 1.0,
          value: (m) => m.status,
          filterKey: 'status',
          filterOptionsLabel: 'Status',
          cell: (m) => KStatus(m.status.replaceAll('_', ' '),
              tone: switch (m.status) {
                'given' => KTone.positive,
                'in_progress' => KTone.info,
                'cancelled' => KTone.neutral,
                _ => _isPast(m.scheduledAt) ? KTone.critical : KTone.warning,
              }),
        ),
        KColumn<MedView>(
          label: 'Given by',
          width: 1.0,
          value: (m) => m.givenBy ?? '',
          sortable: false,
          cell: (m) => Text(m.givenBy ?? '—', style: KlonnText.muted),
        ),
      ],
      trailingActions: (m) => m.status == 'due' || m.status == 'in_progress'
          ? IconButton(
              tooltip: 'Record administration',
              icon: const Icon(Icons.check_circle_outline, size: 17, color: KlonnColors.teal),
              onPressed: () => _openFiveRights(m),
            )
          : const SizedBox.shrink(),
      emptyTitle: 'No medications scheduled',
      emptyMessage: 'Administration records will appear here.',
    );
  }

  /// The five rights dialog — all must be ticked before administration is recorded.
  void _openFiveRights(MedView m) {
    final rights = <String, bool>{
      'Right patient': false,
      'Right medication': false,
      'Right dose': false,
      'Right route': false,
      'Right time': false,
    };
    showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setState) => Dialog(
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
                  const Text('Verify the five rights',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 5),
                  Text('${m.medication} · ${m.patientName}', style: KlonnText.subtitle),
                  const SizedBox(height: 14),
                  for (final right in rights.keys)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: InkWell(
                        onTap: () => setState(() => rights[right] = !rights[right]!),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: Checkbox(
                                value: rights[right],
                                onChanged: (v) => setState(() => rights[right] = v ?? false),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(right, style: KlonnText.body),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  Text('${rights.values.where((v) => v).length} of 5 verified',
                      style: KlonnText.muted),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                      const SizedBox(width: 8),
                      KButton('Record administration',
                          kind: KButtonKind.primary,
                          onTap: rights.values.every((v) => v)
                              ? () async {
                                  final navigator = Navigator.of(context);
                                  try {
                                    await widget.repo.recordAdministration(m.id, rights);
                                    navigator.pop();
                                    widget.onToast('Administration recorded · ${m.medication} · ${m.patientName}');
                                    _reload();
                                  } catch (e) {
                                    widget.onToast(e.toString().replaceAll('Exception: ', ''));
                                  }
                                }
                              : null),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openDetail(MedView m) {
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
                Text(m.medication,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const Divider(height: 22),
                _detail('Patient', '${m.patientName} · ${m.mrn}'),
                _detail('Dose', m.dose),
                _detail('Route', m.route),
                _detail('Scheduled', m.scheduledAt.isEmpty ? '—' : m.scheduledAt.substring(0, 16)),
                _detail('Status', m.status.replaceAll('_', ' ')),
                _detail('Given by', m.givenBy ?? '—'),
                if (m.givenAt != null) _detail('Given at', m.givenAt!.substring(0, 16)),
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
          children: [
            SizedBox(width: 90, child: Text(label, style: KlonnText.muted)),
            Expanded(child: Text(value, style: KlonnText.body)),
          ],
        ),
      );

  String _time(String iso) {
    if (iso.isEmpty) return '—';
    final dt = DateTime.tryParse(iso);
    return dt == null
        ? '—'
        : '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  bool _isPast(String iso) {
    final dt = DateTime.tryParse(iso);
    return dt != null && dt.isBefore(DateTime.now());
  }
}

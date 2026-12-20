import 'package:flutter/material.dart';

import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';

/// ADT / Bed Board module — admissions, transfers, discharge and live
/// occupancy, backed by the local database.
class AdtScreen extends StatefulWidget {
  final AppRepository repo;
  final void Function(String msg) onToast;
  const AdtScreen({super.key, required this.repo, required this.onToast});

  @override
  State<AdtScreen> createState() => _AdtScreenState();
}

class _AdtScreenState extends State<AdtScreen> {
  int _tab = 0; // 0 = bed board, 1 = encounters
  String _ward = 'All';
  late Future<List<BedView>> _bedsFuture;
  late Future<List<Encounter>> _encFuture;
  late Future<List<Patient>> _patientsFuture;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _bedsFuture = widget.repo.bedViews();
      _encFuture = widget.repo.allEncounters();
      _patientsFuture = widget.repo.patients();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<BedView>>(
      future: _bedsFuture,
      builder: (context, bedsSnap) {
        if (bedsSnap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (bedsSnap.hasError) {
          return KEmptyState(
            icon: Icons.error_outline,
            title: 'Unable to load bed board',
            message: '${bedsSnap.error}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final beds = bedsSnap.data ?? [];
        final occupied = beds.where((b) => b.status == 'occupied').length;
        final free = beds.where((b) => b.status == 'free').length;
        final cleaning = beds.where((b) => b.status == 'cleaning').length;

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
                      Text('ADT / Bed Board', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text('Admissions, transfers and discharge · live from the local database',
                          style: KlonnText.subtitle),
                    ],
                  ),
                ),
                KButton('+ Admit patient', icon: Icons.person_add_outlined,
                    kind: KButtonKind.primary, onTap: () => _openAdmit(beds)),
              ],
            ),
            const SizedBox(height: 16),
            KStatStrip(stats: [
              KStat(label: 'Beds occupied', value: '$occupied', detail: 'of ${beds.length}', icon: Icons.king_bed_outlined),
              KStat(label: 'Available', value: '$free', detail: 'ready for admission', valueColor: KlonnColors.green, icon: Icons.check_circle_outline),
              KStat(label: 'Cleaning', value: '$cleaning', detail: 'awaiting release', valueColor: KlonnColors.gold, icon: Icons.cleaning_services_outlined),
              KStat(label: 'Occupancy', value: '${beds.isEmpty ? 0 : (occupied * 100 / beds.length).round()}%', detail: 'current', icon: Icons.analytics_outlined),
            ]),
            const SizedBox(height: 16),
            _tabs(),
            const SizedBox(height: 14),
            Expanded(
              child: _tab == 0
                  ? _bedBoard(beds)
                  : _encountersTable(),
            ),
          ],
        );
      },
    );
  }

  Widget _tabs() => Row(
        children: [
          _tabButton(0, 'Bed board'),
          _tabButton(1, 'Encounters'),
        ],
      );

  Widget _tabButton(int index, String label) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Material(
          color: _tab == index ? KlonnColors.tealSoft : KlonnColors.surface,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            onTap: () => setState(() => _tab = index),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: _tab == index ? KlonnColors.teal : KlonnColors.line),
              ),
              child: Text(label,
                  style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: _tab == index ? KlonnColors.tealDark : KlonnColors.ink2)),
            ),
          ),
        ),
      );

  Widget _bedBoard(List<BedView> beds) {
    final wards = ['All', ...{for (final b in beds) b.ward}];
    final shown = _ward == 'All' ? beds : beds.where((b) => b.ward == _ward).toList();
    return KPanel(
      title: 'Bed board',
      caption: 'Tap an occupied bed to transfer or discharge',
      action: DropdownButton<String>(
        value: _ward,
        iconSize: 14,
        underline: const SizedBox.shrink(),
        style: const TextStyle(fontSize: 11.5, color: KlonnColors.ink2),
        onChanged: (v) {
          if (v != null) setState(() => _ward = v);
        },
        items: [for (final w in wards) DropdownMenuItem(value: w, child: Text(w))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [for (final b in shown) _bedTile(b)],
          ),
        ],
      ),
    );
  }

  Widget _bedTile(BedView b) {
    final (bg, border, fg) = switch (b.status) {
      'occupied' => (KlonnColors.tealSoft, KlonnColors.teal, KlonnColors.tealDark),
      'cleaning' => (KlonnColors.goldSoft, const Color(0xFFECD8A6), KlonnColors.gold),
      _ => (KlonnColors.surfaceHover, KlonnColors.line, KlonnColors.ink3),
    };
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: b.status == 'occupied' ? () => _openBedActions(b) : null,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 78,
          height: 66,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(b.label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg)),
              Text(
                b.status == 'occupied' ? (b.patientName ?? 'Occupied') : b.status,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 9, color: fg, height: 1.2),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _encountersTable() {
    return FutureBuilder<List<Encounter>>(
      future: _encFuture,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final rows = snap.data ?? [];
        return KDataTable<Encounter>(
          rows: rows,
          searchHint: 'Search patient ID, ward, bed…',
          onRowTap: (e) => widget.onToast('Encounter ${e.id} · ${e.patientId}'),
          columns: [
            KColumn<Encounter>(
              label: 'Encounter',
              width: 1.2,
              value: (e) => e.id,
              cell: (e) => Text(e.id, style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            KColumn<Encounter>(
              label: 'Patient',
              width: 1.2,
              value: (e) => e.patientId,
              cell: (e) => Text(e.patientId),
            ),
            KColumn<Encounter>(
              label: 'Type',
              width: 1.0,
              value: (e) => e.type,
              filterKey: 'type',
              filterOptionsLabel: 'Type',
              cell: (e) => KStatus(e.type, tone: KTone.info),
            ),
            KColumn<Encounter>(
              label: 'Location',
              width: 1.0,
              value: (e) => e.ward ?? '',
              cell: (e) => Text(e.ward == null ? '—' : '${e.ward} · ${e.bed ?? ''}'),
            ),
            KColumn<Encounter>(
              label: 'Status',
              width: 1.0,
              value: (e) => e.status,
              filterKey: 'status',
              filterOptionsLabel: 'Status',
              cell: (e) => KStatus(e.status,
                  tone: e.status == 'active' ? KTone.positive : KTone.neutral),
            ),
          ],
          trailingActions: (e) => e.status == 'active'
              ? IconButton(
                  tooltip: 'Discharge',
                  icon: const Icon(Icons.exit_to_app, size: 15, color: KlonnColors.red),
                  onPressed: () => _discharge(e),
                )
              : const SizedBox.shrink(),
        );
      },
    );
  }

  void _openAdmit(List<BedView> beds) {
    final freeBeds = beds.where((b) => b.status == 'free').toList();
    showDialog<void>(
      context: context,
      builder: (_) => FutureBuilder<List<Patient>>(
        future: _patientsFuture,
        builder: (context, snap) {
          final patients = snap.data ?? [];
          String? patientId = patients.isNotEmpty ? patients.first.id : null;
          String? bedLabel = freeBeds.isNotEmpty ? freeBeds.first.label : null;
          return Dialog(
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
                    const Text('Admit patient',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 18),
                    if (snap.connectionState == ConnectionState.waiting)
                      const LinearProgressIndicator()
                    else ...[
                      DropdownButtonFormField<String>(
                        initialValue: patientId,
                        decoration: const InputDecoration(labelText: 'Patient'),
                        items: [for (final p in patients) DropdownMenuItem(value: p.id, child: Text('${p.fullName} · ${p.mrn}'))],
                        onChanged: (v) => patientId = v,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: bedLabel,
                        decoration: const InputDecoration(labelText: 'Bed'),
                        items: [for (final b in freeBeds) DropdownMenuItem(value: b.label, child: Text('${b.ward} · ${b.label}'))],
                        onChanged: (v) => bedLabel = v,
                      ),
                    ],
                    const SizedBox(height: 22),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                        const SizedBox(width: 8),
                        KButton('Admit', kind: KButtonKind.primary, onTap: () async {
                          if (patientId == null || bedLabel == null) {
                            widget.onToast('Select a patient and a free bed');
                            return;
                          }
                          final bed = freeBeds.firstWhere((b) => b.label == bedLabel);
                          try {
                            await widget.repo.admit(
                              patientId: patientId!, ward: bed.ward, bedLabel: bedLabel!);
                            if (context.mounted) Navigator.of(context).pop();
                            widget.onToast('Patient admitted to $bedLabel');
                            _reload();
                          } catch (e) {
                            widget.onToast(e.toString().replaceAll('Exception: ', ''));
                          }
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

  void _openBedActions(BedView b) {
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        backgroundColor: KlonnColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Bed ${b.label}',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(b.patientName ?? 'Unknown patient', style: KlonnText.subtitle),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: KButton('Transfer patient', icon: Icons.swap_horiz,
                      onTap: () {
                        Navigator.of(context).pop();
                        _openTransfer(b);
                      }),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: KButton('Discharge patient', icon: Icons.exit_to_app,
                      kind: KButtonKind.danger, onTap: () {
                        Navigator.of(context).pop();
                        if (b.encounterId != null) _dischargeById(b.encounterId!);
                      }),
                ),
                const SizedBox(height: 18),
                KButton('Close', onTap: () => Navigator.of(context).pop()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openTransfer(BedView b) {
    showDialog<void>(
      context: context,
      builder: (_) => FutureBuilder<List<BedView>>(
        future: _bedsFuture,
        builder: (context, snap) {
          final free = (snap.data ?? []).where((x) => x.status == 'free').toList();
          String? target = free.isNotEmpty ? free.first.label : null;
          return Dialog(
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
                    const Text('Transfer patient',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Text('From ${b.label} to:', style: KlonnText.subtitle),
                    const SizedBox(height: 16),
                    if (free.isEmpty)
                      const Text('No free beds available', style: KlonnText.muted)
                    else
                      DropdownButtonFormField<String>(
                        initialValue: target,
                        decoration: const InputDecoration(labelText: 'Destination bed'),
                        items: [for (final x in free) DropdownMenuItem(value: x.label, child: Text('${x.ward} · ${x.label}'))],
                        onChanged: (v) => target = v,
                      ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                        const SizedBox(width: 8),
                        KButton('Transfer', kind: KButtonKind.primary, onTap: () async {
                          if (target == null || b.encounterId == null) return;
                          try {
                            await widget.repo.transfer(b.encounterId!, target!);
                            if (context.mounted) Navigator.of(context).pop();
                            widget.onToast('Patient transferred to $target');
                            _reload();
                          } catch (e) {
                            widget.onToast(e.toString().replaceAll('Exception: ', ''));
                          }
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

  void _discharge(Encounter e) => _dischargeById(e.id);

  void _dischargeById(String id) {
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
              const Text('Discharge patient?',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              const Text('This completes the encounter and releases the bed for cleaning.',
                  style: KlonnText.subtitle),
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                  const SizedBox(width: 8),
                  KButton('Discharge', kind: KButtonKind.danger, onTap: () async {
                    final navigator = Navigator.of(context);
                    await widget.repo.discharge(id);
                    navigator.pop();
                    widget.onToast('Patient discharged · bed marked for cleaning');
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
}

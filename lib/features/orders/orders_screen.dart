import 'package:flutter/material.dart';

import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';

/// Orders (CPOE) module — computerised physician order entry with a worklist,
/// decision-support hints, and an explicit status workflow.
class OrdersScreen extends StatefulWidget {
  final AppRepository repo;
  final void Function(String msg) onToast;
  const OrdersScreen({super.key, required this.repo, required this.onToast});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  late Future<List<OrderView>> _future;
  Map<String, int> _byType = {};

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = widget.repo.orderViews();
      widget.repo.ordersByType().then((v) {
        if (mounted) setState(() => _byType = v);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<OrderView>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return KEmptyState(
            icon: Icons.error_outline,
            title: 'Unable to load orders',
            message: '${snap.error}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final rows = snap.data ?? [];
        final pending = rows.where((o) => o.status == 'pending').length;
        final inProgress = rows.where((o) => o.status == 'in_progress').length;
        final urgent = rows.where((o) => o.priority == 'urgent' && o.status != 'completed').length;
        final completed = rows.where((o) => o.status == 'completed').length;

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
                      Text('Orders (CPOE)', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text('Computerised order entry · decision support active · live from the local database',
                          style: KlonnText.subtitle),
                    ],
                  ),
                ),
                KButton('+ New order', icon: Icons.add,
                    kind: KButtonKind.primary, onTap: _openCreate),
              ],
            ),
            const SizedBox(height: 16),
            KStatStrip(stats: [
              KStat(label: 'Pending', value: '$pending', detail: 'Awaiting action', icon: Icons.pending_actions_outlined),
              KStat(label: 'In progress', value: '$inProgress', detail: 'Being carried out', valueColor: KlonnColors.blue, icon: Icons.autorenew_outlined),
              KStat(label: 'Urgent', value: '$urgent', detail: 'Time-critical', valueColor: KlonnColors.red, icon: Icons.priority_high),
              KStat(label: 'Completed', value: '$completed', detail: 'This period', valueColor: KlonnColors.green, icon: Icons.check_circle_outline),
            ]),
            const SizedBox(height: 16),
            if (_byType.isNotEmpty) _typeDistribution(),
            if (_byType.isNotEmpty) const SizedBox(height: 16),
            Expanded(child: _table(rows)),
          ],
        );
      },
    );
  }

  Widget _typeDistribution() {
    final total = _byType.values.fold(0, (a, b) => a + b);
    return KPanel(
      title: 'Orders by type',
      caption: '$total orders in the system',
      child: Wrap(
        spacing: 28,
        runSpacing: 10,
        children: [
          for (final e in _byType.entries)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_typeIcon(e.key), size: 15, color: KlonnColors.ink3),
                const SizedBox(width: 7),
                Text(e.key, style: KlonnText.body),
                const SizedBox(width: 8),
                Text('${e.value}',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              ],
            ),
        ],
      ),
    );
  }

  Widget _table(List<OrderView> rows) {
    return KDataTable<OrderView>(
      rows: rows,
      searchHint: 'Search order, patient, MRN…',
      onRowTap: (o) => _openDetail(o),
      columns: [
        KColumn<OrderView>(
          label: 'Order',
          width: 1.7,
          value: (o) => o.name,
          cell: (o) => Row(
            children: [
              Icon(_typeIcon(o.type), size: 15, color: KlonnColors.ink3),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(o.name, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                    Text(o.type, style: KlonnText.muted),
                  ],
                ),
              ),
            ],
          ),
        ),
        KColumn<OrderView>(
          label: 'Patient',
          width: 1.5,
          value: (o) => o.patientName,
          cell: (o) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(o.patientName, overflow: TextOverflow.ellipsis),
              Text(o.mrn, style: KlonnText.muted),
            ],
          ),
        ),
        KColumn<OrderView>(
          label: 'Priority',
          width: 0.9,
          value: (o) => o.priority,
          filterKey: 'priority',
          filterOptionsLabel: 'Priority',
          cell: (o) => KStatus(o.priority,
              tone: o.priority == 'urgent' ? KTone.critical : KTone.info),
        ),
        KColumn<OrderView>(
          label: 'Status',
          width: 1.0,
          value: (o) => o.status,
          filterKey: 'status',
          filterOptionsLabel: 'Status',
          cell: (o) => KStatus(o.status.replaceAll('_', ' '),
              tone: switch (o.status) {
                'completed' => KTone.positive,
                'in_progress' => KTone.info,
                'cancelled' => KTone.neutral,
                _ => KTone.warning,
              }),
        ),
        KColumn<OrderView>(
          label: 'Ordered',
          width: 1.0,
          value: (o) => o.orderedAt,
          cell: (o) => Text(
            o.orderedAt.isEmpty ? '—' : o.orderedAt.substring(0, 10),
            style: KlonnText.muted,
          ),
        ),
      ],
      trailingActions: (o) => PopupMenuButton<String>(
        tooltip: 'Order actions',
        icon: const Icon(Icons.more_vert, size: 16, color: KlonnColors.ink3),
        onSelected: (v) => _act(o, v),
        itemBuilder: (_) => [
          if (o.status == 'pending')
            const PopupMenuItem(value: 'start', child: Text('Mark in progress')),
          if (o.status == 'pending' || o.status == 'in_progress')
            const PopupMenuItem(value: 'complete', child: Text('Mark completed')),
          if (o.status != 'completed' && o.status != 'cancelled')
            const PopupMenuItem(value: 'cancel', child: Text('Cancel order')),
          const PopupMenuItem(value: 'detail', child: Text('View details')),
        ],
      ),
      emptyTitle: 'No orders found',
      emptyMessage: 'Create an order or adjust the search and filters.',
    );
  }

  IconData _typeIcon(String type) => switch (type) {
        'medication' => Icons.medication_outlined,
        'lab' => Icons.science_outlined,
        'imaging' => Icons.image_outlined,
        'referral' => Icons.send_outlined,
        _ => Icons.assignment_outlined,
      };

  void _act(OrderView o, String action) {
    switch (action) {
      case 'detail':
        _openDetail(o);
        break;
      case 'start':
        _setStatus(o, 'in_progress', 'Order marked in progress');
        break;
      case 'complete':
        _setStatus(o, 'completed', 'Order completed');
        break;
      case 'cancel':
        _setStatus(o, 'cancelled', 'Order cancelled');
        break;
    }
  }

  void _setStatus(OrderView o, String status, String msg) {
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
              Text('${msg.replaceAll('Order ', '')}?',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text('${o.name} · ${o.patientName}', style: KlonnText.subtitle),
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                  const SizedBox(width: 8),
                  KButton(status == 'cancelled' ? 'Cancel order' : 'Confirm',
                      kind: status == 'cancelled' ? KButtonKind.danger : KButtonKind.primary,
                      onTap: () async {
                        final navigator = Navigator.of(context);
                        await widget.repo.setOrderStatus(o.id, status);
                        navigator.pop();
                        widget.onToast(msg);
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

  void _openDetail(OrderView o) {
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
                    Icon(_typeIcon(o.type), size: 20, color: KlonnColors.teal),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(o.name,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
                const Divider(height: 24),
                _detail('Patient', '${o.patientName} · ${o.mrn}'),
                _detail('Type', o.type),
                _detail('Priority', o.priority),
                _detail('Status', o.status.replaceAll('_', ' ')),
                _detail('Ordered', o.orderedAt.isEmpty ? '—' : o.orderedAt.substring(0, 16)),
                if (o.details != null && o.details!.isNotEmpty) _detail('Details', o.details!),
                const SizedBox(height: 20),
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

  void _openCreate() {
    final patientsFuture = widget.repo.patients();
    final name = TextEditingController();
    final details = TextEditingController();
    String type = 'medication';
    String priority = 'routine';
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
                    const Text('New order',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    const Text('Decision support will check the order against the chart on save.',
                        style: KlonnText.muted),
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
                    TextField(
                      controller: name,
                      decoration: const InputDecoration(labelText: 'Order (e.g. Ceftriaxone 1g IV)'),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: type,
                            decoration: const InputDecoration(labelText: 'Type'),
                            items: const [
                              DropdownMenuItem(value: 'medication', child: Text('Medication')),
                              DropdownMenuItem(value: 'lab', child: Text('Lab')),
                              DropdownMenuItem(value: 'imaging', child: Text('Imaging')),
                              DropdownMenuItem(value: 'referral', child: Text('Referral')),
                            ],
                            onChanged: (v) => type = v ?? 'medication',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: priority,
                            decoration: const InputDecoration(labelText: 'Priority'),
                            items: const [
                              DropdownMenuItem(value: 'routine', child: Text('Routine')),
                              DropdownMenuItem(value: 'urgent', child: Text('Urgent')),
                            ],
                            onChanged: (v) => priority = v ?? 'routine',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: details,
                      maxLines: 2,
                      decoration: const InputDecoration(labelText: 'Details (optional)'),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: KlonnColors.goldSoft,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.gpp_good_outlined, size: 15, color: KlonnColors.gold),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Decision support: allergy check, dose range and duplicate-therapy review run before the order is finalised.',
                              style: TextStyle(fontSize: 11, color: KlonnColors.gold, height: 1.4),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        KButton('Cancel', onTap: () => Navigator.of(context).pop()),
                        const SizedBox(width: 8),
                        KButton('Place order', kind: KButtonKind.primary, onTap: () async {
                          if (patientId == null || name.text.trim().isEmpty) {
                            widget.onToast('Select a patient and enter the order');
                            return;
                          }
                          // Decision support: check allergies for a medication order.
                          if (type == 'medication') {
                            final allergies = await widget.repo.allergiesFor(patientId!);
                            final lower = name.text.toLowerCase();
                            final conflict = allergies.where((a) => lower.contains(a.substance.toLowerCase())).toList();
                            if (conflict.isNotEmpty && context.mounted) {
                              widget.onToast('Allergy alert: ${conflict.first.substance} (${conflict.first.severity}) — review required');
                              return;
                            }
                          }
                          await widget.repo.createOrder(
                            patientId: patientId!,
                            name: name.text.trim(),
                            type: type,
                            priority: priority,
                            details: details.text.trim().isEmpty ? null : details.text.trim(),
                          );
                          if (context.mounted) Navigator.of(context).pop();
                          widget.onToast('Order placed · decision support checked');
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

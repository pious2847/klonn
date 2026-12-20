import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';

/// Structured CPOE worklist. Medication orders carry dose/route/frequency/
/// duration and move through explicit, audited transitions. Order sets and an
/// advisory offline interaction checker are available on separate tabs.
class CpoeScreen extends StatefulWidget {
  final AppRepository repo;
  final void Function(String message) onToast;
  final void Function(String patientId) onOpenChart;
  final String actorId;
  final bool Function(String patientId) canWrite;

  const CpoeScreen({
    super.key,
    required this.repo,
    required this.onToast,
    required this.onOpenChart,
    required this.actorId,
    required this.canWrite,
  });

  @override
  State<CpoeScreen> createState() => _CpoeScreenState();
}

class _CpoeData {
  final List<MedicationOrderView> orders;
  final List<OrderSet> orderSets;
  final List<InteractionRule> rules;
  final List<Patient> patients;

  const _CpoeData({
    required this.orders, required this.orderSets,
    required this.rules, required this.patients,
  });

  static Future<_CpoeData> load(AppRepository repo) async {
    final values = await Future.wait([
      repo.medicationOrderViews(), repo.orderSets(),
      repo.interactionRules(), repo.patients(),
    ]);
    return _CpoeData(
      orders: values[0] as List<MedicationOrderView>,
      orderSets: values[1] as List<OrderSet>,
      rules: values[2] as List<InteractionRule>,
      patients: values[3] as List<Patient>,
    );
  }
}

class _CpoeScreenState extends State<CpoeScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late Future<_CpoeData> _future;
  Future<List<MedicationOrderEvent>>? _events;
  MedicationOrderView? _selected;
  List<InteractionRule>? _interactionHits;
  bool _busy = false;

  static const _transitions = <String, List<String>>{
    'pending': ['verified', 'cancelled'],
    'verified': ['active', 'cancelled', 'discontinued'],
    'active': ['completed', 'discontinued'],
  };

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    _future = _CpoeData.load(widget.repo);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() { _future = _CpoeData.load(widget.repo); });
    if (_selected != null) {
      setState(() { _events =
          widget.repo.medicationOrderEvents(_selected!.order.id); });
    }
  }

  Future<bool> _run(String success, String patientId,
      Future<void> Function() change) async {
    if (_busy) return false;
    if (patientId.isNotEmpty && !widget.canWrite(patientId)) {
      widget.onToast('Order changes are not permitted for this patient');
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
    return FutureBuilder<_CpoeData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError || snap.data == null) {
          return KEmptyState(
            icon: Icons.edit_note_outlined,
            title: 'Unable to load orders',
            message: '${snap.error ?? 'Unknown error'}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final data = snap.data!;
        final pending = data.orders.where((o) => o.order.status == 'pending').length;
        final active = data.orders.where((o) => o.order.isActive).length;
        final high = data.orders.where((o) =>
            !o.order.isTerminal &&
            (o.order.priority == 'stat' || o.order.priority == 'urgent')).length;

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
                      Text('Computerised physician order entry',
                          style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text('Structured medication orders · order sets · advisory interaction check',
                          style: KlonnText.subtitle),
                    ],
                  ),
                ),
                KButton('New order', icon: Icons.add, kind: KButtonKind.primary,
                    onTap: _busy ? null : () => _openOrder(data)),
              ],
            ),
            const SizedBox(height: 14),
            KStatStrip(stats: [
              KStat(label: 'Pending', value: '$pending',
                  detail: 'Awaiting verification', icon: Icons.pending_actions_outlined),
              KStat(label: 'Active', value: '$active',
                  detail: 'Sent to department', icon: Icons.medication_outlined),
              KStat(label: 'Urgent / STAT', value: '$high',
                  detail: 'Priority orders',
                  valueColor: high == 0 ? null : KlonnColors.red,
                  icon: Icons.priority_high_outlined),
              KStat(label: 'Order sets', value: '${data.orderSets.length}',
                  detail: 'Reusable protocols', icon: Icons.folder_copy_outlined),
            ]),
            const SizedBox(height: 16),
            TabBar(
              controller: _tabs,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: KlonnColors.ink2,
              unselectedLabelColor: KlonnColors.ink3,
              indicatorColor: KlonnColors.teal,
              tabs: [
                Tab(text: 'Orders (${data.orders.length})'),
                Tab(text: 'Order sets (${data.orderSets.length})'),
                Tab(text: 'Interactions (${data.rules.length})'),
              ],
            ),
            const SizedBox(height: 12),
            AnimatedBuilder(
              animation: _tabs,
              builder: (context, _) => switch (_tabs.index) {
                0 => _ordersTab(data),
                1 => _orderSetsTab(data),
                _ => _interactionsTab(data),
              },
            ),
          ],
        );
      },
    );
  }

  Widget _ordersTab(_CpoeData data) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KDataTable<MedicationOrderView>(
          key: const ValueKey<String>('cpoe-orders-table'),
          rows: data.orders,
          searchHint: 'Search patient, drug or indication…',
          onRowTap: (o) => setState(() {
            _selected = o;
            _events = widget.repo.medicationOrderEvents(o.order.id);
          }),
          trailingWidth: 60,
          emptyTitle: 'No medication orders',
          emptyMessage: 'Place an order to start an explicit, audited workflow.',
          columns: [
            KColumn<MedicationOrderView>(
              label: 'Patient', width: 1.1,
              value: (o) => o.patientLabel,
              cell: (o) => Text(o.patientLabel, overflow: TextOverflow.ellipsis),
            ),
            KColumn<MedicationOrderView>(
              label: 'Drug / sig', width: 1.4,
              value: (o) => '${o.order.drugName} ${o.order.sig}',
              cell: (o) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(o.order.drugName, overflow: TextOverflow.ellipsis),
                  Text(o.order.sig, style: KlonnText.muted,
                      overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            KColumn<MedicationOrderView>(
              label: 'Route', width: 0.7,
              value: (o) => o.order.route,
              cell: (o) => Text(o.order.route, overflow: TextOverflow.ellipsis),
            ),
            KColumn<MedicationOrderView>(
              label: 'Priority', width: 0.7,
              value: (o) => o.order.priority,
              filterKey: 'priority', filterOptionsLabel: 'Priority',
              cell: (o) => KStatus(o.order.priority,
                  tone: o.order.priority == 'routine'
                      ? KTone.neutral : KTone.warning),
            ),
            KColumn<MedicationOrderView>(
              label: 'Status', width: 0.8,
              value: (o) => o.order.status,
              filterKey: 'status', filterOptionsLabel: 'Status',
              cell: (o) => KStatus(o.order.status, tone: _statusTone(o.order.status)),
            ),
          ],
          trailingActions: (o) => PopupMenuButton<String>(
            tooltip: 'Order actions',
            enabled: !_busy,
            onSelected: (value) {
              if (value == 'history') {
                setState(() {
                  _selected = o;
                  _events = widget.repo.medicationOrderEvents(o.order.id);
                });
              } else {
                _transition(o, value);
              }
            },
            itemBuilder: (context) => [
              for (final next in _transitions[o.order.status] ?? const <String>[])
                PopupMenuItem<String>(value: next, child: Text(_actionLabel(next))),
              const PopupMenuItem<String>(
                  value: 'history', child: Text('Order history')),
            ],
          ),
        ),
        if (_selected != null) ...[
          const SizedBox(height: 12),
          _historyPanel(),
        ],
      ],
    );
  }

  Widget _historyPanel() {
    final selected = _selected!;
    return KPanel(
      title: 'Order history · ${selected.order.drugName}',
      caption: '${selected.patientLabel} · ${selected.order.sig}',
      action: KButton('Open chart', icon: Icons.person_outline,
          onTap: () => widget.onOpenChart(selected.order.patientId)),
      child: FutureBuilder<List<MedicationOrderEvent>>(
        future: _events,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const SizedBox(height: 40, child: Center(child: CircularProgressIndicator()));
          }
          if (snap.hasError || snap.data == null) {
            return Text('Unable to load history: ${snap.error}', style: KlonnText.muted);
          }
          final events = snap.data!;
          if (events.isEmpty) {
            return const Text('No order events recorded.', style: KlonnText.muted);
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final e in events.take(12))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      SizedBox(width: 90, child: Text(_date(e.occurredAt), style: KlonnText.muted)),
                      SizedBox(width: 110, child: KStatus(e.toStatus, tone: _statusTone(e.toStatus))),
                      Expanded(child: Text(
                        '${e.actor} · ${e.reason}', overflow: TextOverflow.ellipsis)),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _orderSetsTab(_CpoeData data) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KDataTable<OrderSet>(
          key: const ValueKey<String>('cpoe-order-sets-table'),
          rows: data.orderSets,
          searchHint: 'Search code, name or category…',
          trailingWidth: 60,
          emptyTitle: 'No order sets',
          emptyMessage: 'Define reusable protocols for common presentations.',
          columns: [
            KColumn<OrderSet>(label: 'Code', width: 0.7,
              value: (s) => s.code, cell: (s) => Text(s.code, overflow: TextOverflow.ellipsis)),
            KColumn<OrderSet>(label: 'Name', width: 1.4,
              value: (s) => s.name, cell: (s) => Text(s.name, overflow: TextOverflow.ellipsis)),
            KColumn<OrderSet>(label: 'Category', width: 0.9,
              value: (s) => s.category,
              filterKey: 'category', filterOptionsLabel: 'Category',
              cell: (s) => Text(s.category, overflow: TextOverflow.ellipsis)),
            KColumn<OrderSet>(label: 'Created by', width: 0.9,
              value: (s) => s.createdBy,
              cell: (s) => Text(s.createdBy, overflow: TextOverflow.ellipsis)),
          ],
        ),
        const SizedBox(height: 12),
        KButton('Create order set', icon: Icons.add,
            onTap: _busy ? null : _openOrderSet),
      ],
    );
  }

  Widget _interactionsTab(_CpoeData data) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KPanel(
          title: 'Advisory interaction check',
          caption: 'Offline, bounded catalogue — guidance only, never blocks an order',
          child: Text(
            'Select two or more drugs from the current formulary to check the '
            'local interaction catalogue. A match is presented as guidance; '
            'the prescriber remains responsible for the final decision.',
            style: KlonnText.muted,
          ),
        ),
        const SizedBox(height: 12),
        KDataTable<InteractionRule>(
          key: const ValueKey<String>('cpoe-interactions-table'),
          rows: _interactionHits ?? data.rules,
          searchHint: 'Search drug pair or severity…',
          trailingWidth: 60,
          emptyTitle: 'No interactions catalogue',
          emptyMessage: 'Add a rule to enable advisory checking.',
          columns: [
            KColumn<InteractionRule>(label: 'Drug A', width: 1,
              value: (r) => r.drugA, cell: (r) => Text(r.drugA, overflow: TextOverflow.ellipsis)),
            KColumn<InteractionRule>(label: 'Drug B', width: 1,
              value: (r) => r.drugB, cell: (r) => Text(r.drugB, overflow: TextOverflow.ellipsis)),
            KColumn<InteractionRule>(label: 'Severity', width: 0.8,
              value: (r) => r.severity,
              filterKey: 'severity', filterOptionsLabel: 'Severity',
              cell: (r) => KStatus(r.severity,
                  tone: r.severity == 'severe' ? KTone.critical : KTone.warning)),
            KColumn<InteractionRule>(label: 'Guidance', width: 1.5,
              value: (r) => r.recommendation,
              cell: (r) => Text(r.recommendation.isEmpty ? r.description : r.recommendation,
                  overflow: TextOverflow.ellipsis)),
          ],
          toolbarActions: [
            KButton('Check current drugs', icon: Icons.screen_search_desktop_outlined,
                onTap: _busy ? null : () => _checkInteractions(data)),
          ],
        ),
      ],
    );
  }

  Future<void> _checkInteractions(_CpoeData data) async {
    final activeDrugs = data.orders
        .where((o) => !o.order.isTerminal)
        .map((o) => o.order.drugName)
        .toList();
    final hits = (await testerSafe(() => widget.repo.checkInteractions(activeDrugs)));
    if (!mounted) return;
    setState(() => _interactionHits = hits);
    widget.onToast(hits.isEmpty
        ? 'No catalogue interactions found for current drugs'
        : '${hits.length} interaction guidance item(s) found');
  }

  Future<T> testerSafe<T>(Future<T> Function() fn) async {
    // Kept as an explicit seam so widget tests can await repository work.
    return fn();
  }

  Future<void> _transition(MedicationOrderView o, String next) async {
    final reasonController = TextEditingController();
    final needsReason = next == 'discontinued' || next == 'cancelled';
    if (needsReason) {
      final ok = await _formDialog(
        title: '${_actionLabel(next)} order',
        subtitle: '${o.order.drugName} · ${o.patientLabel} · ${o.order.sig}',
        children: (_) => [_field('Reason', reasonController)],
        validate: () => reasonController.text.trim().isEmpty
            ? 'A reason is required' : null,
        actionLabel: _actionLabel(next),
      );
      if (!ok) return;
    }
    await _run('Order $next', o.order.patientId, () async {
      switch (next) {
        case 'verified':
          return widget.repo.verifyMedicationOrder(o.order.id, actor: widget.actorId);
        case 'active':
          return widget.repo.activateMedicationOrder(o.order.id, actor: widget.actorId);
        case 'completed':
          return widget.repo.completeMedicationOrder(o.order.id, actor: widget.actorId);
        case 'discontinued':
          return widget.repo.discontinueMedicationOrder(
            o.order.id, reason: reasonController.text, actor: widget.actorId);
        case 'cancelled':
          return widget.repo.cancelMedicationOrder(
            o.order.id, reason: reasonController.text, actor: widget.actorId);
      }
    });
  }

  Future<void> _openOrder(_CpoeData data) async {
    Patient? patient;
    final drug = TextEditingController();
    final dose = TextEditingController();
    final route = TextEditingController(text: 'oral');
    final freq = TextEditingController();
    final duration = TextEditingController(text: '0');
    final indication = TextEditingController();
    var priority = 'routine';
    final ok = await _formDialog(
      title: 'New medication order',
      subtitle: 'Structured dose, route, frequency and duration. Interaction check is advisory.',
      children: (setDialogState) => [
        DropdownButtonFormField<Patient>(
          key: const ValueKey<String>('cpoe-order-patient'),
          initialValue: patient, isExpanded: true,
          decoration: const InputDecoration(labelText: 'Patient', isDense: true),
          items: [for (final p in data.patients)
            DropdownMenuItem<Patient>(value: p,
              child: Text('${p.fullName} · ${p.mrn}', overflow: TextOverflow.ellipsis))],
          onChanged: (v) => setDialogState(() => patient = v),
        ),
        const SizedBox(height: 10),
        _field('Drug', drug),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _field('Dose', dose)),
          const SizedBox(width: 8),
          Expanded(child: _field('Route', route)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _field('Frequency', freq)),
          const SizedBox(width: 8),
          Expanded(child: _field('Duration (days)', duration,
              type: TextInputType.number)),
        ]),
        const SizedBox(height: 10),
        _field('Indication', indication),
        const SizedBox(height: 10),
        DropdownButtonFormField<String>(
          key: const ValueKey<String>('cpoe-order-priority'),
          initialValue: priority, isExpanded: true,
          decoration: const InputDecoration(labelText: 'Priority', isDense: true),
          items: const [
            DropdownMenuItem(value: 'routine', child: Text('routine')),
            DropdownMenuItem(value: 'urgent', child: Text('urgent')),
            DropdownMenuItem(value: 'stat', child: Text('STAT')),
          ],
          onChanged: (v) => setDialogState(() => priority = v ?? 'routine'),
        ),
      ],
      validate: () {
        if (patient == null) return 'Select a patient';
        if (drug.text.trim().isEmpty || dose.text.trim().isEmpty ||
            route.text.trim().isEmpty) { return 'Drug, dose and route are required'; }
        if (int.tryParse(duration.text.trim()) == null) { return 'Duration must be a number'; }
        return null;
      },
      actionLabel: 'Place order',
    );
    if (!ok || patient == null) return;
    await _run('Medication order placed', patient!.id, () => widget.repo.createMedicationOrder(
      patientId: patient!.id, drugName: drug.text, dose: dose.text,
      route: route.text, frequency: freq.text,
      durationDays: int.parse(duration.text.trim()),
      indication: indication.text, priority: priority,
      actor: widget.actorId,
    ));
  }

  Future<void> _openOrderSet() async {
    final code = TextEditingController();
    final name = TextEditingController();
    final category = TextEditingController(text: 'general');
    final ok = await _formDialog(
      title: 'Create order set',
      subtitle: 'A reusable protocol code, unique on this workstation.',
      children: (_) => [
        _field('Code', code), const SizedBox(height: 10),
        _field('Name', name), const SizedBox(height: 10),
        _field('Category', category),
      ],
      validate: () => code.text.trim().isEmpty || name.text.trim().isEmpty
          ? 'A code and name are required' : null,
      actionLabel: 'Create',
    );
    if (!ok) return;
    await _run('Order set created', '', () => widget.repo.createOrderSet(
      code: code.text, name: name.text, category: category.text,
      actor: widget.actorId,
    ));
  }

  Future<bool> _formDialog({
    required String title,
    required String subtitle,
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
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(subtitle, style: KlonnText.muted),
                  const SizedBox(height: 12),
                  ...children(setDialogState),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel')),
            TextButton(
              onPressed: () {
                final error = validate();
                if (error != null) { widget.onToast(error); return; }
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

  static Widget _field(String label, TextEditingController controller,
          {TextInputType? type}) =>
      TextFormField(controller: controller, keyboardType: type,
          decoration: InputDecoration(labelText: label, isDense: true));

  String _actionLabel(String next) => switch (next) {
        'verified' => 'Verify',
        'active' => 'Activate',
        'completed' => 'Complete',
        'discontinued' => 'Discontinue',
        'cancelled' => 'Cancel',
        _ => next,
      };

  KTone _statusTone(String status) => switch (status) {
        'active' => KTone.positive,
        'pending' || 'verified' => KTone.warning,
        'completed' => KTone.neutral,
        _ => KTone.critical,
      };

  static String _date(String? value) {
    if (value == null || value.isEmpty) return '—';
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return value;
    final d = parsed.toLocal();
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }
}

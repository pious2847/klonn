import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/app_repository.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';

/// Pharmacy worklist. Stock is dispensed FEFO from a specific batch; every
/// movement is attributed and appended to the stock-event ledger. Controlled
/// drugs require a witness and write to the controlled-drug register.
class PharmacyScreen extends StatefulWidget {
  final AppRepository repo;
  final void Function(String message) onToast;
  final void Function(String patientId) onOpenChart;
  final String actorId;
  final bool Function(String patientId) canWrite;
  final bool Function() canManageStock;

  const PharmacyScreen({
    super.key,
    required this.repo,
    required this.onToast,
    required this.onOpenChart,
    required this.actorId,
    required this.canWrite,
    required this.canManageStock,
  });

  @override
  State<PharmacyScreen> createState() => _PharmacyScreenState();
}

class _PharmacyData {
  final List<StockView> stock;
  final List<FormularyItem> formulary;
  final List<DispensationView> dispensations;
  final List<ControlledDrugEntry> controlled;
  final List<GoodsReceipt> receipts;
  final List<Patient> patients;

  const _PharmacyData({
    required this.stock,
    required this.formulary,
    required this.dispensations,
    required this.controlled,
    required this.receipts,
    required this.patients,
  });

  static Future<_PharmacyData> load(AppRepository repo) async {
    final values = await Future.wait([
      repo.stockViews(),
      repo.formularyItems(),
      repo.dispensationViews(),
      repo.controlledDrugRegister(),
      repo.goodsReceipts(),
      repo.patients(),
    ]);
    return _PharmacyData(
      stock: values[0] as List<StockView>,
      formulary: values[1] as List<FormularyItem>,
      dispensations: values[2] as List<DispensationView>,
      controlled: values[3] as List<ControlledDrugEntry>,
      receipts: values[4] as List<GoodsReceipt>,
      patients: values[5] as List<Patient>,
    );
  }

  String drugLabel(String id) {
    final rows = formulary.where((f) => f.id == id).toList();
    return rows.isEmpty ? id : rows.first.label;
  }
}

class _PharmacyScreenState extends State<PharmacyScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  late Future<_PharmacyData> _future;
  Future<List<StockEvent>>? _events;
  StockView? _selected;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this);
    _future = _PharmacyData.load(widget.repo);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    setState(() => _future = _PharmacyData.load(widget.repo));
    if (_selected != null) {
      setState(() => _events = widget.repo.stockEvents(_selected!.batch.id));
    }
  }

  Future<bool> _run(
    String success,
    String patientId,
    Future<void> Function() change,
  ) async {
    if (_busy) return false;
    if (patientId.isNotEmpty && !widget.canWrite(patientId)) {
      widget.onToast('Pharmacy changes are not permitted for this patient');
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
    return FutureBuilder<_PharmacyData>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError || snap.data == null) {
          return KEmptyState(
            icon: Icons.local_pharmacy_outlined,
            title: 'Unable to load the pharmacy',
            message: '${snap.error ?? 'Unknown error'}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final data = snap.data!;
        final usable = data.stock.where((s) => s.batch.isUsable && !s.batch.isExpired).length;
        final quarantined = data.stock.where((s) => s.batch.status == 'quarantined').length;
        final expiring = data.stock.where((s) => _withinDays(s.batch.expiryDate, 90)).length;
        final low = data.formulary.where((f) => !data.stock.any((s) =>
            s.batch.formularyId == f.id && s.batch.isUsable && !s.batch.isExpired)).length;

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
                      Text('Pharmacy & formulary', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text(
                        'FEFO batch dispensing · controlled-drug register · local stock ledger',
                        style: KlonnText.subtitle,
                      ),
                    ],
                  ),
                ),
                KButton('Receive stock', icon: Icons.inventory_2_outlined,
                    onTap: _busy || !widget.canManageStock()
                        ? null
                        : () => _openReceive(data)),
                const SizedBox(width: 8),
                KButton('Dispense', icon: Icons.medication_outlined,
                    kind: KButtonKind.primary,
                    onTap: _busy ? null : () => _openDispense(data)),
              ],
            ),
            const SizedBox(height: 14),
            KStatStrip(
              stats: [
                KStat(label: 'Usable batches', value: '$usable',
                    detail: 'Available and unexpired', icon: Icons.inventory_2_outlined),
                KStat(label: 'Expiring ≤ 90d', value: '$expiring',
                    detail: 'FEFO priority',
                    valueColor: expiring == 0 ? null : KlonnColors.gold,
                    icon: Icons.schedule_outlined),
                KStat(label: 'Quarantined', value: '$quarantined',
                    detail: 'Retained, not deleted',
                    valueColor: quarantined == 0 ? null : KlonnColors.red,
                    icon: Icons.report_problem_outlined),
                KStat(label: 'No stock', value: '$low',
                    detail: 'Formulary items to reorder', icon: Icons.add_alert_outlined),
              ],
            ),
            const SizedBox(height: 16),
            TabBar(
              controller: _tabs,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: KlonnColors.ink2,
              unselectedLabelColor: KlonnColors.ink3,
              indicatorColor: KlonnColors.teal,
              tabs: [
                Tab(text: 'Stock (${data.stock.length})'),
                Tab(text: 'Formulary (${data.formulary.length})'),
                Tab(text: 'Dispensed (${data.dispensations.length})'),
                Tab(text: 'Controlled (${data.controlled.length})'),
              ],
            ),
            const SizedBox(height: 12),
            AnimatedBuilder(
              animation: _tabs,
              builder: (context, _) => switch (_tabs.index) {
                0 => _stockTable(data),
                1 => _formularyTable(data),
                2 => _dispenseTable(data),
                _ => _controlledTable(data),
              },
            ),
          ],
        );
      },
    );
  }

  Widget _stockTable(_PharmacyData data) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KDataTable<StockView>(
      key: const ValueKey<String>('pharmacy-stock-table'),
      rows: data.stock,
      searchHint: 'Search drug, batch or location…',
      onRowTap: (s) => setState(() {
        _selected = s;
        _events = widget.repo.stockEvents(s.batch.id);
      }),
      trailingWidth: 250,
      emptyTitle: 'No stock batches',
      emptyMessage: 'Receive stock to start a FEFO batch ledger.',
      columns: [
        KColumn<StockView>(
          label: 'Drug', width: 1.3,
          value: (s) => s.drugLabel,
          cell: (s) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.drugName, overflow: TextOverflow.ellipsis),
              Text(s.drugCode, style: KlonnText.muted, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
        KColumn<StockView>(
          label: 'Batch', width: 0.9,
          value: (s) => s.batch.batchNumber,
          cell: (s) => Text(s.batch.batchNumber, overflow: TextOverflow.ellipsis),
        ),
        KColumn<StockView>(
          label: 'Expiry', width: 0.8,
          value: (s) => s.batch.expiryDate,
          cell: (s) => Text(s.batch.expiryDate,
              style: TextStyle(color: s.batch.isExpired ? KlonnColors.red : null),
              overflow: TextOverflow.ellipsis),
        ),
        KColumn<StockView>(
          label: 'On hand', width: 0.7, numeric: true,
          value: (s) => '${s.batch.quantityOnHand}',
          cell: (s) => Text('${s.batch.quantityOnHand} ${s.batch.unitCost == 0 ? '' : ''}'),
        ),
        KColumn<StockView>(
          label: 'Status', width: 0.8,
          value: (s) => s.batch.status,
          filterKey: 'stock', filterOptionsLabel: 'Status',
          cell: (s) => KStatus(_stockLabel(s.batch), tone: _stockTone(s.batch)),
        ),
      ],
      trailingActions: (s) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          KButton('Dispense', onTap: s.batch.isUsable && !s.batch.isExpired
              ? () => _openDispense(data, batch: s) : null),
          const SizedBox(width: 6),
          KButton('Adjust', onTap: widget.canManageStock()
              ? () => _openAdjust(s) : null),
          const SizedBox(width: 6),
          KIconButton(icon: Icons.report_problem_outlined, tooltip: 'Quarantine',
              onTap: widget.canManageStock() && s.batch.status != 'quarantined'
                  ? () => _openQuarantine(s) : () {}),
        ],
      ),
        ),
        if (_selected != null) ...[
          const SizedBox(height: 12),
          _stockHistory(),
        ],
      ],
    );
  }

  Widget _stockHistory() {
    final selected = _selected!;
    return KPanel(
      title: 'Stock ledger · ${selected.batch.batchNumber}',
      caption: '${selected.drugName} · ${selected.batch.quantityOnHand} on hand',
      child: FutureBuilder<List<StockEvent>>(
        future: _events,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const SizedBox(height: 40, child: Center(child: CircularProgressIndicator()));
          }
          if (snap.hasError || snap.data == null) {
            return Text('Unable to load movements: ${snap.error}', style: KlonnText.muted);
          }
          final events = snap.data!;
          if (events.isEmpty) {
            return const Text('No movements recorded for this batch.', style: KlonnText.muted);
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
                      SizedBox(width: 90, child: KStatus(e.eventType,
                          tone: e.eventType == 'dispensed'
                              ? KTone.neutral
                              : e.eventType == 'quarantined'
                                  ? KTone.critical
                                  : KTone.positive)),
                      Expanded(child: Text(
                        '${e.quantityBefore} → ${e.quantityAfter} · ${e.reason}',
                        overflow: TextOverflow.ellipsis)),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _formularyTable(_PharmacyData data) {
    return KDataTable<FormularyItem>(
      key: const ValueKey<String>('pharmacy-formulary-table'),
      rows: data.formulary,
      searchHint: 'Search code, name or category…',
      trailingWidth: 60,
      emptyTitle: 'Empty formulary',
      emptyMessage: 'Add a formulary item before receiving stock.',
      columns: [
        KColumn<FormularyItem>(
          label: 'Code', width: 0.7,
          value: (f) => f.code, cell: (f) => Text(f.code, overflow: TextOverflow.ellipsis),
        ),
        KColumn<FormularyItem>(
          label: 'Item', width: 1.4,
          value: (f) => f.label,
          cell: (f) => Text(f.label, overflow: TextOverflow.ellipsis),
        ),
        KColumn<FormularyItem>(
          label: 'Form / route', width: 0.9,
          value: (f) => '${f.form} ${f.route}',
          cell: (f) => Text('${f.form} · ${f.route}', overflow: TextOverflow.ellipsis),
        ),
        KColumn<FormularyItem>(
          label: 'Category', width: 0.8,
          value: (f) => f.category,
          filterKey: 'category', filterOptionsLabel: 'Category',
          cell: (f) => Text(f.category, overflow: TextOverflow.ellipsis),
        ),
        KColumn<FormularyItem>(
          label: 'Flags', width: 0.8,
          value: (f) => f.controlled ? 'controlled' : 'standard',
          cell: (f) => f.controlled
              ? const KStatus('controlled', tone: KTone.warning)
              : const KStatus('standard', tone: KTone.neutral),
        ),
      ],
      toolbarActions: widget.canManageStock()
          ? [KButton('Add item', icon: Icons.add, onTap: _busy ? null : _openFormulary)]
          : null,
    );
  }

  Widget _dispenseTable(_PharmacyData data) {
    return KDataTable<DispensationView>(
      key: const ValueKey<String>('pharmacy-dispense-table'),
      rows: data.dispensations,
      searchHint: 'Search patient, drug or prescriber…',
      onRowTap: (d) => widget.onOpenChart(d.dispensation.patientId),
      trailingWidth: 40,
      emptyTitle: 'No dispensations',
      emptyMessage: 'Dispensed drugs and their batch provenance appear here.',
      columns: [
        KColumn<DispensationView>(
          label: 'Patient', width: 1.2,
          value: (d) => d.patientLabel,
          cell: (d) => Text(d.patientLabel, overflow: TextOverflow.ellipsis),
        ),
        KColumn<DispensationView>(
          label: 'Drug', width: 1.3,
          value: (d) => d.drugName,
          cell: (d) => Text(d.drugName, overflow: TextOverflow.ellipsis),
        ),
        KColumn<DispensationView>(
          label: 'Qty', width: 0.5, numeric: true,
          value: (d) => '${d.dispensation.quantity}',
          cell: (d) => Text('${d.dispensation.quantity}'),
        ),
        KColumn<DispensationView>(
          label: 'Route', width: 0.7,
          value: (d) => d.dispensation.route,
          cell: (d) => Text(d.dispensation.route, overflow: TextOverflow.ellipsis),
        ),
        KColumn<DispensationView>(
          label: 'Prescriber', width: 0.9,
          value: (d) => d.dispensation.prescriber,
          cell: (d) => Text(d.dispensation.prescriber.isEmpty ? '—' : d.dispensation.prescriber,
              overflow: TextOverflow.ellipsis),
        ),
        KColumn<DispensationView>(
          label: 'When', width: 0.9,
          value: (d) => d.dispensation.dispensedAt,
          cell: (d) => Text(_date(d.dispensation.dispensedAt), overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }

  Widget _controlledTable(_PharmacyData data) {
    return KDataTable<ControlledDrugEntry>(
      key: const ValueKey<String>('pharmacy-controlled-table'),
      rows: data.controlled,
      searchHint: 'Search drug, patient or prescriber…',
      trailingWidth: 40,
      emptyTitle: 'No controlled-drug entries',
      emptyMessage: 'Controlled dispensates are recorded here with a witness.',
      columns: [
        KColumn<ControlledDrugEntry>(
          label: 'Drug', width: 1.2,
          value: (e) => data.drugLabel(e.formularyId),
          cell: (e) => Text(data.drugLabel(e.formularyId), overflow: TextOverflow.ellipsis),
        ),
        KColumn<ControlledDrugEntry>(
          label: 'Patient', width: 1,
          value: (e) => e.patientId,
          cell: (e) => Text(e.patientId, overflow: TextOverflow.ellipsis),
        ),
        KColumn<ControlledDrugEntry>(
          label: 'Qty', width: 0.5, numeric: true,
          value: (e) => '$e.quantity', cell: (e) => Text('$e.quantity'),
        ),
        KColumn<ControlledDrugEntry>(
          label: 'Prescriber', width: 0.9,
          value: (e) => e.prescriber,
          cell: (e) => Text(e.prescriber, overflow: TextOverflow.ellipsis),
        ),
        KColumn<ControlledDrugEntry>(
          label: 'Witness', width: 0.9,
          value: (e) => e.witness,
          cell: (e) => Text(e.witness, overflow: TextOverflow.ellipsis),
        ),
        KColumn<ControlledDrugEntry>(
          label: 'When', width: 0.9,
          value: (e) => e.recordedAt,
          cell: (e) => Text(_date(e.recordedAt), overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }

  // ---- dialogs -----------------------------------------------------------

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

  static Widget _field(String label, TextEditingController controller,
          {TextInputType? type}) =>
      TextFormField(
        controller: controller,
        keyboardType: type,
        decoration: InputDecoration(labelText: label, isDense: true),
      );

  Future<void> _openFormulary() async {
    final code = TextEditingController();
    final name = TextEditingController();
    final strength = TextEditingController();
    final category = TextEditingController(text: 'general');
    var controlled = false;
    final ok = await _formDialog(
      title: 'Add a formulary item',
      subtitle: 'A code uniquely identifies the drug on this workstation.',
      children: (_) => [
        _field('Code', code),
        const SizedBox(height: 10),
        _field('Name', name),
        const SizedBox(height: 10),
        _field('Strength', strength),
        const SizedBox(height: 10),
        _field('Category', category),
        const SizedBox(height: 10),
        CheckboxListTile(
          value: controlled,
          onChanged: (v) => _setStateSafe(() => controlled = v ?? false),
          title: const Text('Controlled drug (requires witness)'),
          dense: true, contentPadding: EdgeInsets.zero,
        ),
      ],
      validate: () {
        if (code.text.trim().isEmpty || name.text.trim().isEmpty) {
          return 'A code and name are required';
        }
        return null;
      },
      actionLabel: 'Add item',
    );
    if (!ok) return;
    await _run('Formulary item added', '', () => widget.repo.addFormularyItem(
      code: code.text, name: name.text, strength: strength.text,
      category: category.text, controlled: controlled, actor: widget.actorId,
    ));
  }

  void _setStateSafe(void Function() fn) {
    if (mounted) setState(fn);
  }

  Future<void> _openReceive(_PharmacyData data) async {
    FormularyItem? drug;
    final batch = TextEditingController();
    final expiry = TextEditingController();
    final qty = TextEditingController(text: '10');
    final supplier = TextEditingController();
    final ok = await _formDialog(
      title: 'Receive stock',
      subtitle: 'Creates a GRN and a FEFO batch with an attributed stock event.',
      children: (setDialogState) => [
        DropdownButtonFormField<FormularyItem>(
          key: const ValueKey<String>('pharmacy-receive-drug'),
          initialValue: drug,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Drug', isDense: true),
          items: [
            for (final f in data.formulary.where((f) => f.isActive))
              DropdownMenuItem<FormularyItem>(
                value: f, child: Text(f.label, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setDialogState(() => drug = v),
        ),
        const SizedBox(height: 10),
        _field('Batch number', batch),
        const SizedBox(height: 10),
        _field('Expiry date (YYYY-MM-DD)', expiry),
        const SizedBox(height: 10),
        _field('Quantity', qty, type: TextInputType.number),
        const SizedBox(height: 10),
        _field('Supplier', supplier),
      ],
      validate: () {
        if (drug == null) return 'Select a drug';
        if (batch.text.trim().isEmpty) return 'A batch number is required';
        if (DateTime.tryParse(expiry.text.trim()) == null) return 'Enter a valid expiry date';
        if (int.tryParse(qty.text.trim()) == null || int.parse(qty.text.trim()) < 1) {
          return 'Quantity must be a positive whole number';
        }
        return null;
      },
      actionLabel: 'Receive',
    );
    if (!ok || drug == null) return;
    await _run('Stock received', '', () => widget.repo.receiveStock(
      formularyId: drug!.id,
      batchNumber: batch.text,
      expiryDate: expiry.text.trim(),
      quantity: int.parse(qty.text.trim()),
      supplier: supplier.text,
      actor: widget.actorId,
    ));
  }

  Future<void> _openDispense(_PharmacyData data, {StockView? batch}) async {
    Patient? patient;
    FormularyItem? drug = batch == null
        ? null
        : data.formulary.where((f) => f.id == batch.batch.formularyId).firstOrNull;
    final qty = TextEditingController(text: '1');
    final prescriber = TextEditingController();
    final witness = TextEditingController();
    var useBatch = batch;
    final ok = await _formDialog(
      title: 'Dispense a drug',
      subtitle: 'No batch selected means FEFO picks the earliest-expiry usable batch.',
      children: (setDialogState) => [
        DropdownButtonFormField<Patient>(
          key: const ValueKey<String>('pharmacy-dispense-patient'),
          initialValue: patient,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Patient', isDense: true),
          items: [
            for (final p in data.patients)
              DropdownMenuItem<Patient>(
                value: p, child: Text('${p.fullName} · ${p.mrn}', overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setDialogState(() => patient = v),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<FormularyItem>(
          key: const ValueKey<String>('pharmacy-dispense-drug'),
          initialValue: drug,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Drug', isDense: true),
          items: [
            for (final f in data.formulary.where((f) => f.isActive))
              DropdownMenuItem<FormularyItem>(
                value: f, child: Text(f.label, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setDialogState(() {
            drug = v;
            useBatch = null;
          }),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<StockView?>(
          key: const ValueKey<String>('pharmacy-dispense-batch'),
          initialValue: useBatch,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Batch (FEFO if blank)', isDense: true),
          items: [
            const DropdownMenuItem<StockView?>(value: null, child: Text('FEFO auto-select')),
            for (final s in data.stock.where((s) =>
                s.batch.isUsable && !s.batch.isExpired &&
                (drug == null || s.batch.formularyId == drug!.id)))
              DropdownMenuItem<StockView?>(
                value: s,
                child: Text('${s.batch.batchNumber} · exp ${s.batch.expiryDate} · ${s.batch.quantityOnHand}',
                    overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => setDialogState(() => useBatch = v),
        ),
        const SizedBox(height: 10),
        _field('Quantity', qty, type: TextInputType.number),
        const SizedBox(height: 10),
        _field('Prescriber', prescriber),
        if (drug?.controlled ?? false) ...[
          const SizedBox(height: 10),
          _field('Witness (controlled drug)', witness),
        ],
      ],
      validate: () {
        if (patient == null) return 'Select a patient';
        if (drug == null) return 'Select a drug';
        final n = int.tryParse(qty.text.trim());
        if (n == null || n < 1) return 'Quantity must be a positive whole number';
        if (drug!.controlled && witness.text.trim().isEmpty) {
          return 'A controlled drug needs a witness';
        }
        return null;
      },
      actionLabel: 'Dispense',
    );
    if (!ok || patient == null || drug == null) return;
    await _run('Drug dispensed', patient!.id, () => widget.repo.dispense(
      patientId: patient!.id,
      formularyId: drug!.id,
      quantity: int.parse(qty.text.trim()),
      stockBatchId: useBatch?.batch.id,
      prescriber: prescriber.text,
      witness: witness.text,
      actor: widget.actorId,
    ));
  }

  Future<void> _openAdjust(StockView s) async {
    final delta = TextEditingController();
    final reason = TextEditingController();
    final ok = await _formDialog(
      title: 'Adjust stock',
      subtitle: 'A signed correction is appended to the ledger; history is never edited.',
      children: (_) => [
        _field('Delta (e.g. -2 or 5)', delta, type: TextInputType.number),
        const SizedBox(height: 10),
        _field('Reason', reason),
      ],
      validate: () {
        if (int.tryParse(delta.text.trim()) == null || int.parse(delta.text.trim()) == 0) {
          return 'Enter a non-zero whole number';
        }
        if (reason.text.trim().isEmpty) return 'A reason is required';
        return null;
      },
      actionLabel: 'Adjust',
    );
    if (!ok) return;
    await _run('Stock adjusted', '', () => widget.repo.adjustStock(
      s.batch.id,
      delta: int.parse(delta.text.trim()),
      reason: reason.text,
      actor: widget.actorId,
    ));
  }

  Future<void> _openQuarantine(StockView s) async {
    final reason = TextEditingController();
    final ok = await _formDialog(
      title: 'Quarantine batch',
      subtitle: 'The batch is retained with its history and excluded from FEFO.',
      children: (_) => [_field('Reason', reason)],
      validate: () => reason.text.trim().isEmpty ? 'A reason is required' : null,
      actionLabel: 'Quarantine',
    );
    if (!ok) return;
    await _run('Batch quarantined', '', () => widget.repo.quarantineStock(
      s.batch.id, reason: reason.text, actor: widget.actorId,
    ));
  }

  String _stockLabel(StockBatch b) {
    if (b.status == 'quarantined') return 'quarantined';
    if (b.status == 'exhausted') return 'exhausted';
    if (b.isExpired) return 'expired';
    return 'available';
  }

  KTone _stockTone(StockBatch b) => switch (_stockLabel(b)) {
        'available' => KTone.positive,
        'quarantined' => KTone.critical,
        _ => KTone.warning,
      };

  static bool _withinDays(String date, int days) {
    final d = DateTime.tryParse(date);
    if (d == null) return false;
    final limit = DateTime.now().add(Duration(days: days));
    return !d.isBefore(DateTime.now()) && !d.isAfter(limit);
  }

  static String _date(String? value) {
    if (value == null || value.isEmpty) return '—';
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return value;
    final d = parsed.toLocal();
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }
}

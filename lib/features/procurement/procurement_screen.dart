import 'package:flutter/material.dart';

import '../../authz/authz_engine.dart';
import '../../authz/authz_models.dart';
import '../../data/organisation_repository.dart';
import '../../data/supply_repository.dart';
import '../../design/components.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/supply.dart';

/// Procurement worklist: requisition → approval → purchase order → receipt.
/// Approval is gated by the same authorization engine used for clinical work.
class ProcurementScreen extends StatefulWidget {
  final SupplyRepository repo;
  final void Function(String) onToast;

  ProcurementScreen({
    super.key,
    SupplyRepository? repo,
    this.onToast = _noop,
  }) : repo = repo ?? SupplyRepository();

  static void _noop(String _) {}

  @override
  State<ProcurementScreen> createState() => _ProcurementScreenState();
}

class _ProcurementScreenState extends State<ProcurementScreen> {
  List<PurchaseRequisition> _requisitions = const [];
  List<PurchaseOrder> _orders = const [];
  List<Supplier> _suppliers = const [];
  List<CostCentre> _costCentres = const [];
  List<JournalEntry> _journals = const [];
  Map<String, AuthzUser> _authzUsers = const {};
  final Map<String, List<Map<String, Object?>>> _items = {};
  String? _selectedId;
  String _actorId = 'EMP-00210';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await _loadData();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _loadData() async {
    await widget.repo.ensureSeed();
    final requisitions = await widget.repo.requisitions();
    final orders = await widget.repo.purchaseOrders();
    final suppliers = await widget.repo.suppliers();
    final costCentres = await widget.repo.costCentres();
    final journals = await widget.repo.journalEntries();
    final users = await OrganisationRepository().authzUsers();
    final items = <String, List<Map<String, Object?>>>{};
    for (final r in requisitions) {
      items[r.id] = await widget.repo.itemsFor(r.id);
    }
    if (!mounted) return;
    setState(() {
      _requisitions = requisitions;
      _orders = orders;
      _suppliers = suppliers;
      _costCentres = costCentres;
      _journals = journals;
      _authzUsers = users;
      _items.clear();
      _items.addAll(items);
      _selectedId ??= requisitions.isEmpty ? null : requisitions.first.id;
      if (!users.containsKey(_actorId) && users.isNotEmpty) {
        _actorId = users.keys.first;
      }
      _loading = false;
    });
  }

  bool get _canApprove {
    final user = _authzUsers[_actorId];
    if (user == null) return false;
    final engine = AuthzEngine(users: _authzUsers, patients: const {});
    return engine.evaluate(
      userId: _actorId,
      action: 'approveRequisition',
      ctx: AuthzContext(trustedDevice: true, mfa: true),
    ).allowed;
  }

  String _costCentreName(String? id) {
    for (final c in _costCentres) {
      if (c.id == id) return c.name;
    }
    return 'Unassigned';
  }

  String _supplierName(String? id) {
    for (final s in _suppliers) {
      if (s.id == id) return s.name;
    }
    return 'Unknown supplier';
  }

  Future<void> _decide(bool approve) async {
    final id = _selectedId;
    if (id == null) return;
    String reason = '';
    if (!approve) {
      final controller = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Reject requisition'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(
              labelText: 'Reason',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            autofocus: true,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            KButton('Reject', kind: KButtonKind.danger, onTap: () {
              Navigator.of(context).pop(true);
            }),
          ],
        ),
      );
      if (ok != true) return;
      reason = controller.text;
    }
    final error = await widget.repo.decideRequisition(
      id: id,
      approve: approve,
      actor: _actorId,
      reason: reason,
    );
    widget.onToast(error ?? (approve ? 'Requisition approved' : 'Requisition rejected'));
    await _loadData();
  }

  Future<void> _createOrder(PurchaseRequisition r) async {
    try {
      final id = await widget.repo.createPurchaseOrder(
        requisitionId: r.id,
        supplierId: _suppliers.first.id,
        actor: _actorId,
      );
      widget.onToast('Purchase order created · $id');
      await _loadData();
    } catch (e) {
      widget.onToast(e.toString().replaceFirst('StateError: ', ''));
    }
  }

  Future<void> _receive(PurchaseOrder order) async {
    final error = await widget.repo.receiveOrder(order.id, _actorId);
    widget.onToast(error ?? 'Goods received · journal posted');
    await _loadData();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return SizedBox(
          height: 200,
          child: Center(child: Text('Procurement unavailable: $_error')));
    }
    if (_loading) {
      return const SizedBox(
        height: 320,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    final selected = _requisitions
        .where((r) => r.id == _selectedId)
        .toList();
    final requisition = selected.isEmpty ? null : selected.first;
    final pending = _requisitions.where((r) => r.status == 'submitted').length;
    final ordered = _requisitions.where((r) => r.status == 'ordered').length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Finance & supply', style: KlonnText.cap),
                  const SizedBox(height: 6),
                  const Text('Procurement',
                      style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -0.4)),
                  const SizedBox(height: 4),
                  const Text('Requisition → approval → purchase order → receipt',
                      style: KlonnText.muted),
                ],
              ),
            ),
            KStatus(_canApprove ? 'Can approve' : 'Read only',
                tone: _canApprove ? KTone.positive : KTone.neutral),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Acting as', style: KlonnText.cap),
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: KlonnColors.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: KlonnColors.line),
                    ),
                    child: DropdownButton<String>(
                      value: _authzUsers.containsKey(_actorId) ? _actorId : null,
                      isExpanded: true,
                      underline: const SizedBox.shrink(),
                      items: [
                        for (final e in _authzUsers.entries)
                          DropdownMenuItem<String>(
                            value: e.key,
                            child: Text(e.value.employeeId ?? e.key),
                          ),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => _actorId = v);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        KStatStrip(stats: [
          KStat(label: 'Awaiting approval', value: '$pending', icon: Icons.pending_actions_outlined),
          KStat(label: 'Ordered', value: '$ordered', icon: Icons.shopping_cart_outlined),
          KStat(label: 'Purchase orders', value: '${_orders.length}', icon: Icons.receipt_long_outlined),
          KStat(label: 'Journal entries', value: '${_journals.length}', icon: Icons.account_balance_outlined),
          KStat(label: 'Suppliers', value: '${_suppliers.length}', icon: Icons.local_shipping_outlined),
        ]),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 4, child: _listPanel()),
            const SizedBox(width: 14),
            Expanded(flex: 5, child: _detailPanel(requisition)),
          ],
        ),
      ],
    );
  }

  Widget _listPanel() {
    return KPanel(
      title: 'Requisitions',
      caption: '${_requisitions.length} requests · ${_costCentres.length} cost centres',
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: SizedBox(
        height: 420,
        child: ListView(
          children: [
            for (final r in _requisitions)
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  color: r.id == _selectedId
                      ? KlonnColors.tealSoft
                      : KlonnColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: r.id == _selectedId
                        ? KlonnColors.teal.withValues(alpha: 0.35)
                        : KlonnColors.line,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _selectedId = r.id),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(r.title,
                                  style: const TextStyle(
                                      fontSize: 12.5, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 3),
                              Text('GH₵ ${r.estimatedCost.toStringAsFixed(2)} · ${_costCentreName(r.costCentreId)}',
                                  style: KlonnText.cap),
                            ],
                          ),
                        ),
                        KStatus(r.status,
                            tone: r.status == 'approved' || r.status == 'ordered'
                                ? KTone.positive
                                : r.status == 'rejected'
                                    ? KTone.critical
                                    : KTone.warning),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _detailPanel(PurchaseRequisition? r) {
    if (r == null) {
      return const KPanel(
          title: 'No requisition selected',
          child: SizedBox(height: 400, child: Center(child: Text('Choose a request.'))));
    }
    final items = _items[r.id] ?? const <Map<String, Object?>>[];
    final order = _orders.where((o) => o.requisitionId == r.id).toList();
    return KPanel(
      title: r.title,
      caption: '${_costCentreName(r.costCentreId)} · requested by ${r.requestedBy}',
      action: KStatus(r.status, tone: KTone.brand),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: SizedBox(
        height: 400,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(r.justification, style: KlonnText.muted),
              const SizedBox(height: 12),
              Text('Items · ${items.length}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              for (final item in items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    children: [
                      Expanded(child: Text(item['item_name'] as String,
                          style: const TextStyle(fontSize: 12))),
                      Text('${item['quantity']} × GH₵ ${(item['estimated_unit_cost'] as num).toStringAsFixed(2)}',
                          style: KlonnText.cap),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              const Divider(height: 1, color: KlonnColors.line),
              const SizedBox(height: 12),
              if (r.status == 'submitted' && _canApprove)
                Row(
                  children: [
                    KButton('Approve', kind: KButtonKind.primary,
                        icon: Icons.check_circle_outline,
                        onTap: () => _decide(true)),
                    const SizedBox(width: 8),
                    KButton('Reject', kind: KButtonKind.danger,
                        onTap: () => _decide(false)),
                  ],
                ),
              if (r.status == 'approved' && _canApprove)
                KButton('Create purchase order',
                    icon: Icons.shopping_cart_outlined,
                    onTap: () => _createOrder(r)),
              if (r.status == 'rejected' && r.rejectionReason != null)
                Text('Reason: ${r.rejectionReason}', style: KlonnText.muted),
              for (final o in order) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: KlonnColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: KlonnColors.line),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(o.poNumber,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            Text(_supplierName(o.supplierId), style: KlonnText.cap),
                          ],
                        ),
                      ),
                      KStatus(o.status, tone: KTone.info),
                      if (o.status == 'issued' && _canApprove) ...[
                        const SizedBox(width: 8),
                        KButton('Receive', icon: Icons.inventory_2_outlined,
                            onTap: () => _receive(o)),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

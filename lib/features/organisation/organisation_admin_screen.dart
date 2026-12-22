import 'package:flutter/material.dart';

import '../../authz/authz_engine.dart';
import '../../authz/authz_models.dart';
import '../../data/organisation_repository.dart';
import '../../design/components.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/organisation.dart';

/// Configuration surface for the organisation tree. Changes are gated by the
/// same governance policy that controls procurement approval.
class OrganisationAdminScreen extends StatefulWidget {
  final OrganisationRepository repo;
  final void Function(String) onToast;

  OrganisationAdminScreen({
    super.key,
    OrganisationRepository? repo,
    this.onToast = _noop,
  }) : repo = repo ?? OrganisationRepository();

  static void _noop(String _) {}

  @override
  State<OrganisationAdminScreen> createState() => _OrganisationAdminScreenState();
}

class _OrganisationAdminScreenState extends State<OrganisationAdminScreen> {
  List<Department> _departments = const [];
  List<Unit> _units = const [];
  Map<String, AuthzUser> _users = const {};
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
      await widget.repo.ensureSeed();
      final departments = await widget.repo.departments();
      final units = await widget.repo.units();
      final users = await widget.repo.authzUsers();
      if (!mounted) return;
      setState(() {
        _departments = departments;
        _units = units;
        _users = users;
        if (!users.containsKey(_actorId) && users.isNotEmpty) {
          _actorId = users.keys.first;
        }
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  bool get _canManage {
    final engine = AuthzEngine(users: _users, patients: const {});
    return engine.evaluate(
      userId: _actorId,
      action: 'manageOrganisation',
      ctx: AuthzContext(trustedDevice: true, mfa: true),
    ).allowed;
  }

  Future<void> _addDepartment() async {
    final code = TextEditingController();
    final name = TextEditingController();
    final division = TextEditingController(text: 'clinical');
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('New department'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: code, decoration: const InputDecoration(labelText: 'Code', isDense: true)),
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Name', isDense: true)),
            TextField(controller: division, decoration: const InputDecoration(labelText: 'Division', isDense: true)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          KButton('Create', kind: KButtonKind.primary, onTap: () => Navigator.pop(context, true)),
        ],
      ),
    );
    if (ok != true || code.text.trim().isEmpty || name.text.trim().isEmpty) return;
    await widget.repo.createDepartment(
      code: code.text.trim(),
      name: name.text.trim(),
      division: division.text.trim().isEmpty ? 'clinical' : division.text.trim(),
    );
    widget.onToast('Department created');
    await _load();
  }

  Future<void> _addUnit() async {
    if (_departments.isEmpty) return;
    final code = TextEditingController();
    final name = TextEditingController();
    final location = TextEditingController();
    String departmentId = _departments.first.id;
    String unitType = 'ward';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('New unit / ward'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: departmentId,
                decoration: const InputDecoration(labelText: 'Department', isDense: true),
                items: [
                  for (final d in _departments)
                    DropdownMenuItem<String>(value: d.id, child: Text(d.name)),
                ],
                onChanged: (v) => setDialogState(() => departmentId = v!),
              ),
              TextField(controller: code, decoration: const InputDecoration(labelText: 'Code', isDense: true)),
              TextField(controller: name, decoration: const InputDecoration(labelText: 'Name', isDense: true)),
              TextField(controller: location, decoration: const InputDecoration(labelText: 'Location', isDense: true)),
              DropdownButtonFormField<String>(
                initialValue: unitType,
                decoration: const InputDecoration(labelText: 'Type', isDense: true),
                items: const [
                  DropdownMenuItem(value: 'ward', child: Text('Ward')),
                  DropdownMenuItem(value: 'clinic', child: Text('Clinic')),
                  DropdownMenuItem(value: 'icu', child: Text('ICU')),
                  DropdownMenuItem(value: 'office', child: Text('Office')),
                ],
                onChanged: (v) => setDialogState(() => unitType = v!),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            KButton('Create', kind: KButtonKind.primary, onTap: () => Navigator.pop(context, true)),
          ],
        ),
      ),
    );
    if (ok != true || code.text.trim().isEmpty || name.text.trim().isEmpty) return;
    final error = await widget.repo.createUnit(
      departmentId: departmentId,
      code: code.text.trim(),
      name: name.text.trim(),
      unitType: unitType,
      location: location.text.trim().isEmpty ? null : location.text.trim(),
    );
    widget.onToast(error ?? 'Unit created');
    await _load();
  }

  Future<void> _editDepartment(Department d) async {
    final name = TextEditingController(text: d.name);
    final division = TextEditingController(text: d.division);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit department'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Name', isDense: true)),
            TextField(controller: division, decoration: const InputDecoration(labelText: 'Division', isDense: true)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          KButton('Save', kind: KButtonKind.primary, onTap: () => Navigator.pop(context, true)),
        ],
      ),
    );
    if (ok != true) return;
    final error = await widget.repo.updateDepartment(d.id,
        name: name.text, division: division.text);
    widget.onToast(error ?? 'Department updated');
    await _load();
  }

  Future<void> _editUnit(Unit u) async {
    final name = TextEditingController(text: u.name);
    final location = TextEditingController(text: u.location ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit unit'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Name', isDense: true)),
            TextField(controller: location, decoration: const InputDecoration(labelText: 'Location', isDense: true)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          KButton('Save', kind: KButtonKind.primary, onTap: () => Navigator.pop(context, true)),
        ],
      ),
    );
    if (ok != true) return;
    final error = await widget.repo.updateUnit(u.id,
        name: name.text, location: location.text);
    widget.onToast(error ?? 'Unit updated');
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final canManage = _canManage;
    if (_error != null) {
      return SizedBox(height: 200, child: Center(child: Text('Organisation unavailable: $_error')));
    }
    if (_loading) {
      return const SizedBox(height: 320, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Workforce', style: KlonnText.cap),
                  const SizedBox(height: 6),
                  const Text('Organisation setup',
                      style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -0.4)),
                  const SizedBox(height: 4),
                  const Text('Configure departments and wards for this facility', style: KlonnText.muted),
                ],
              ),
            ),
            DropdownButton<String>(
              value: _users.containsKey(_actorId) ? _actorId : null,
              items: [for (final e in _users.entries) DropdownMenuItem(value: e.key, child: Text(e.key))],
              onChanged: (v) {
                if (v == null) return;
                setState(() => _actorId = v);
              },
            ),
            const SizedBox(width: 8),
            KStatus(canManage ? 'Can configure' : 'Read only',
                tone: canManage ? KTone.positive : KTone.neutral),
          ],
        ),
        const SizedBox(height: 16),
        KStatStrip(stats: [
          KStat(label: 'Departments', value: '${_departments.length}', icon: Icons.account_tree_outlined),
          KStat(label: 'Units & wards', value: '${_units.length}', icon: Icons.king_bed_outlined),
        ]),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: KPanel(
                title: 'Departments',
                caption: '${_departments.length} configured',
                action: canManage
                    ? KIconButton(icon: Icons.add, tooltip: 'New department', onTap: _addDepartment)
                    : null,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: SizedBox(
                  height: 380,
                  child: ListView(
                    children: [
                      for (final d in _departments)
                        ListTile(
                          dense: true,
                          title: Text(d.name, style: const TextStyle(fontSize: 12.5)),
                          subtitle: Text('${d.code} · ${d.division}', style: KlonnText.cap),
                          trailing: canManage
                              ? KIconButton(icon: Icons.edit_outlined,
                                  tooltip: 'Edit ${d.name}',
                                  onTap: () => _editDepartment(d))
                              : null,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: KPanel(
                title: 'Units & wards',
                caption: '${_units.length} configured',
                action: canManage
                    ? KIconButton(icon: Icons.add, tooltip: 'New unit', onTap: _addUnit)
                    : null,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: SizedBox(
                  height: 380,
                  child: ListView(
                    children: [
                      for (final u in _units)
                        ListTile(
                          dense: true,
                          title: Text(u.name, style: const TextStyle(fontSize: 12.5)),
                          subtitle: Text('${u.code} · ${u.unitType}', style: KlonnText.cap),
                          trailing: canManage
                              ? KIconButton(icon: Icons.edit_outlined,
                                  tooltip: 'Edit ${u.name}',
                                  onTap: () => _editUnit(u))
                              : null,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../../authz/authz_engine.dart';
import '../../authz/authz_models.dart';
import '../../data/organisation_repository.dart';
import '../../design/components.dart';
import '../../design/klonn_tokens.dart';
import '../../design/org_glyphs.dart';
import '../../domain/organisation.dart';

/// Duty roster for one unit. Editing is gated by the same authorization engine
/// as clinical actions: an in-charge or an explicitly delegated nurse may edit,
/// a staff nurse may only read.
class RosterScreen extends StatefulWidget {
  final OrganisationRepository repo;

  RosterScreen({super.key, OrganisationRepository? repo})
      : repo = repo ?? OrganisationRepository();

  @override
  State<RosterScreen> createState() => _RosterScreenState();
}

class _RosterScreenState extends State<RosterScreen> {
  List<Unit> _units = const [];
  List<StaffingEntry> _team = const [];
  List<Map<String, Object?>> _shifts = const [];
  List<Map<String, Object?>> _assignments = const [];
  Map<String, AuthzUser> _authzUsers = const {};
  String? _unitId;
  String _actorId = 'EMP-00045';
  String? _rosterId;
  String? _periodDate;
  bool _canManage = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadUnits();
  }

  Future<void> _loadUnits() async {
    await widget.repo.ensureSeed();
    final units = await widget.repo.units();
    final wards = units.where((u) => u.unitType == 'ward').toList();
    final users = await widget.repo.authzUsers();
    if (!mounted) return;
    setState(() {
      _units = units;
      _authzUsers = users;
      _unitId ??= wards.isEmpty ? null : wards.first.id;
      if (!users.containsKey(_actorId) && users.isNotEmpty) {
        _actorId = users.keys.first;
      }
      _loading = false;
    });
    if (_unitId != null) await _loadUnit();
  }

  Future<void> _loadUnit() async {
    final unitId = _unitId;
    if (unitId == null) return;
    final team = await widget.repo.staffingForUnit(unitId);
    final roster = await widget.repo.rosterForUnit(unitId);
    final shifts = await widget.repo.shiftTemplates();
    final assignments = roster == null
        ? <Map<String, Object?>>[]
        : await widget.repo.shiftAssignments(roster['id'] as String);

    final scope = ScopeContext(
      orgId: OrganisationRepository.defaultOrgId,
      facilityId: OrganisationRepository.defaultFacilityId,
      unitId: unitId,
    );
    final engine = AuthzEngine(users: _authzUsers, patients: const {});
    final decision = engine.evaluate(
      userId: _actorId,
      action: 'writeShiftRoster',
      ctx: AuthzContext(
        purposeOfUse: 'administration',
        trustedDevice: true,
        mfa: true,
        scope: scope,
      ),
    );
    if (!mounted) return;
    setState(() {
      _team = team;
      _shifts = shifts;
      _assignments = assignments;
      _rosterId = roster?['id'] as String?;
      _periodDate = roster?['period_start'] as String?;
      _canManage = decision.allowed;
    });
  }

  List<DateTime> _days() {
    final start = DateTime.tryParse(_periodDate ?? '') ?? DateTime.now();
    return List.generate(7, (i) => DateTime(start.year, start.month, start.day + i));
  }

  String _nameFor(String employeeId) {
    for (final entry in _team) {
      if (entry.employee.id == employeeId) return entry.employee.fullName;
    }
    return employeeId;
  }

  Future<void> _assign(String shiftId, DateTime day) async {
    final rosterId = _rosterId;
    if (rosterId == null || !_canManage) return;
    final date =
        '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
    final chosen = await showDialog<StaffingEntry>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Assign to shift'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final entry in _team)
                ListTile(
                  dense: true,
                  leading: KAvatar(entry.employee.initials, size: 28),
                  title: Text(entry.employee.fullName, style: const TextStyle(fontSize: 12.5)),
                  subtitle: Text(entry.title, style: KlonnText.cap),
                  onTap: () => Navigator.of(context).pop(entry),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    if (chosen == null) return;
    await widget.repo.assignShift(
      rosterId: rosterId,
      employeeId: chosen.employee.id,
      shiftTemplateId: shiftId,
      date: date,
    );
    await _loadUnit();
  }

  Future<void> _unassign(String id) async {
    if (!_canManage) return;
    await widget.repo.unassignShift(id);
    await _loadUnit();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const SizedBox(
        height: 320,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    final unit = _units.where((u) => u.id == _unitId).toList();
    final unitName = unit.isEmpty ? 'No unit' : unit.first.name;
    final days = _days();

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
                  const Text('Duty roster',
                      style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -0.4)),
                  const SizedBox(height: 4),
                  Text('$unitName · week of ${days.first.day}/${days.first.month}/${days.first.year}',
                      style: KlonnText.muted),
                ],
              ),
            ),
            const KGlyph(KGlyphKind.rota, size: 22),
            const SizedBox(width: 8),
            KStatus(_canManage ? 'Can edit' : 'Read only',
                tone: _canManage ? KTone.positive : KTone.neutral),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _selector(
                label: 'Ward',
                value: _unitId ?? '',
                items: {for (final u in _units) u.id: u.name},
                onChanged: (v) {
                  setState(() => _unitId = v);
                  _loadUnit();
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _selector(
                label: 'Acting as',
                value: _actorId,
                items: {
                  for (final e in _authzUsers.entries)
                    e.key: e.value.employeeId ?? e.key,
                },
                onChanged: (v) {
                  setState(() => _actorId = v);
                  _loadUnit();
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        KPanel(
          title: 'Week view',
          caption: '${_assignments.length} assigned slots · ${_team.length} staff in unit',
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 116,
                      child: Text('Shift', style: KlonnText.cap),
                    ),
                    for (final day in days)
                      SizedBox(
                        width: 122,
                        child: Text(
                          '${_weekday(day)} ${day.day}/${day.month}',
                          style: KlonnText.cap,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final shift in _shifts)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 116,
                        height: 72,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 10, right: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(shift['name'] as String,
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 3),
                              Text(shift['code'] as String, style: KlonnText.cap),
                            ],
                          ),
                        ),
                      ),
                      for (final day in days)
                        SizedBox(
                          width: 122,
                          height: 72,
                          child: _cell(shift['id'] as String, day),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _cell(String shiftId, DateTime day) {
    final date =
        '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
    final inCell = _assignments
        .where((a) => a['shift_template_id'] == shiftId && a['assignment_date'] == date)
        .toList();
    return Container(
      margin: const EdgeInsets.all(3),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: KlonnColors.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: KlonnColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final a in inCell)
            Row(
              children: [
                Expanded(
                  child: Text(_nameFor(a['employee_id'] as String),
                      style: const TextStyle(fontSize: 10.5),
                      overflow: TextOverflow.ellipsis),
                ),
                if (_canManage)
                  InkWell(
                    onTap: () => _unassign(a['id'] as String),
                    child: const Icon(Icons.close, size: 11, color: KlonnColors.ink3),
                  ),
              ],
            ),
          if (_canManage && inCell.length < 3)
            InkWell(
              onTap: () => _assign(shiftId, day),
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Icon(Icons.add_circle_outline,
                    size: 14, color: KlonnColors.teal.withValues(alpha: 0.75)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _selector({
    required String label,
    required String value,
    required Map<String, String> items,
    required ValueChanged<String> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: KlonnText.cap),
        const SizedBox(height: 5),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: KlonnColors.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: KlonnColors.line),
          ),
          child: DropdownButton<String>(
            value: items.containsKey(value) ? value : null,
            isExpanded: true,
            underline: const SizedBox.shrink(),
            items: [
              for (final entry in items.entries)
                DropdownMenuItem<String>(value: entry.key, child: Text(entry.value)),
            ],
            onChanged: (v) => v == null ? null : onChanged(v),
          ),
        ),
      ],
    );
  }

  static String _weekday(DateTime d) => const [
        'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'
      ][d.weekday - 1];
}

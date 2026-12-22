import 'package:flutter/material.dart';

import '../../data/organisation_repository.dart';
import '../../design/components.dart';
import '../../design/klonn_tokens.dart';
import '../../design/org_glyphs.dart';
import '../../domain/organisation.dart';

/// The hospital organisation surface: facility → departments → units/wards →
/// the people who hold positions there. Everything shown comes from real rows.
class OrganisationScreen extends StatefulWidget {
  const OrganisationScreen({super.key});

  @override
  State<OrganisationScreen> createState() => _OrganisationScreenState();
}

class _OrganisationScreenState extends State<OrganisationScreen> {
  final OrganisationRepository _repo = OrganisationRepository();

  List<Department> _departments = const [];
  List<Unit> _units = const [];
  List<Position> _positions = const [];
  List<StaffingEntry> _staffing = const [];
  List<Map<String, Object?>> _shifts = const [];
  int _assignmentCount = 0;
  String? _selectedUnitId;
  final Set<String> _expanded = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _repo.ensureSeed();
    final departments = await _repo.departments();
    final units = await _repo.units();
    final positions = await _repo.positions();
    final shifts = await _repo.shiftTemplates();
    final count = await _repo.countActiveAssignments();
    final wards = units.where((u) => u.unitType == 'ward').toList();
    final selected = _selectedUnitId ??
        (wards.isEmpty ? null : wards.first.id);
    if (!mounted) return;
    setState(() {
      _departments = departments;
      _units = units;
      _positions = positions;
      _shifts = shifts;
      _assignmentCount = count;
      _selectedUnitId = selected;
      _expanded.addAll(departments.map((d) => d.id));
      _loading = false;
    });
    if (selected != null) await _selectUnit(selected);
  }

  Future<void> _selectUnit(String id) async {
    final staffing = await _repo.staffingForUnit(id);
    if (!mounted) return;
    setState(() {
      _selectedUnitId = id;
      _staffing = staffing;
    });
  }

  static String _clock(int minute) {
    final m = minute % 1440;
    return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const SizedBox(
        height: 360,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    final matches = _units.where((u) => u.id == _selectedUnitId).toList();
    final selectedUnit = matches.isEmpty ? null : matches.first;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Hospital organisation', style: KlonnText.cap),
                  const SizedBox(height: 6),
                  const Text('Organisation & workforce',
                      style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -0.4)),
                  const SizedBox(height: 4),
                  Text(
                    "St. Aidan's District Hospital · Main Campus · structure and reporting lines",
                    style: KlonnText.muted,
                  ),
                ],
              ),
            ),
            const KStatus('Live · local', tone: KTone.brand),
            const SizedBox(width: 8),
            KIconButton(
              icon: Icons.refresh_outlined,
              tooltip: 'Reload from local database',
              onTap: _load,
            ),
          ],
        ),
        const SizedBox(height: 18),
        KStatStrip(stats: [
          KStat(label: 'Departments', value: '${_departments.length}', icon: Icons.account_tree_outlined),
          KStat(label: 'Units & wards', value: '${_units.length}', icon: Icons.king_bed_outlined),
          KStat(label: 'Positions', value: '${_positions.length}', icon: Icons.badge_outlined),
          KStat(label: 'Active assignments', value: '$_assignmentCount', icon: Icons.group_outlined),
          KStat(label: 'Shift patterns', value: '${_shifts.length}', icon: Icons.schedule_outlined),
        ]),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 4, child: _structurePanel()),
            const SizedBox(width: 14),
            Expanded(flex: 5, child: _unitPanel(selectedUnit)),
          ],
        ),
      ],
    );
  }

  Widget _structurePanel() {
    return KPanel(
      title: 'Structure',
      caption: 'One facility · ${_departments.length} departments · ${_units.length} units',
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: SizedBox(
        height: 470,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _facilityTile(),
              const SizedBox(height: 10),
              for (final d in _departments) ...[
                _departmentTile(d),
                if (_expanded.contains(d.id))
                  for (final u in _units.where((u) => u.departmentId == d.id))
                    _unitTile(u),
                const SizedBox(height: 2),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _facilityTile() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: KlonnColors.surfaceHover,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: KlonnColors.line),
      ),
      child: Row(
        children: [
          const KGlyph(KGlyphKind.hospital, size: 22),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Main Campus', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                SizedBox(height: 2),
                Text('Facility · org-1', style: KlonnText.cap),
              ],
            ),
          ),
          KStatus('Active', tone: KTone.positive),
        ],
      ),
    );
  }

  Widget _departmentTile(Department d) {
    final open = _expanded.contains(d.id);
    final count = _units.where((u) => u.departmentId == d.id).length;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => setState(() {
          if (open) {
            _expanded.remove(d.id);
          } else {
            _expanded.add(d.id);
          }
        }),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Row(
            children: [
              KGlyph(KGlyphKind.department, size: 18,
                  color: open ? KlonnColors.tealDark : KlonnColors.ink3),
              const SizedBox(width: 9),
              Expanded(
                child: Text(d.name,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
              ),
              Text('$count', style: KlonnText.cap),
              const SizedBox(width: 6),
              Icon(open ? Icons.expand_more : Icons.chevron_right,
                  size: 15, color: KlonnColors.ink3),
            ],
          ),
        ),
      ),
    );
  }

  Widget _unitTile(Unit u) {
    final selected = u.id == _selectedUnitId;
    return Padding(
      padding: const EdgeInsets.only(left: 22),
      child: Stack(
        children: [
          Positioned(
            left: 2,
            top: 0,
            bottom: 0,
            child: Container(width: 1, color: KlonnColors.line),
          ),
          Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _selectUnit(u.id),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                margin: const EdgeInsets.only(left: 12, top: 1, bottom: 1),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                decoration: BoxDecoration(
                  color: selected ? KlonnColors.tealSoft : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: selected ? KlonnColors.teal.withValues(alpha: 0.35) : Colors.transparent,
                  ),
                ),
                child: Row(
                  children: [
                    KGlyph(KGlyphKind.ward, size: 17,
                        color: selected ? KlonnColors.tealDark : KlonnColors.ink2),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(u.name,
                              style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                                  color: selected ? KlonnColors.tealDark : KlonnColors.ink)),
                          if (u.location != null && u.location!.isNotEmpty)
                            Text(u.location!, style: KlonnText.cap),
                        ],
                      ),
                    ),
                    Text(u.code, style: KlonnText.cap),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _unitPanel(Unit? unit) {
    if (unit == null) {
      return const KPanel(
        title: 'No unit selected',
        child: SizedBox(height: 440, child: Center(child: Text('Choose a unit from the structure.'))),
      );
    }
    return KPanel(
      title: unit.name,
      caption: unit.location ?? 'No location recorded',
      action: KStatus(unit.status == 'active' ? 'Unit active' : unit.status,
          tone: unit.status == 'active' ? KTone.positive : KTone.neutral),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: SizedBox(
        height: 446,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const KGlyph(KGlyphKind.person, size: 17),
                  const SizedBox(width: 7),
                  Text('Team · ${_staffing.length} assigned',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 8),
              if (_staffing.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Text('No active assignments in this unit.', style: KlonnText.muted),
                )
              else
                for (final entry in _staffing) _staffRow(entry),
              const SizedBox(height: 14),
              const Divider(height: 1, color: KlonnColors.line),
              const SizedBox(height: 14),
              Row(
                children: [
                  const KGlyph(KGlyphKind.rota, size: 17),
                  const SizedBox(width: 7),
                  const Text('Configured shift pattern',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  for (final shift in _shifts) ...[
                    Expanded(child: _shiftTile(shift)),
                    if (shift != _shifts.last) const SizedBox(width: 8),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _staffRow(StaffingEntry entry) {
    final tone = entry.isInCharge
        ? KTone.brand
        : entry.isAssistant
            ? KTone.info
            : entry.position.isClinical
                ? KTone.info
                : KTone.neutral;
    final label = entry.isInCharge
        ? 'In charge'
        : entry.isAssistant
            ? 'Assistant'
            : entry.position.isClinical
                ? 'Clinical line'
                : 'Team';
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: KlonnColors.line)),
      ),
      child: Row(
        children: [
          KAvatar(entry.employee.initials, size: 34),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(entry.employee.fullName,
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis),
                    ),
                    if (entry.assignment.delegated) ...[
                      const SizedBox(width: 6),
                      const KStatus('Delegated', tone: KTone.warning),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(entry.title, style: KlonnText.muted),
                if (entry.supervisorName != null)
                  Text('Reports to ${entry.supervisorName}', style: KlonnText.cap),
              ],
            ),
          ),
          KStatus(label, tone: tone),
        ],
      ),
    );
  }

  Widget _shiftTile(Map<String, Object?> shift) {
    final start = shift['start_minute'] as int;
    final end = shift['end_minute'] as int;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
      decoration: BoxDecoration(
        color: KlonnColors.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: KlonnColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(shift['code'] as String, style: KlonnText.cap),
          const SizedBox(height: 5),
          Text('${_clock(start)} – ${_clock(end)}',
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

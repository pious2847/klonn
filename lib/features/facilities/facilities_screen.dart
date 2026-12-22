import 'package:flutter/material.dart';

import '../../data/facilities_repository.dart';
import '../../design/components.dart';
import '../../design/klonn_tokens.dart';
import '../../design/org_glyphs.dart';
import '../../domain/facilities.dart';

/// Physical hospital surface: buildings → floors → rooms → beds and equipment.
/// The bed lifecycle is explicit — discharge alone never releases a bed.
class FacilitiesScreen extends StatefulWidget {
  final FacilitiesRepository repo;
  final void Function(String) onToast;

  FacilitiesScreen({
    super.key,
    FacilitiesRepository? repo,
    this.onToast = _noop,
  }) : repo = repo ?? FacilitiesRepository();

  static void _noop(String _) {}

  @override
  State<FacilitiesScreen> createState() => _FacilitiesScreenState();
}

class _FacilitiesScreenState extends State<FacilitiesScreen> {
  List<Building> _buildings = const [];
  final Map<String, List<Floor>> _floors = {};
  List<Room> _rooms = const [];
  List<MedicalEquipment> _equipment = const [];
  List<MaintenanceRequest> _maintenance = const [];
  final Map<String, List<Map<String, Object?>>> _beds = {};
  final Set<String> _expanded = {};
  String? _roomId;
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
    final buildings = await widget.repo.buildings();
    final rooms = await widget.repo.rooms();
    final equipment = await widget.repo.equipment();
    final maintenance = await widget.repo.maintenance();
    final floors = <String, List<Floor>>{};
    for (final b in buildings) {
      floors[b.id] = await widget.repo.floors(b.id);
    }
    final beds = <String, List<Map<String, Object?>>>{};
    for (final r in rooms) {
      beds[r.id] = await widget.repo.bedsForRoom(r.id);
    }
    if (!mounted) return;
    setState(() {
      _buildings = buildings;
      _rooms = rooms;
      _equipment = equipment;
      _maintenance = maintenance;
      _floors.clear();
      _floors.addAll(floors);
      _beds.clear();
      _beds.addAll(beds);
      _expanded.addAll(buildings.map((b) => b.id));
      final wardRoom = rooms.where((r) => r.roomType == 'ward').toList();
      _roomId ??= wardRoom.isEmpty ? null : wardRoom.first.id;
      _loading = false;
    });
  }

  Future<void> _advance(String bedId) async {
    final error = await widget.repo.advanceBed(bedId, 'EMP-00185');
    if (!mounted) return;
    widget.onToast(error ?? 'Bed advanced to the next readiness state');
    if (error == null) await _load();
  }

  Future<void> _reportMaintenance() async {
    final room = _rooms.where((r) => r.id == _roomId).toList();
    final titleController = TextEditingController();
    final chosen = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Report maintenance'),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(room.isEmpty ? 'No room selected' : room.first.name,
                  style: KlonnText.muted),
              const SizedBox(height: 12),
              TextField(
                controller: titleController,
                decoration: const InputDecoration(
                  labelText: 'Issue',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                autofocus: true,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          KButton('Report', kind: KButtonKind.primary, onTap: () {
            Navigator.of(context).pop(true);
          }),
        ],
      ),
    );
    if (chosen != true || titleController.text.trim().isEmpty) return;
    await widget.repo.reportMaintenance(
      title: titleController.text.trim(),
      roomId: _roomId,
      requestedBy: 'EMP-00185',
    );
    widget.onToast('Maintenance request recorded');
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return SizedBox(
        height: 200,
        child: Center(child: Text('Facilities unavailable: $_error')),
      );
    }
    if (_loading) {
      return const SizedBox(
        height: 320,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    final selected = _rooms.where((r) => r.id == _roomId).toList();
    final room = selected.isEmpty ? null : selected.first;
    final openMaintenance =
        _maintenance.where((m) => m.status == 'open').length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Facilities', style: KlonnText.cap),
                  const SizedBox(height: 6),
                  const Text('Buildings, rooms & equipment',
                      style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -0.4)),
                  const SizedBox(height: 4),
                  const Text('Physical structure linked to the organisational units',
                      style: KlonnText.muted),
                ],
              ),
            ),
            KButton('Report maintenance',
                icon: Icons.build_outlined, onTap: _reportMaintenance),
          ],
        ),
        const SizedBox(height: 18),
        KStatStrip(stats: [
          KStat(label: 'Buildings', value: '${_buildings.length}', icon: Icons.apartment_outlined),
          KStat(label: 'Rooms', value: '${_rooms.length}', icon: Icons.meeting_room_outlined),
          KStat(label: 'Equipment', value: '${_equipment.length}', icon: Icons.monitor_heart_outlined),
          KStat(label: 'Open requests', value: '$openMaintenance', icon: Icons.build_outlined),
        ]),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 4, child: _structurePanel()),
            const SizedBox(width: 14),
            Expanded(flex: 5, child: _roomPanel(room)),
          ],
        ),
      ],
    );
  }

  Widget _structurePanel() {
    return KPanel(
      title: 'Physical structure',
      caption: '${_buildings.length} buildings · ${_rooms.length} rooms',
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: SizedBox(
        height: 470,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final b in _buildings) ...[
                _buildingTile(b),
                if (_expanded.contains(b.id))
                  for (final f in _floors[b.id] ?? const <Floor>[]) ...[
                    Padding(
                      padding: const EdgeInsets.only(left: 30, top: 3),
                      child: Text(f.name, style: KlonnText.cap),
                    ),
                    for (final r in _rooms.where((r) => r.floorId == f.id))
                      _roomTile(r),
                  ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildingTile(Building b) {
    final open = _expanded.contains(b.id);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => setState(() {
        if (open) {
          _expanded.remove(b.id);
        } else {
          _expanded.add(b.id);
        }
      }),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: Row(
          children: [
            KGlyph(KGlyphKind.hospital, size: 18,
                color: open ? KlonnColors.tealDark : KlonnColors.ink3),
            const SizedBox(width: 9),
            Expanded(
              child: Text(b.name,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            ),
            Icon(open ? Icons.expand_more : Icons.chevron_right,
                size: 15, color: KlonnColors.ink3),
          ],
        ),
      ),
    );
  }

  Widget _roomTile(Room r) {
    final selected = r.id == _roomId;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      margin: const EdgeInsets.only(left: 42, top: 2, bottom: 2),
      decoration: BoxDecoration(
        color: selected ? KlonnColors.tealSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => setState(() => _roomId = r.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          child: Row(
            children: [
              const KGlyph(KGlyphKind.ward, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(r.name,
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                        color: selected ? KlonnColors.tealDark : KlonnColors.ink),
                    overflow: TextOverflow.ellipsis),
              ),
              Text(r.code, style: KlonnText.cap),
            ],
          ),
        ),
      ),
    );
  }

  Widget _roomPanel(Room? room) {
    if (room == null) {
      return const KPanel(
        title: 'No room selected',
        child: SizedBox(height: 440, child: Center(child: Text('Choose a room.'))),
      );
    }
    final beds = _beds[room.id] ?? const <Map<String, Object?>>[];
    final equipment = _equipment.where((e) => e.roomId == room.id).toList();
    return KPanel(
      title: room.name,
      caption: '${room.code} · ${room.roomType} · ${room.unitId ?? 'unassigned'}',
      action: KStatus(room.status, tone: KTone.brand),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: SizedBox(
        height: 446,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Beds · ${beds.length}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              if (beds.isEmpty)
                const Text('No beds in this room.', style: KlonnText.muted)
              else
                for (final bed in beds) _bedRow(bed),
              const SizedBox(height: 14),
              const Divider(height: 1, color: KlonnColors.line),
              const SizedBox(height: 14),
              Text('Equipment · ${equipment.length}',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              if (equipment.isEmpty)
                const Text('No equipment registered here.', style: KlonnText.muted)
              else
                for (final e in equipment) _equipmentRow(e),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bedRow(Map<String, Object?> bed) {
    final status = bed['status'] as String;
    final tone = switch (status) {
      'free' => KTone.positive,
      'occupied' => KTone.brand,
      'awaiting_cleaning' || 'cleaning' => KTone.warning,
      'out_of_service' => KTone.critical,
      _ => KTone.neutral,
    };
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: KlonnColors.line)),
      ),
      child: Row(
        children: [
          KAvatar(bed['label'] as String, size: 30),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Bed ${bed['label']}',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 3),
                Text(BedReadiness.label(status), style: KlonnText.muted),
              ],
            ),
          ),
          KStatus(BedReadiness.label(status), tone: tone),
          if (BedReadiness.canAdvance(status)) ...[
            const SizedBox(width: 8),
            KIconButton(
              icon: Icons.arrow_forward_outlined,
              tooltip: 'Advance to ${BedReadiness.label(BedReadiness.next(status))}',
              onTap: () => _advance(bed['id'] as String),
            ),
          ],
        ],
      ),
    );
  }

  Widget _equipmentRow(MedicalEquipment e) {
    final tone = e.status == 'operational' ? KTone.positive : KTone.warning;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: KlonnColors.line)),
      ),
      child: Row(
        children: [
          const KGlyph(KGlyphKind.rota, size: 17),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.name,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text('${e.assetId}${e.nextMaintenance == null ? '' : ' · next ${e.nextMaintenance}'}',
                    style: KlonnText.cap),
              ],
            ),
          ),
          KStatus(e.status, tone: tone),
        ],
      ),
    );
  }
}

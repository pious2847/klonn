import 'package:flutter/material.dart';

import '../../authz/authz_models.dart';
import '../../data/app_repository.dart';
import '../../data/bed_charge_repository.dart';
import '../../data/organisation_repository.dart';
import '../../data/ward_shift_repository.dart';
import '../../design/components.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';
import '../../domain/organisation.dart';
import '../../state/app_state.dart';

/// The ward is the operational centre of a hospital. This screen is a real
/// unit-scoped view: the bed list, the team and the roster all come from the
/// same configured unit, and switching the ward changes the authorization
/// scope for the rest of the session.
class WardBoardScreen extends StatefulWidget {
  final AppState app;
  final AppRepository repo;
  final void Function(String) onToast;
  final ValueChanged<String> onOpenChart;
  final VoidCallback onOpenAdt;
  final VoidCallback onOpenRoster;

  const WardBoardScreen({
    super.key,
    required this.app,
    required this.repo,
    required this.onToast,
    required this.onOpenChart,
    required this.onOpenAdt,
    required this.onOpenRoster,
  });

  @override
  State<WardBoardScreen> createState() => _WardBoardScreenState();
}

class _WardBoardData {
  final List<Unit> units;
  final List<StaffingEntry> staffing;
  final List<BedView> beds;
  final Map<String, Object?>? roster;
  final List<WardShiftSession> shifts;
  final List<Map<String, Object?>> shiftTemplates;
  final BedDayCaptureSummary? bedDays;

  const _WardBoardData({
    required this.units,
    required this.staffing,
    required this.beds,
    required this.roster,
    required this.shifts,
    required this.shiftTemplates,
    required this.bedDays,
  });
}

class _WardBoardScreenState extends State<WardBoardScreen> {
  final OrganisationRepository _org = OrganisationRepository();
  final WardShiftRepository _shifts = WardShiftRepository();
  final BedChargeRepository _bedCharges = BedChargeRepository();
  late Future<_WardBoardData> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void didUpdateWidget(covariant WardBoardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.app.activeUnitId != widget.app.activeUnitId) _reload();
  }

  void _reload() {
    final unitId = widget.app.activeUnitId;
    _future = Future.wait([
      _org.units(),
      _org.staffingForUnit(unitId),
      widget.repo.bedsForUnit(unitId),
      _org.rosterForUnit(unitId),
      _shifts.sessionsForUnit(unitId),
      _org.shiftTemplates(),
      _org.authzUsers(),
      _safeBedDays(unitId),
    ]).then((results) {
      // Hydrate live assignments so unit in-charge authority is decided from
      // the active assignment, not from a hardcoded role name.
      widget.app.authz.hydrateUsers(results[6] as Map<String, AuthzUser>);
      return _WardBoardData(
        units: results[0] as List<Unit>,
        staffing: results[1] as List<StaffingEntry>,
        beds: results[2] as List<BedView>,
        roster: results[3] as Map<String, Object?>?,
        shifts: results[4] as List<WardShiftSession>,
        shiftTemplates: results[5] as List<Map<String, Object?>>,
        bedDays: results[7] as BedDayCaptureSummary?,
      );
    });
  }

  Future<BedDayCaptureSummary?> _safeBedDays(String unitId) async {
    try {
      return await _bedCharges.summary(unitId);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_WardBoardData>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError || !snapshot.hasData) {
          return KEmptyState(
            icon: Icons.local_hospital_outlined,
            title: 'Ward board unavailable',
            message: 'The local ward register could not be read. Clinical work '
                'continues; retry when storage is available.',
            action: KButton('Retry', onTap: () {
              setState(_reload);
            }),
          );
        }
        return _board(snapshot.data!);
      },
    );
  }

  Widget _board(_WardBoardData data) {
    final unit = data.units.where((u) => u.id == widget.app.activeUnitId).firstOrNull;
    final beds = data.beds;
    final occupied = beds.where((b) => b.status == 'occupied').length;
    final available = beds.where((b) => b.status == 'free').length;
    const cleaningStates = {'cleaning', 'awaiting_cleaning', 'inspected'};
    final cleaningCount = beds.where((b) => cleaningStates.contains(b.status)).length;
    final inCharge = data.staffing.where((s) => s.isInCharge).toList();
    final assistant = data.staffing.where((s) => s.isAssistant).toList();
    final rosterStatus = data.roster?['status'] as String? ?? 'not published';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _WardHeader(
          unitName: unit?.name ?? 'Ward',
          unitCode: unit?.code ?? '—',
          location: unit?.location ?? 'Location not configured',
          units: data.units,
          activeUnitId: widget.app.activeUnitId,
          onUnitChanged: (id) {
            final selected = data.units.where((u) => u.id == id).firstOrNull;
            if (selected == null) return;
            widget.app.setPracticeUnit(selected.id, selected.departmentId);
            widget.onToast('Practice context: ${selected.name}');
          },
        ),
        const SizedBox(height: 14),
        KStatStrip(stats: [
          KStat(
            label: 'Census',
            value: '$occupied',
            detail: '${beds.isEmpty ? 0 : (occupied * 100 ~/ beds.length)}% occupancy',
            icon: Icons.people_outline,
          ),
          KStat(
            label: 'Beds available',
            value: '$available',
            detail: 'of ${beds.length} registered beds',
            icon: Icons.king_bed_outlined,
          ),
          KStat(
            label: 'Turnaround',
            value: '$cleaningCount',
            detail: 'awaiting cleaning or inspection',
            icon: Icons.cleaning_services_outlined,
          ),
          KStat(
            label: 'On duty',
            value: '${data.staffing.length}',
            detail: '${inCharge.length} in-charge · ${assistant.length} assistant',
            icon: Icons.badge_outlined,
          ),
        ]),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 980;
            return Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: wide ? 3 : 1,
                      child: _BedGrid(
                        beds: beds,
                        onOpenChart: widget.onOpenChart,
                      ),
                    ),
                    if (wide) ...[
                      const SizedBox(width: 14),
                      Expanded(
                        flex: 2,
                        child: _TeamPanel(
                          staffing: data.staffing,
                          rosterStatus: rosterStatus,
                          onOpenRoster: widget.onOpenRoster,
                        ),
                      ),
                    ],
                  ],
                ),
                if (!wide) ...[
                  const SizedBox(height: 14),
                  _TeamPanel(
                    staffing: data.staffing,
                    rosterStatus: rosterStatus,
                    onOpenRoster: widget.onOpenRoster,
                  ),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        _ShiftOperationsPanel(
          app: widget.app,
          shifts: data.shifts,
          staffing: data.staffing,
          shiftTemplates: data.shiftTemplates,
          bedDays: data.bedDays,
          census: occupied,
          onReload: () => setState(_reload),
          onToast: widget.onToast,
          onOpenAdt: widget.onOpenAdt,
          onOpenRoster: widget.onOpenRoster,
        ),
      ],
    );
  }
}

class _WardHeader extends StatelessWidget {
  final String unitName;
  final String unitCode;
  final String location;
  final List<Unit> units;
  final String activeUnitId;
  final ValueChanged<String> onUnitChanged;

  const _WardHeader({
    required this.unitName,
    required this.unitCode,
    required this.location,
    required this.units,
    required this.activeUnitId,
    required this.onUnitChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: KlonnColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: KlonnColors.line),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: KlonnColors.tealSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.local_hospital_outlined,
                size: 20, color: KlonnColors.tealDark),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(unitName,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700)),
                Text('$unitCode · $location', style: KlonnText.muted),
              ],
            ),
          ),
          const KStatus('Unit scoped', tone: KTone.info),
          const SizedBox(width: 10),
          SizedBox(
            width: 210,
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: units.any((u) => u.id == activeUnitId) ? activeUnitId : null,
                isExpanded: true,
                hint: const Text('Choose ward'),
                items: [
                  for (final u in units)
                    DropdownMenuItem(value: u.id, child: Text(u.name)),
                ],
                onChanged: (v) {
                  if (v != null) onUnitChanged(v);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BedGrid extends StatelessWidget {
  final List<BedView> beds;
  final ValueChanged<String> onOpenChart;

  const _BedGrid({required this.beds, required this.onOpenChart});

  (Color, Color, String) _tone(String status) {
    return switch (status) {
      'occupied' => (KlonnColors.redSoft, KlonnColors.red, 'Occupied'),
      'free' => (KlonnColors.greenSoft, KlonnColors.green, 'Available'),
      'cleaning' => (KlonnColors.goldSoft, KlonnColors.gold, 'Cleaning'),
      'awaiting_cleaning' => (KlonnColors.goldSoft, KlonnColors.gold, 'Awaiting cleaning'),
      'inspected' => (KlonnColors.blueSoft, KlonnColors.blue, 'Inspected'),
      'reserved' => (KlonnColors.blueSoft, KlonnColors.blue, 'Reserved'),
      _ => (KlonnColors.surfaceHover, KlonnColors.ink2, status),
    };
  }

  @override
  Widget build(BuildContext context) {
    return KPanel(
      title: 'Bed state',
      caption: 'Occupancy follows the bed lifecycle — discharge never releases a bed directly',
      action: KStatus('${beds.length} beds', tone: KTone.neutral),
      child: beds.isEmpty
          ? const KEmptyState(
              icon: Icons.king_bed_outlined,
              title: 'No beds in this unit',
              message: 'Add beds to this configured ward in Facilities.',
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth >= 720
                    ? 4
                    : constraints.maxWidth >= 460
                        ? 3
                        : 2;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final bed in beds)
                      SizedBox(
                        width: (constraints.maxWidth - 10 * (cols - 1)) / cols,
                        child: _BedTile(bed: bed, tone: _tone(bed.status), onOpenChart: onOpenChart),
                      ),
                  ],
                );
              },
            ),
    );
  }
}

class _BedTile extends StatelessWidget {
  final BedView bed;
  final (Color, Color, String) tone;
  final ValueChanged<String> onOpenChart;

  const _BedTile({required this.bed, required this.tone, required this.onOpenChart});

  @override
  Widget build(BuildContext context) {
    final canOpen = bed.status == 'occupied' && bed.patientId != null;
    return Material(
      color: KlonnColors.surface,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: canOpen ? () => onOpenChart(bed.patientId!) : null,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: KlonnColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(bed.label,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: tone.$1,
                      borderRadius: BorderRadius.circular(100),
                    ),
                    child: Text(tone.$3,
                        style: TextStyle(
                            fontSize: 9, fontWeight: FontWeight.w700, color: tone.$2)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                canOpen ? (bed.patientName ?? 'Patient') : '—',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 11.5,
                    color: canOpen ? KlonnColors.ink : KlonnColors.ink3),
              ),
              Text(canOpen ? (bed.mrn ?? '') : tone.$3,
                  style: KlonnText.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _TeamPanel extends StatelessWidget {
  final List<StaffingEntry> staffing;
  final String rosterStatus;
  final VoidCallback onOpenRoster;

  const _TeamPanel({
    required this.staffing,
    required this.rosterStatus,
    required this.onOpenRoster,
  });

  @override
  Widget build(BuildContext context) {
    return KPanel(
      title: 'On-duty team',
      caption: 'Administrative line only — clinical authority follows the care team',
      action: KStatus(rosterStatus, tone: rosterStatus == 'published'
          ? KTone.positive
          : KTone.warning),
      child: staffing.isEmpty
          ? const KEmptyState(
              icon: Icons.badge_outlined,
              title: 'No staff assigned',
              message: 'Assign positions and employees in Organisation.',
            )
          : Column(
              children: [
                for (final entry in staffing.take(8)) ...[
                  Row(
                    children: [
                      KAvatar(entry.employee.initials, size: 28),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(entry.employee.fullName,
                                style: const TextStyle(
                                    fontSize: 11.5, fontWeight: FontWeight.w600)),
                            Text(entry.title, style: KlonnText.muted),
                          ],
                        ),
                      ),
                      if (entry.isInCharge)
                        const KStatus('In-charge', tone: KTone.brand)
                      else if (entry.isAssistant)
                        const KStatus('Assistant', tone: KTone.info),
                    ],
                  ),
                  const SizedBox(height: 9),
                ],
                Align(
                  alignment: Alignment.centerLeft,
                  child: KButton('Open duty roster',
                      icon: Icons.calendar_month_outlined, onTap: onOpenRoster),
                ),
              ],
            ),
    );
  }
}

/// Real ward shift accountability: open → handover → acknowledgement.
/// Every write is gated by the unit in-charge authority in the two-engine
/// authorization model and recorded in the hash-chained audit log.
class _ShiftOperationsPanel extends StatelessWidget {
  final AppState app;
  final List<WardShiftSession> shifts;
  final List<StaffingEntry> staffing;
  final List<Map<String, Object?>> shiftTemplates;
  final BedDayCaptureSummary? bedDays;
  final int census;
  final VoidCallback onReload;
  final void Function(String) onToast;
  final VoidCallback onOpenAdt;
  final VoidCallback onOpenRoster;

  const _ShiftOperationsPanel({
    required this.app,
    required this.shifts,
    required this.staffing,
    required this.shiftTemplates,
    required this.bedDays,
    required this.census,
    required this.onReload,
    required this.onToast,
    required this.onOpenAdt,
    required this.onOpenRoster,
  });

  WardShiftRepository get _repo => WardShiftRepository();

  bool get _canManage => app.authz
      .evaluate(
        userId: app.effectiveAuthzUserId,
        action: 'writeShiftRoster',
        ctx: app.context,
      )
      .allowed;

  List<String> get _staffNames =>
      staffing.map((s) => s.employee.fullName).toList();

  Future<void> _runTransition(
    BuildContext context, {
    required String action,
    required Future<WardShiftSession> Function() transition,
    required String successMessage,
  }) async {
    final decision = app.decide(action: action);
    if (!decision.allowed) {
      onToast('Not authorized — ${decision.reason}');
      return;
    }
    try {
      await transition();
      if (context.mounted) Navigator.of(context).pop();
      onReload();
      onToast(successMessage);
    } catch (e) {
      onToast(e.toString().replaceFirst('StateError: ', ''));
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = shifts.where((s) => s.isActive).firstOrNull;
    final recent = shifts.where((s) => !s.isActive).take(3).toList();
    final (statusLabel, tone) = switch (active?.state) {
      'closing' => ('Awaiting acknowledgement', KTone.warning),
      'open' => ('Shift open', KTone.positive),
      _ => ('No active shift', KTone.neutral),
    };

    return KPanel(
      title: 'Shift operations',
      caption:
          'The in-charge opens the shift; a named colleague must acknowledge the handover before it closes',
      action: KStatus(statusLabel, tone: tone),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (active == null)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: KlonnColors.surfaceHover,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'No ward shift is currently open. Open the shift to establish '
                'named accountability for this unit.',
                style: KlonnText.muted,
              ),
            )
          else
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: active.awaitsAcknowledgement
                    ? KlonnColors.goldSoft
                    : KlonnColors.tealSoft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${active.shift} shift · ${active.shiftDate}',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Opened by ${active.openedBy} · census ${active.openingCensus}',
                    style: KlonnText.muted,
                  ),
                  if (active.awaitsAcknowledgement) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Handover from ${active.closingBy ?? '—'} to '
                      '${active.handoverTo ?? '—'} awaiting acknowledgement',
                      style: const TextStyle(
                          fontSize: 11.5, fontWeight: FontWeight.w600),
                    ),
                    if (active.handoverSummary != null &&
                        active.handoverSummary!.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(active.handoverSummary!, style: KlonnText.muted),
                    ],
                  ],
                ],
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (active == null && _canManage)
                KButton(
                  'Open shift',
                  icon: Icons.play_circle_outlined,
                  kind: KButtonKind.primary,
                  onTap: () => _openShiftDialog(context, census),
                ),
              if (active?.state == 'open' && _canManage)
                KButton(
                  'Record handover',
                  icon: Icons.swap_horiz_outlined,
                  kind: KButtonKind.primary,
                  onTap: () => _handoverDialog(context, active!),
                ),
              if (active?.state == 'closing' && _canManage)
                KButton(
                  'Acknowledge handover',
                  icon: Icons.task_alt_outlined,
                  kind: KButtonKind.primary,
                  onTap: () => _acknowledgeDialog(context, active!),
                ),
              KButton('Bed board',
                  icon: Icons.king_bed_outlined, onTap: onOpenAdt),
              KButton('Duty roster',
                  icon: Icons.calendar_month_outlined, onTap: onOpenRoster),
            ],
          ),
          if (bedDays != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: KlonnColors.surfaceHover,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(Icons.receipt_long_outlined,
                      size: 15, color: KlonnColors.ink3),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Bed-day capture · ${bedDays!.captured}/${bedDays!.occupiedBeds} '
                      'captured · ${bedDays!.costCentreCode} · '
                      'GH₵ ${bedDays!.rate.toStringAsFixed(2)}/day',
                      style: KlonnText.muted,
                    ),
                  ),
                  KStatus(
                    bedDays!.pending == 0 ? 'Captured' : '${bedDays!.pending} pending',
                    tone: bedDays!.pending == 0
                        ? KTone.positive
                        : KTone.warning,
                  ),
                ],
              ),
            ),
          ],
          if (!_canManage) ...[
            const SizedBox(height: 8),
            const Text(
              'Shift transitions require unit in-charge authority.',
              style: KlonnText.muted,
            ),
          ],
          if (recent.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text('Recent closed shifts',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            for (final s in recent)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${s.shiftDate} · ${s.shift} · opened by ${s.openedBy}',
                        style: KlonnText.muted,
                      ),
                    ),
                    const KStatus('Acknowledged', tone: KTone.positive),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _openShiftDialog(BuildContext context, int census) async {
    final names = _staffNames;
    var shift = shiftTemplates.isNotEmpty
        ? (shiftTemplates.first['name'] as String? ?? 'Morning')
        : 'Morning';
    var opener = names.isNotEmpty ? names.first : app.role.name;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('Open ward shift'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Shift', style: TextStyle(fontSize: 12)),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  initialValue: shift,
                  decoration: const InputDecoration(isDense: true),
                  items: [
                    for (final t in shiftTemplates)
                      DropdownMenuItem(
                        value: t['name'] as String,
                        child: Text(t['name'] as String),
                      ),
                    if (shiftTemplates.isEmpty)
                      const DropdownMenuItem(
                          value: 'Morning', child: Text('Morning')),
                  ],
                  onChanged: (v) => setLocal(() => shift = v ?? shift),
                ),
                const SizedBox(height: 12),
                const Text('Opening in-charge',
                    style: TextStyle(fontSize: 12)),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  initialValue: opener,
                  decoration: const InputDecoration(isDense: true),
                  items: [
                    ...names.map(
                      (n) => DropdownMenuItem(value: n, child: Text(n)),
                    ),
                    DropdownMenuItem(
                        value: app.role.name, child: Text(app.role.name)),
                  ],
                  onChanged: (v) => setLocal(() => opener = v ?? opener),
                ),
                const SizedBox(height: 12),
                const Text('Opening census', style: TextStyle(fontSize: 12)),
                const SizedBox(height: 6),
                Text('$census patient(s) currently on the ward',
                    style: KlonnText.muted),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            KButton(
              'Open shift',
              kind: KButtonKind.primary,
              onTap: () => _runTransition(
                dialogContext,
                action: 'writeShiftRoster',
                transition: () => _repo.openShift(
                  unitId: app.activeUnitId,
                  shift: shift,
                  openedBy: opener,
                  openingCensus: census,
                ),
                successMessage: '$shift shift opened by $opener',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _handoverDialog(
    BuildContext context,
    WardShiftSession active,
  ) async {
    final names = _staffNames;
    var recipient = names.length > 1
        ? names.firstWhere(
            (n) => n != active.openedBy,
            orElse: () => names.last,
          )
        : '';
    final summary = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('Record handover'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Outgoing: ${active.openedBy}', style: KlonnText.muted),
                const SizedBox(height: 12),
                const Text('Hand over to', style: TextStyle(fontSize: 12)),
                const SizedBox(height: 6),
                DropdownButtonFormField<String>(
                  initialValue: recipient.isEmpty ? null : recipient,
                  decoration:
                      const InputDecoration(isDense: true, hintText: 'Colleague'),
                  items: [
                    for (final n in names.where((n) => n != active.openedBy))
                      DropdownMenuItem(value: n, child: Text(n)),
                  ],
                  onChanged: (v) => setLocal(() => recipient = v ?? ''),
                ),
                const SizedBox(height: 12),
                const Text('Handover summary',
                    style: TextStyle(fontSize: 12)),
                const SizedBox(height: 6),
                TextField(
                  controller: summary,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'High-risk patients, pending tasks, equipment…',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            KButton(
              'Record handover',
              kind: KButtonKind.primary,
              onTap: () => _runTransition(
                dialogContext,
                action: 'writeShiftRoster',
                transition: () => _repo.recordHandover(
                  sessionId: active.id,
                  closingBy: active.openedBy,
                  handoverTo: recipient,
                  summary: summary.text,
                ),
                successMessage: 'Handover recorded to $recipient',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _acknowledgeDialog(
    BuildContext context,
    WardShiftSession active,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Acknowledge handover'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Handover from ${active.closingBy ?? '—'}',
                  style: KlonnText.muted),
              const SizedBox(height: 8),
              Text(
                'Receiving colleague: ${active.handoverTo ?? '—'}',
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Text(active.handoverSummary ?? '', style: KlonnText.muted),
              const SizedBox(height: 12),
              const Text(
                'Acknowledging closes the shift and records your name in the '
                'audit log.',
                style: KlonnText.muted,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          KButton(
            'Acknowledge & close',
            kind: KButtonKind.primary,
            onTap: () => _runTransition(
              dialogContext,
              action: 'writeShiftRoster',
              transition: () => _repo.acknowledgeHandover(
                sessionId: active.id,
                acknowledgedBy: active.handoverTo ?? '',
              ),
              successMessage: 'Shift closed — handover acknowledged',
            ),
          ),
        ],
      ),
    );
  }
}

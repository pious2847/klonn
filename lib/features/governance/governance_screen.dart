import 'package:flutter/material.dart';

import '../../authz/authz_engine.dart';
import '../../authz/authz_models.dart';
import '../../data/governance_repository.dart';
import '../../data/organisation_repository.dart';
import '../../design/components.dart';
import '../../design/klonn_tokens.dart';

enum _GovernanceSegment { notifications, incidents, quality, delegations }

/// Calm-clinical governance surface: notifications, incident reporting,
/// quality indicators and time-bounded delegated authority. Sensitive actions
/// are gated by the same authorization engine used for clinical work.
class GovernanceScreen extends StatefulWidget {
  final GovernanceRepository repo;
  final void Function(String) onToast;

  /// Optional starting actor, primarily so authorization states can be
  /// demonstrated and tested. Defaults to the facility director account.
  final String? initialActorId;

  GovernanceScreen({
    super.key,
    GovernanceRepository? repo,
    this.onToast = _noop,
    this.initialActorId,
  }) : repo = repo ?? GovernanceRepository();

  static void _noop(String _) {}

  @override
  State<GovernanceScreen> createState() => _GovernanceScreenState();
}

class _GovernanceScreenState extends State<GovernanceScreen> {
  List<Map<String, Object?>> _notifications = const [];
  List<Map<String, Object?>> _incidents = const [];
  List<Map<String, Object?>> _indicators = const [];
  List<Map<String, Object?>> _delegations = const [];
  Map<String, AuthzUser> _authzUsers = const {};
  Map<String, int> _summary = const {};
  _GovernanceSegment _segment = _GovernanceSegment.notifications;
  String? _notificationId;
  String? _incidentId;
  String? _indicatorId;
  String? _delegationId;
  String _actorId = 'EMP-00210';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialActorId != null) _actorId = widget.initialActorId!;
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
    final notifications = await widget.repo.listNotifications();
    final incidents = await widget.repo.listIncidents();
    final indicators = await widget.repo.listQualityIndicators();
    final delegations = await widget.repo.listDelegations();
    final users = await OrganisationRepository().authzUsers();
    final summary = await widget.repo.governanceSummary();
    if (!mounted) return;
    setState(() {
      _notifications = notifications;
      _incidents = incidents;
      _indicators = indicators;
      _delegations = delegations;
      _authzUsers = users;
      _summary = summary;
      _notificationId ??= notifications.isEmpty ? null : notifications.first['id'] as String;
      _incidentId ??= incidents.isEmpty ? null : incidents.first['id'] as String;
      _indicatorId ??= indicators.isEmpty ? null : indicators.first['id'] as String;
      _delegationId ??= delegations.isEmpty ? null : delegations.first['id'] as String;
      if (!users.containsKey(_actorId) && users.isNotEmpty) {
        _actorId = users.keys.first;
      }
      _error = null;
      _loading = false;
    });
  }

  bool get _canManage {
    final user = _authzUsers[_actorId];
    if (user == null) return false;
    final engine = AuthzEngine(users: _authzUsers, patients: const {});
    return engine.evaluate(
      userId: _actorId,
      action: 'manageOrganisation',
      ctx: AuthzContext(
        trustedDevice: true,
        mfa: true,
        scope: ScopeContext(
          orgId: OrganisationRepository.defaultOrgId,
          facilityId: OrganisationRepository.defaultFacilityId,
        ),
      ),
    ).allowed;
  }

  List<Map<String, Object?>> get _currentItems => switch (_segment) {
        _GovernanceSegment.notifications => _notifications,
        _GovernanceSegment.incidents => _incidents,
        _GovernanceSegment.quality => _indicators,
        _GovernanceSegment.delegations => _delegations,
      };

  String? get _currentSelectedId => switch (_segment) {
        _GovernanceSegment.notifications => _notificationId,
        _GovernanceSegment.incidents => _incidentId,
        _GovernanceSegment.quality => _indicatorId,
        _GovernanceSegment.delegations => _delegationId,
      };

  void _select(String? id) => setState(() {
        switch (_segment) {
          case _GovernanceSegment.notifications:
            _notificationId = id;
          case _GovernanceSegment.incidents:
            _incidentId = id;
          case _GovernanceSegment.quality:
            _indicatorId = id;
          case _GovernanceSegment.delegations:
            _delegationId = id;
        }
      });

  Map<String, Object?>? get _selected {
    final id = _currentSelectedId;
    if (id == null) return null;
    for (final row in _currentItems) {
      if (row['id'] == id) return row;
    }
    return null;
  }

  Future<void> _markRead(String id) async {
    final error = await widget.repo.markRead(id);
    if (!mounted) return;
    widget.onToast(error ?? 'Notification marked as read');
    if (error == null) await _loadData();
  }

  Future<void> _acknowledge(String id) async {
    final error = await widget.repo.acknowledge(id);
    if (!mounted) return;
    widget.onToast(error ?? 'Notification acknowledged');
    if (error == null) await _loadData();
  }

  Future<void> _assignIncident(String id) async {
    final error = await widget.repo.assignIncident(id, _actorId);
    if (!mounted) return;
    widget.onToast(error ?? 'Incident assigned to you');
    if (error == null) await _loadData();
  }

  Future<void> _advanceIncident(String id, String next, String? resolution) async {
    final error = await widget.repo.advanceIncident(
      id,
      next,
      actor: _actorId,
      resolution: resolution,
    );
    if (!mounted) return;
    widget.onToast(error ?? 'Incident moved to $next');
    if (error == null) await _loadData();
  }

  Future<void> _onAdvance(String id, String next) async {
    String? resolution;
    if (next == 'resolved') {
      final controller = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Resolve incident'),
          content: SizedBox(
            width: 380,
            child: TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'Resolution',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              maxLines: 3,
              autofocus: true,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            KButton('Resolve', kind: KButtonKind.primary, onTap: () {
              Navigator.of(context).pop(true);
            }),
          ],
        ),
      );
      if (ok != true) return;
      resolution = controller.text.trim();
      if (resolution.isEmpty) {
        widget.onToast('A resolution is required to resolve an incident');
        return;
      }
    }
    await _advanceIncident(id, next, resolution);
  }

  Future<void> _recordMeasurement(String id) async {
    final actualController = TextEditingController();
    final periodController = TextEditingController(text: '2026-12');
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Record measurement'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: actualController,
                decoration: const InputDecoration(
                  labelText: 'Actual value',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                keyboardType: TextInputType.number,
                autofocus: true,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: periodController,
                decoration: const InputDecoration(
                  labelText: 'Period',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          KButton('Save', kind: KButtonKind.primary, onTap: () {
            Navigator.of(context).pop(true);
          }),
        ],
      ),
    );
    if (ok != true) return;
    final actual = double.tryParse(actualController.text.trim());
    if (actual == null) {
      widget.onToast('Enter a valid measurement');
      return;
    }
    final period = periodController.text.trim().isEmpty
        ? '2026-12'
        : periodController.text.trim();
    final error = await widget.repo.recordMeasurement(id, actual, period: period);
    if (!mounted) return;
    widget.onToast(error ?? 'Measurement recorded');
    if (error == null) await _loadData();
  }

  Future<void> _revoke(String id) async {
    final error = await widget.repo.revokeDelegation(id);
    if (!mounted) return;
    widget.onToast(error ?? 'Delegation revoked');
    if (error == null) await _loadData();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return SizedBox(
        height: 200,
        child: Center(child: Text('Governance unavailable: $_error')),
      );
    }
    if (_loading) {
      return const SizedBox(
        height: 320,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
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
                  Text('Oversight', style: KlonnText.cap),
                  const SizedBox(height: 6),
                  const Text('Governance',
                      style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, letterSpacing: -0.4)),
                  const SizedBox(height: 4),
                  const Text('Notifications, incidents, quality and delegated authority',
                      style: KlonnText.muted),
                ],
              ),
            ),
            KStatus(_canManage ? 'Can manage' : 'Read only',
                tone: _canManage ? KTone.positive : KTone.neutral),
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
          KStat(label: 'Unread alerts',
              value: '${_summary['unreadNotifications'] ?? 0}',
              icon: Icons.notifications_none_outlined),
          KStat(label: 'Open incidents',
              value: '${_summary['openIncidents'] ?? 0}',
              icon: Icons.report_problem_outlined),
          KStat(label: 'Off-track indicators',
              value: '${_summary['offTrackIndicators'] ?? 0}',
              icon: Icons.trending_down_outlined),
          KStat(label: 'Active delegations',
              value: '${_summary['activeDelegations'] ?? 0}',
              icon: Icons.how_to_reg_outlined),
        ]),
        const SizedBox(height: 16),
        _segmentBar(),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 4, child: _listPanel()),
            const SizedBox(width: 14),
            Expanded(flex: 5, child: _detailPanel()),
          ],
        ),
      ],
    );
  }

  Widget _segmentBar() {
    return Container(
      decoration: BoxDecoration(
        color: KlonnColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: KlonnColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          children: [
            for (final s in _GovernanceSegment.values) ...[
              if (s != _GovernanceSegment.notifications)
                const VerticalDivider(width: 1, color: KlonnColors.line),
              Expanded(
                child: InkWell(
                  onTap: () => setState(() => _segment = s),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    color: s == _segment ? KlonnColors.tealSoft : Colors.transparent,
                    alignment: Alignment.center,
                    child: Text(
                      _segmentLabel(s),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: s == _segment ? FontWeight.w700 : FontWeight.w500,
                        color: s == _segment ? KlonnColors.tealDark : KlonnColors.ink2,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _segmentLabel(_GovernanceSegment s) => switch (s) {
        _GovernanceSegment.notifications => 'Notifications',
        _GovernanceSegment.incidents => 'Incidents',
        _GovernanceSegment.quality => 'Quality',
        _GovernanceSegment.delegations => 'Delegations',
      };

  static String _segmentTitle(_GovernanceSegment s) => switch (s) {
        _GovernanceSegment.notifications => 'Notifications',
        _GovernanceSegment.incidents => 'Incidents',
        _GovernanceSegment.quality => 'Quality indicators',
        _GovernanceSegment.delegations => 'Delegated permissions',
      };

  Widget _listPanel() {
    final items = _currentItems;
    return KPanel(
      title: _segmentTitle(_segment),
      caption: '${items.length} records',
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: SizedBox(
        height: 420,
        child: items.isEmpty
            ? const KEmptyState(
                icon: Icons.inbox_outlined,
                title: 'Nothing here yet',
                message: 'No records are available in this view.',
              )
            : ListView(
                children: [
                  for (final item in items) _listTile(item),
                ],
              ),
      ),
    );
  }

  Widget _listTile(Map<String, Object?> row) {
    final selected = row['id'] == _currentSelectedId;
    final title = _itemTitle(row);
    final (status, tone) = _itemStatus(row);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: selected ? KlonnColors.tealSoft : KlonnColors.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: selected
              ? KlonnColors.teal.withValues(alpha: 0.35)
              : KlonnColors.line,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _select(row['id'] as String),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 3),
                    Text(_itemCaption(row), style: KlonnText.cap),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              KStatus(status, tone: tone),
            ],
          ),
        ),
      ),
    );
  }

  String _itemTitle(Map<String, Object?> row) => switch (_segment) {
        _GovernanceSegment.notifications ||
        _GovernanceSegment.incidents =>
          row['title'] as String,
        _GovernanceSegment.quality => row['name'] as String,
        _GovernanceSegment.delegations =>
          '${row['permission']} to ${row['to_user_id']}',
      };

  String _itemCaption(Map<String, Object?> row) => switch (_segment) {
        _GovernanceSegment.notifications => row['type'] as String,
        _GovernanceSegment.incidents =>
          '${row['category']} · ${row['severity']}',
        _GovernanceSegment.quality =>
          '${row['code']} · target ${row['target']}',
        _GovernanceSegment.delegations =>
          'From ${row['from_user_id']} · ${row['unit_id'] ?? 'facility'}',
      };

  (String, KTone) _itemStatus(Map<String, Object?> row) => switch (_segment) {
        _GovernanceSegment.notifications =>
          (row['status'] as String, _notificationTone(row['status'] as String)),
        _GovernanceSegment.incidents =>
          (row['status'] as String, _incidentTone(row['status'] as String)),
        _GovernanceSegment.quality =>
          (row['status'] as String, _qualityTone(row['status'] as String)),
        _GovernanceSegment.delegations => (
          row['effective_status'] as String? ??
              GovernanceRepository.effectiveDelegationStatus(row),
          _delegationTone(
            row['effective_status'] as String? ??
                GovernanceRepository.effectiveDelegationStatus(row),
          ),
        ),
      };

  static KTone _notificationTone(String status) => switch (status) {
        'unread' => KTone.warning,
        'read' => KTone.info,
        'acknowledged' => KTone.positive,
        _ => KTone.neutral,
      };

  static KTone _incidentTone(String status) => switch (status) {
        'open' => KTone.critical,
        'investigating' => KTone.warning,
        'resolved' => KTone.positive,
        'closed' => KTone.neutral,
        _ => KTone.neutral,
      };

  static KTone _qualityTone(String status) => switch (status) {
        'on_track' => KTone.positive,
        'watch' => KTone.warning,
        'off_track' => KTone.critical,
        _ => KTone.neutral,
      };

  static KTone _delegationTone(String status) => switch (status) {
        'active' => KTone.positive,
        'expired' => KTone.warning,
        'revoked' => KTone.neutral,
        _ => KTone.neutral,
      };

  Widget _detailPanel() {
    final selected = _selected;
    return switch (_segment) {
      _GovernanceSegment.notifications => _notificationDetail(selected),
      _GovernanceSegment.incidents => _incidentDetail(selected),
      _GovernanceSegment.quality => _qualityDetail(selected),
      _GovernanceSegment.delegations => _delegationDetail(selected),
    };
  }

  Widget _noSelection(String label) => KPanel(
        title: 'No $label selected',
        child: SizedBox(height: 400, child: Center(child: Text('Choose a record.'))),
      );

  Widget _readOnlyNotice() => const Padding(
        padding: EdgeInsets.only(bottom: 8),
        child: Text('Read only - switch to an authorised account to act.',
            style: KlonnText.muted),
      );

  Widget _notificationDetail(Map<String, Object?>? n) {
    if (n == null) return _noSelection('notification');
    final status = n['status'] as String;
    final id = n['id'] as String;
    return KPanel(
      title: n['title'] as String,
      caption: '${n['type']} · ${n['entity'] ?? 'general'}',
      action: KStatus(status, tone: _notificationTone(status)),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: SizedBox(
        height: 400,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text((n['body'] as String?) ?? '', style: KlonnText.body),
              const SizedBox(height: 10),
              Text(
                'Recipient: ${n['recipient_id'] ?? n['recipient_role'] ?? 'All staff'}',
                style: KlonnText.muted,
              ),
              if (n['read_at'] != null)
                Text('Read at ${n['read_at']}', style: KlonnText.cap),
              const SizedBox(height: 14),
              const Divider(height: 1, color: KlonnColors.line),
              const SizedBox(height: 14),
              if (!_canManage) _readOnlyNotice(),
              if (_canManage && status == 'unread')
                Wrap(spacing: 8, runSpacing: 8, children: [
                  KButton('Mark as read', icon: Icons.done_outline,
                      onTap: () => _markRead(id)),
                  KButton('Acknowledge', kind: KButtonKind.primary,
                      icon: Icons.check_circle_outline,
                      onTap: () => _acknowledge(id)),
                ]),
              if (_canManage && status == 'read')
                KButton('Acknowledge', kind: KButtonKind.primary,
                    icon: Icons.check_circle_outline,
                    onTap: () => _acknowledge(id)),
              if (status == 'acknowledged')
                const Text('Acknowledged.', style: KlonnText.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _incidentDetail(Map<String, Object?>? r) {
    if (r == null) return _noSelection('incident');
    final status = r['status'] as String;
    final next = GovernanceRepository.incidentTransitions[status];
    final id = r['id'] as String;
    return KPanel(
      title: r['title'] as String,
      caption: '${r['category']} · ${r['severity']} severity · ${r['unit_id'] ?? 'no unit'}',
      action: KStatus(status, tone: _incidentTone(status)),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: SizedBox(
        height: 400,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text((r['description'] as String?) ?? '', style: KlonnText.body),
              const SizedBox(height: 10),
              Text(
                'Reported by ${r['reported_by']} · assigned to ${r['assigned_to'] ?? 'unassigned'}',
                style: KlonnText.muted,
              ),
              Text('Version ${r['version']}', style: KlonnText.cap),
              if (r['resolution'] != null) ...[
                const SizedBox(height: 10),
                Text('Resolution: ${r['resolution']}', style: KlonnText.muted),
              ],
              const SizedBox(height: 14),
              const Divider(height: 1, color: KlonnColors.line),
              const SizedBox(height: 14),
              if (!_canManage) _readOnlyNotice(),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (_canManage && r['assigned_to'] == null && status != 'closed')
                  KButton('Assign to me', icon: Icons.person_add_outlined,
                      onTap: () => _assignIncident(id)),
                if (_canManage && next != null)
                  KButton('Advance to $next', icon: Icons.arrow_forward_outlined,
                      onTap: () => _onAdvance(id, next)),
              ]),
              if (next == null && _canManage)
                const Text('This incident is closed.', style: KlonnText.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _qualityDetail(Map<String, Object?>? q) {
    if (q == null) return _noSelection('indicator');
    final status = q['status'] as String;
    final target = (q['target'] as num).toDouble();
    final actual = (q['actual'] as num).toDouble();
    final ratio = target == 0 ? 0.0 : actual / target;
    final percent = (ratio * 100).clamp(0, 100).toDouble();
    return KPanel(
      title: q['name'] as String,
      caption: '${q['code']} · ${q['period']}',
      action: KStatus(status, tone: _qualityTone(status)),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: SizedBox(
        height: 400,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Target ${target.toStringAsFixed(0)} · Actual ${actual.toStringAsFixed(0)}',
                  style: KlonnText.body),
              const SizedBox(height: 8),
              Text('${percent.toStringAsFixed(0)}% of target', style: KlonnText.cap),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: percent / 100,
                minHeight: 6,
                backgroundColor: KlonnColors.surfaceHover,
                color: KlonnColors.teal,
              ),
              const SizedBox(height: 8),
              Text('Measured at ${q['measured_at']}', style: KlonnText.muted),
              const SizedBox(height: 14),
              const Divider(height: 1, color: KlonnColors.line),
              const SizedBox(height: 14),
              if (!_canManage) _readOnlyNotice(),
              if (_canManage)
                KButton('Record measurement', icon: Icons.analytics_outlined,
                    onTap: () => _recordMeasurement(q['id'] as String)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _delegationDetail(Map<String, Object?>? d) {
    if (d == null) return _noSelection('delegation');
    final effective = d['effective_status'] as String? ??
        GovernanceRepository.effectiveDelegationStatus(d);
    return KPanel(
      title: '${d['permission']} to ${d['to_user_id']}',
      caption: 'From ${d['from_user_id']} · ${d['unit_id'] ?? 'facility-wide'}',
      action: KStatus(effective, tone: _delegationTone(effective)),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: SizedBox(
        height: 400,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text((d['reason'] as String?) ?? '', style: KlonnText.body),
              const SizedBox(height: 10),
              Text('Valid ${d['starts_at']} to ${d['ends_at']}',
                  style: KlonnText.muted),
              if (effective == 'expired')
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('This delegation has expired.',
                      style: KlonnText.muted),
                ),
              const SizedBox(height: 14),
              const Divider(height: 1, color: KlonnColors.line),
              const SizedBox(height: 14),
              if (!_canManage) _readOnlyNotice(),
              if (_canManage && effective == 'active')
                KButton('Revoke delegation', kind: KButtonKind.danger,
                    icon: Icons.lock_outline,
                    onTap: () => _revoke(d['id'] as String)),
            ],
          ),
        ),
      ),
    );
  }
}

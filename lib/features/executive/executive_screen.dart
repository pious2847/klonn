import 'package:flutter/material.dart';

import '../../data/executive_repository.dart';
import '../../design/components.dart';
import '../../design/klonn_tokens.dart';

/// Executive operations overview. Every figure is an aggregation of real
/// local rows; the screen never invents a number or a trend.
class ExecutiveScreen extends StatefulWidget {
  final ExecutiveRepository repo;

  /// Optional hook so the shell can route an alert to its target section.
  final ValueChanged<ExecutiveAlert>? onAlertTap;

  ExecutiveScreen({super.key, ExecutiveRepository? repo, this.onAlertTap})
    : repo = repo ?? ExecutiveRepository();

  @override
  State<ExecutiveScreen> createState() => _ExecutiveScreenState();
}

class _ExecutiveScreenState extends State<ExecutiveScreen> {
  ExecutiveSnapshot? _snapshot;
  List<ExecutiveAlert> _alerts = const [];
  List<TrendPoint> _trend = const [];
  bool _loading = true;
  String? _error;

  static const List<String> _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static const Map<String, String> _sectionLabels = {
    'adt': 'Bed board',
    'facilities': 'Facilities',
    'pharmacy': 'Pharmacy',
    'billing': 'Billing / Claims',
    'procurement': 'Procurement',
    'audit': 'Audit Log',
    'triage': 'Triage & Queue',
    'orders': 'Orders (CPOE)',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final snapshot = await widget.repo.loadSnapshot();
      final alerts = await widget.repo.alerts();
      final trend = await widget.repo.dailyEncounterTrend();
      if (!mounted) return;
      setState(() {
        _snapshot = snapshot;
        _alerts = alerts;
        _trend = trend;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String _asOf(DateTime value) {
    return '${value.day} ${_months[value.month - 1]} ${value.year}, '
        '${_two(value.hour)}:${_two(value.minute)}';
  }

  static String _ghs(double value) => 'GHS ${value.toStringAsFixed(2)}';

  static Color _occupancyColor(double percent) {
    if (percent >= 95) return KlonnColors.red;
    if (percent >= 85) return KlonnColors.gold;
    return KlonnColors.green;
  }

  static KTone _occupancyTone(double percent) {
    if (percent >= 95) return KTone.critical;
    if (percent >= 85) return KTone.warning;
    return KTone.positive;
  }

  static KTone _severityTone(ExecutiveAlertSeverity severity) =>
      switch (severity) {
        ExecutiveAlertSeverity.critical => KTone.critical,
        ExecutiveAlertSeverity.warning => KTone.warning,
        ExecutiveAlertSeverity.info => KTone.info,
      };

  static IconData _alertIcon(String target) => switch (target) {
    'adt' => Icons.king_bed_outlined,
    'facilities' => Icons.cleaning_services_outlined,
    'pharmacy' => Icons.local_pharmacy_outlined,
    'billing' => Icons.receipt_long_outlined,
    'procurement' => Icons.shopping_cart_outlined,
    'triage' => Icons.queue_play_next_outlined,
    'orders' => Icons.edit_note_outlined,
    _ => Icons.shield_outlined,
  };

  @override
  Widget build(BuildContext context) {
    if (_loading && _snapshot == null) {
      return const SizedBox(
        height: 360,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (_error != null && _snapshot == null) {
      return SizedBox(
        height: 260,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.cloud_off_outlined,
                size: 30,
                color: KlonnColors.ink3,
              ),
              const SizedBox(height: 12),
              Text('Overview unavailable: $_error', style: KlonnText.muted),
              const SizedBox(height: 14),
              KButton('Retry', kind: KButtonKind.primary, onTap: _load),
            ],
          ),
        ),
      );
    }

    final snap = _snapshot!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(snap),
        if (_loading)
          const LinearProgressIndicator(
            minHeight: 2,
            color: KlonnColors.teal,
            backgroundColor: KlonnColors.tealSoft,
          ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: KlonnColors.redSoft,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: KlonnColors.red.withValues(alpha: 0.25),
              ),
            ),
            child: Text(
              'Refresh failed: $_error',
              style: const TextStyle(fontSize: 11.5, color: KlonnColors.red),
            ),
          ),
        ],
        const SizedBox(height: 18),
        _headlineStats(snap),
        const SizedBox(height: 10),
        _supportingStats(snap),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 5, child: _wardPanel(snap)),
            const SizedBox(width: 14),
            Expanded(flex: 5, child: _alertsPanel()),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 6, child: _trendPanel()),
            const SizedBox(width: 14),
            Expanded(flex: 4, child: _servicePanel(snap)),
          ],
        ),
      ],
    );
  }

  Widget _header(ExecutiveSnapshot snap) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('EXECUTIVE OVERVIEW', style: KlonnText.cap),
              const SizedBox(height: 6),
              const Text(
                'Operations at a glance',
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                "St. Aidan's District Hospital · Main Campus · as of ${_asOf(snap.asOf)}",
                style: KlonnText.muted,
              ),
            ],
          ),
        ),
        const KStatus('Live · local', tone: KTone.brand),
        const SizedBox(width: 8),
        KButton(
          'Refresh',
          icon: Icons.refresh_outlined,
          onTap: _loading ? null : _load,
        ),
      ],
    );
  }

  Widget _headlineStats(ExecutiveSnapshot snap) {
    return KStatStrip(
      stats: [
        KStat(
          label: 'Active encounters',
          value: '${snap.activeEncounters}',
          detail: '${snap.admissionsToday} admitted today',
          icon: Icons.medical_information_outlined,
        ),
        KStat(
          label: 'Bed occupancy',
          value: '${snap.occupancyPercent.toStringAsFixed(0)}%',
          detail: '${snap.occupiedBeds} of ${snap.totalBeds} beds',
          valueColor: _occupancyColor(snap.occupancyPercent),
          icon: Icons.king_bed_outlined,
        ),
        KStat(
          label: 'Admissions today',
          value: '${snap.admissionsToday}',
          detail: '${snap.dischargesToday} discharged',
          icon: Icons.login_outlined,
        ),
        KStat(
          label: 'Waiting queue',
          value: '${snap.queueLength}',
          detail: 'longest ${snap.longestWaitMinutes} min',
          valueColor: snap.longestWaitMinutes > 60 ? KlonnColors.gold : null,
          icon: Icons.queue_play_next_outlined,
        ),
        KStat(
          label: 'Open incidents',
          value: '${snap.openIncidents}',
          detail: '${snap.unreadNotifications} unread notices',
          valueColor: snap.openIncidents > 0 ? KlonnColors.red : null,
          icon: Icons.shield_outlined,
        ),
      ],
    );
  }

  Widget _supportingStats(ExecutiveSnapshot snap) {
    return KStatStrip(
      stats: [
        KStat(
          label: 'Pending orders',
          value: '${snap.pendingOrders}',
          detail: '${snap.imagingPending} imaging',
          icon: Icons.edit_note_outlined,
        ),
        KStat(
          label: 'Overdue tasks',
          value: '${snap.overdueTasks}',
          detail: 'care plan actions past due',
          valueColor: snap.overdueTasks > 0 ? KlonnColors.gold : null,
          icon: Icons.schedule_outlined,
        ),
        KStat(
          label: 'Specimens in flight',
          value: '${snap.labSpecimensInFlight}',
          detail: 'collected, not resulted',
          icon: Icons.biotech_outlined,
        ),
        KStat(
          label: 'Low stock items',
          value: '${snap.lowStockItems}',
          detail: '${snap.expiredBatches} expired batches',
          valueColor: snap.lowStockItems > 0 ? KlonnColors.red : null,
          icon: Icons.inventory_2_outlined,
        ),
        KStat(
          label: 'Outstanding bills',
          value: _ghs(snap.outstandingPatientBills),
          detail: '${snap.claimsSubmitted} claims submitted',
          icon: Icons.receipt_long_outlined,
        ),
      ],
    );
  }

  Widget _wardPanel(ExecutiveSnapshot snap) {
    return KPanel(
      title: 'Ward occupancy',
      caption:
          '${snap.totalBeds} beds · ${snap.availableBeds} available · '
          '${snap.awaitingCleaningBeds} in turnaround',
      action: KStatus(
        '${snap.occupancyPercent.toStringAsFixed(0)}% occupied',
        tone: _occupancyTone(snap.occupancyPercent),
      ),
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
      child: snap.wards.isEmpty
          ? const KEmptyState(
              icon: Icons.king_bed_outlined,
              title: 'No beds registered',
              message: 'The ward census appears once beds are configured.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final ward in snap.wards) _wardRow(ward),
                const SizedBox(height: 8),
                _occupancyLegend(),
              ],
            ),
    );
  }

  Widget _wardRow(WardOccupancy ward) {
    final percent = ward.occupancyPercent;
    final color = _occupancyColor(percent);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  ward.ward,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                '${ward.occupied}/${ward.patientBeds} · '
                '${percent.toStringAsFixed(0)}%',
                style: KlonnText.muted,
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 10,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Container(color: KlonnColors.surfaceHover),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: (percent / 100).clamp(0.0, 1.0).toDouble(),
                      child: Container(color: color),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${ward.available} available · ${ward.awaitingCleaning} turnaround'
            ' · ${ward.outOfService} out of service',
            style: KlonnText.cap,
          ),
        ],
      ),
    );
  }

  Widget _occupancyLegend() {
    return Row(
      children: [
        _legendDot(KlonnColors.green, 'Healthy <85%'),
        const SizedBox(width: 14),
        _legendDot(KlonnColors.gold, 'Watch 85-94%'),
        const SizedBox(width: 14),
        _legendDot(KlonnColors.red, 'Critical >=95%'),
      ],
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(label, style: KlonnText.cap),
      ],
    );
  }

  Widget _alertsPanel() {
    return KPanel(
      title: 'Actionable alerts',
      caption: 'Derived from live local thresholds',
      action: KStatus(
        _alerts.isEmpty ? 'All clear' : '${_alerts.length} open',
        tone: _alerts.isEmpty ? KTone.positive : KTone.warning,
      ),
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
      child: SizedBox(
        height: 330,
        child: _alerts.isEmpty
            ? const KEmptyState(
                icon: Icons.check_circle_outline,
                title: 'No active alerts',
                message: 'All monitored areas are within threshold.',
              )
            : SingleChildScrollView(
                child: Column(
                  children: [for (final alert in _alerts) _alertRow(alert)],
                ),
              ),
      ),
    );
  }

  Widget _alertRow(ExecutiveAlert alert) {
    final color = switch (alert.severity) {
      ExecutiveAlertSeverity.critical => KlonnColors.red,
      ExecutiveAlertSeverity.warning => KlonnColors.gold,
      ExecutiveAlertSeverity.info => KlonnColors.blue,
    };
    final section = _sectionLabels[alert.target] ?? alert.target;
    return InkWell(
      onTap: widget.onAlertTap == null ? null : () => widget.onAlertTap!(alert),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: KlonnColors.line)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(_alertIcon(alert.target), size: 16, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    alert.title,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(alert.detail, style: KlonnText.muted),
                  const SizedBox(height: 5),
                  Text('Open $section', style: KlonnText.cap),
                ],
              ),
            ),
            const SizedBox(width: 8),
            KStatus(alert.severity.label, tone: _severityTone(alert.severity)),
          ],
        ),
      ),
    );
  }

  Widget _trendPanel() {
    final total = _trend.fold<int>(0, (sum, p) => sum + p.count);
    final peak = _trend.fold<int>(0, (max, p) => p.count > max ? p.count : max);
    return KPanel(
      title: 'Encounter trend',
      caption: 'Admissions by day · last ${_trend.length} days',
      action: KStatus('$total total', tone: KTone.brand),
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
      child: _trend.isEmpty || peak == 0
          ? const KEmptyState(
              icon: Icons.show_chart,
              title: 'No encounters in this period',
              message: 'Daily admissions appear as encounters are recorded.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: 150, child: _trendChart(peak)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text('Peak $peak admissions', style: KlonnText.muted),
                    const Spacer(),
                    Text('Adjusted daily', style: KlonnText.cap),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _trendChart(int peak) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final point in _trend) ...[
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                children: [
                  Text('${point.count}', style: KlonnText.cap),
                  const SizedBox(height: 4),
                  Expanded(
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        width: double.infinity,
                        height: point.count == 0
                            ? 2
                            : 2 + (point.count / peak) * 88,
                        decoration: BoxDecoration(
                          color: KlonnColors.teal.withValues(alpha: 0.85),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(point.label, style: KlonnText.cap),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _servicePanel(ExecutiveSnapshot snap) {
    return KPanel(
      title: 'Service load',
      caption: 'Clinical, supply and finance queues',
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
      child: SizedBox(
        height: 330,
        child: SingleChildScrollView(
          child: Column(
            children: [
              _metricRow('Pending orders', '${snap.pendingOrders}'),
              _metricRow('Overdue tasks', '${snap.overdueTasks}'),
              _metricRow('Imaging pending', '${snap.imagingPending}'),
              _metricRow('Specimens in flight', '${snap.labSpecimensInFlight}'),
              _metricRow('Low stock items', '${snap.lowStockItems}'),
              _metricRow('Expired batches', '${snap.expiredBatches}'),
              _metricRow('Open requisitions', '${snap.openRequisitions}'),
              _metricRow('Purchase orders', '${snap.pendingPurchaseOrders}'),
              _metricRow(
                'Claims submitted',
                _ghs(snap.claimsSubmittedValue),
                detail: '${snap.claimsSubmitted} claims',
              ),
              _metricRow(
                'Claims approved',
                _ghs(snap.claimsApprovedValue),
                detail: '${snap.claimsApproved} claims',
              ),
              _metricRow(
                'Claims rejected',
                _ghs(snap.claimsRejectedValue),
                detail: '${snap.claimsRejected} claims',
              ),
              _metricRow('Quality off track', '${snap.offTrackIndicators}'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _metricRow(String label, String value, {String? detail}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: KlonnColors.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: KlonnText.muted),
                if (detail != null) Text(detail, style: KlonnText.cap),
              ],
            ),
          ),
          Text(
            value,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../theme/klonn_theme.dart';
import '../widgets/widgets.dart';

class DashboardScreen extends StatelessWidget {
  final String roleName;
  final VoidCallback onOpenChart;
  final VoidCallback onPreview;
  final void Function(String msg) onToast;
  const DashboardScreen({
    super.key,
    required this.roleName,
    required this.onOpenChart,
    required this.onPreview,
    required this.onToast,
  });

  @override
  Widget build(BuildContext context) {
    final last = roleName.split(' ').last;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHead(
          title: 'Good afternoon, $last',
          subtitle: 'Medical Ward · 34 patients admitted',
          actions: [
            KButton('Preview rule changes', onTap: onPreview),
            KButton('Open patient chart', kind: KButtonKind.primary, onTap: onOpenChart),
          ],
        ),
        LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 1000;
          final cols = wide ? 4 : 2;
          final cards = _statCards(context);
          return Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              for (final card in cards)
                SizedBox(width: (c.maxWidth - (cols - 1) * 16) / cols, child: card),
            ],
          );
        }),
        const SizedBox(height: 20),
        const _TodayWorklist(),
      ],
    );
  }

  List<Widget> _statCards(BuildContext context) {
    return [
      _StatCard(caption: 'Patients today', value: '34', detail: '12 admitted · 8 discharged', delta: '+4 vs yesterday'),
      _StatCard(caption: 'Pending orders', value: '7', detail: '2 due within the hour', delta: 'on time'),
      _StatCard(caption: 'Critical results', value: '3', detail: 'Unacknowledged', valueColor: KlonnColors.red),
      _StatCard(caption: 'Sync status', value: 'Healthy', detail: '3 nodes · LAN · 12s ago', valueColor: KlonnColors.green, small: true),
    ];
  }
}

class _StatCard extends StatelessWidget {
  final String caption, value, detail;
  final String? delta;
  final Color? valueColor;
  final bool small;
  const _StatCard({
    required this.caption,
    required this.value,
    required this.detail,
    this.delta,
    this.valueColor,
    this.small = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: KlonnColors.surface,
        borderRadius: BorderRadius.circular(KlonnTheme.radius),
        border: Border.all(color: KlonnColors.line),
        boxShadow: const [
          BoxShadow(color: Color(0x0D10202A), blurRadius: 34, offset: Offset(0, 10)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(caption.toUpperCase(), style: KlonnText.cap),
          Padding(
            padding: EdgeInsets.only(top: small ? 8 : 8, bottom: 2),
            child: Text(value,
                style: TextStyle(
                    fontSize: small ? 20 : 27,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.5,
                    color: valueColor ?? KlonnColors.ink)),
          ),
          Text(detail, style: const TextStyle(fontSize: 11, color: KlonnColors.ink2)),
          if (delta != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: KlonnColors.greenSoft,
                borderRadius: BorderRadius.circular(100),
              ),
              child: Text(delta!,
                  style: const TextStyle(
                      fontSize: 10.5, fontWeight: FontWeight.w700, color: KlonnColors.green)),
            ),
          ],
        ],
      ),
    );
  }
}

class _TodayWorklist extends StatelessWidget {
  const _TodayWorklist();

  @override
  Widget build(BuildContext context) {
    return KCard(
      title: 'Today at a glance',
      caption: 'Medical Ward · live',
      child: KTable(
        columns: const ['Patient', 'Location', 'Status'],
        rows: [
          [const Text('Kwame Mensah · 54M'), const Text('Bed 04 · Medical'), const DotText('Stable · rounding', color: KlonnColors.green)],
          [const Text('Ama Serwaa · 31F'), const Text('Bed 11 · Medical'), const DotText('Critical result pending', color: KlonnColors.red, bold: true)],
          [const Text('Yaw Boateng · 67M'), const Text('Bed 18 · Medical'), const DotText('Awaiting discharge summary', color: KlonnColors.gold)],
        ],
      ),
    );
  }
}

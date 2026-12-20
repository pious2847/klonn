import 'package:flutter/material.dart';

import '../theme/klonn_theme.dart';
import '../widgets/widgets.dart';

class SyncScreen extends StatelessWidget {
  final void Function(String msg) onToast;
  const SyncScreen({super.key, required this.onToast});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHead(
          title: 'Sync & Nodes',
          subtitle: '3 workstations on the facility LAN · cloud bridge active when internet is available',
          actions: [KButton('Simulate WAN outage', onTap: () => onToast('Simulated WAN outage — nodes continue locally'))],
        ),
        KCard(
          title: 'Nodes',
          caption: 'Every workstation keeps a replica',
          child: Column(
            children: const [
              _NodeRow('Workstation 04 (this device)', 'Last sync 12s · outbox 0', false),
              _NodeRow('Workstation 07 · Nursing', 'Last sync 18s · outbox 2', false),
              _NodeRow('Lab terminal 02', 'Offline 34 min · outbox 5', true),
            ],
          ),
        ),
      ],
    );
  }
}

class _NodeRow extends StatelessWidget {
  final String name, sub;
  final bool offline;
  const _NodeRow(this.name, this.sub, this.offline);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: offline ? KlonnColors.red : KlonnColors.green,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                Text(sub, style: const TextStyle(fontSize: 11, color: KlonnColors.ink2)),
              ],
            ),
          ),
          const KButton('Details', kind: KButtonKind.ghost, onTap: null),
        ],
      ),
    );
  }
}

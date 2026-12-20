import 'package:flutter/material.dart';

import '../theme/klonn_theme.dart';
import '../widgets/widgets.dart';

/// Entitlement & clinical continuity — the hard invariant the user demanded:
/// a lapsed licence never logs anyone out; clinical care is identical.
class ContinuityScreen extends StatelessWidget {
  final bool expired;
  final VoidCallback onToggleExpiry;
  final void Function(String msg) onToast;
  const ContinuityScreen({
    super.key,
    required this.expired,
    required this.onToggleExpiry,
    required this.onToast,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHead(
          title: 'Entitlement & Clinical Continuity',
          subtitle: 'License expiry never removes clinical capability — hard invariant',
          actions: [
            KButton(
              expired ? 'Simulate renewal' : 'Simulate license expiry',
              kind: expired ? KButtonKind.primary : KButtonKind.danger,
              onTap: onToggleExpiry,
            ),
          ],
        ),
        Row(
          children: [
            StatusChip(expired ? 'EXPIRED_CONTINUITY' : 'ACTIVE', tone: expired ? ChipTone.warn : ChipTone.ok),
            const SizedBox(width: 10),
            Text(expired ? 'Commercial features degraded · care unchanged' : 'Licensed · 214 days remaining',
                style: const TextStyle(fontSize: 12, color: KlonnColors.ink2)),
          ],
        ),
        const SizedBox(height: 16),
        KCard(
          title: 'What stays the same when the licence lapses',
          caption: 'Prohibited: auto-logout · lockout · data deletion · work loss · mid-procedure termination',
          child: Column(
            children: [
              _inv('Chart, orders, medications, results', 'identical'),
              _inv('Emergency break-glass access', 'always available'),
              _inv('Local offline sync', 'continues'),
              _inv('Audit logging', 'continues'),
              _inv('Commercial features (new modules, hosted analytics)', expired ? 'paused' : 'active',
                  muted: expired),
            ],
          ),
        ),
        const SizedBox(height: 16),
        KCard(
          title: 'When expired',
          caption: 'Every session writes an audit event',
          child: Row(
            children: [
              const Icon(Icons.receipt_long_outlined, size: 18, color: KlonnColors.ink2),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Each session records expired_but_in_use — the facility keeps caring, the vendor sees the use, the regulator sees a reasoned safety decision.',
                  style: TextStyle(fontSize: 12, color: KlonnColors.ink2, height: 1.5),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _inv(String label, String state, {bool muted = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(Icons.check_circle, size: 17, color: muted ? KlonnColors.ink3 : KlonnColors.green),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5))),
          Text(state,
              style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: muted ? KlonnColors.ink3 : KlonnColors.green)),
        ],
      ),
    );
  }
}

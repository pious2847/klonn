import 'package:flutter/material.dart';

import '../theme/klonn_theme.dart';
import '../widgets/widgets.dart';

/// Conflict Review — proves the abstention model: safety conflicts are held
/// for a named human reviewer and never auto-resolved.
class ConflictsScreen extends StatelessWidget {
  final void Function(String msg) onToast;
  const ConflictsScreen({super.key, required this.onToast});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHead(
          title: 'Conflict Review',
          subtitle: 'Safety conflicts abstain to an accountable reviewer — never auto-resolved',
        ),
        KCard(
          title: 'Open conflicts · 2',
          caption: 'Held from auto-merge',
          child: Column(
            children: [
              _Conflict(
                title: 'Allergy · Penicillin',
                detail: 'Two offline nodes recorded different reactions (rash vs anaphylaxis) at 13:10 and 13:12. Pharmacist review required.',
                tone: KlonnColors.red,
                onAct: () => onToast('Review assigned to pharmacist · SLA 30 min'),
                action: 'Assign pharmacist',
              ),
              const Divider(height: 22),
              _Conflict(
                title: 'Medication dose · Ceftriaxone',
                detail: 'Dose differs between ward terminal and nursing workstation. Highest-status value flagged; held for pharmacist.',
                tone: KlonnColors.gold,
                onAct: () => onToast('Both candidates retained for audit'),
                action: 'Keep both',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Conflict extends StatelessWidget {
  final String title, detail, action;
  final Color tone;
  final VoidCallback onAct;
  const _Conflict({
    required this.title,
    required this.detail,
    required this.tone,
    required this.onAct,
    required this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 8,
          height: 8,
          margin: const EdgeInsets.only(top: 5, right: 10),
          decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text(detail, style: const TextStyle(fontSize: 12, color: KlonnColors.ink2, height: 1.5)),
            ],
          ),
        ),
        const SizedBox(width: 12),
        KButton(action, onTap: onAct),
      ],
    );
  }
}

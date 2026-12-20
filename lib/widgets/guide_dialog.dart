import 'package:flutter/material.dart';

import '../theme/klonn_theme.dart';

/// First-run onboarding, presented as a dismissible modal. Shown once per
/// install (persisted), and re-openable any time from the sidebar "?" button.
class GuideDialog extends StatelessWidget {
  final VoidCallback onDismiss;
  const GuideDialog({super.key, required this.onDismiss});

  static const _steps = [
    ('Offline first', 'Every workstation keeps a replica; work continues on the LAN with no internet. Sync resumes automatically when connectivity returns.'),
    ('Permissions follow the facility', 'Switch role (bottom of the sidebar) to preview what each person can see and do. The facility defines the rules.'),
    ('Clinical safety wins', 'An expired licence never logs anyone out — care continues and commercial features pause. That is a tested invariant.'),
    ('Conflicts are never guessed', 'Safety-critical disagreements are held for a named human reviewer and are never auto-resolved.'),
    ('Collapse the sidebar', 'Use the collapse button or Ctrl+B — icons shrink and hover shows a tooltip with the label.'),
  ];

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: KlonnColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      gradient: const LinearGradient(
                        colors: [KlonnColors.teal, Color(0xFF37A9AD)],
                      ),
                    ),
                    child: const Text('K',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17)),
                  ),
                  const SizedBox(width: 12),
                  const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Quick guide — Klonn',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      Text('by Tovo Labs · a 60-second tour',
                          style: TextStyle(fontSize: 11.5, color: KlonnColors.ink3)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'A 60-second tour of what makes this system different.',
                style: TextStyle(fontSize: 12.5, color: KlonnColors.ink2),
              ),
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (var i = 0; i < _steps.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 20,
                                height: 20,
                                alignment: Alignment.center,
                                decoration: const BoxDecoration(
                                  color: KlonnColors.tealSoft,
                                  shape: BoxShape.circle,
                                ),
                                child: Text('${i + 1}',
                                    style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: KlonnColors.tealDark)),
                              ),
                              const SizedBox(width: 11),
                              Expanded(
                                child: RichText(
                                  text: TextSpan(
                                    style: const TextStyle(
                                        fontSize: 12.5,
                                        height: 1.5,
                                        color: KlonnColors.ink2,
                                        fontFamily: 'Segoe UI'),
                                    children: [
                                      TextSpan(
                                        text: '${_steps[i].$1}. ',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700, color: KlonnColors.ink),
                                      ),
                                      TextSpan(text: _steps[i].$2),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  FilledButton(
                    onPressed: onDismiss,
                    style: FilledButton.styleFrom(
                      backgroundColor: KlonnColors.teal,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    ),
                    child: const Text('Got it', style: TextStyle(fontSize: 12.5)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

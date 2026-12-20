import 'package:flutter/material.dart';

import '../theme/klonn_theme.dart';

/// Time-limited emergency access outside the caller's normal role.
/// Always logged, never crosses a tenant boundary.
class BreakGlassDialog extends StatelessWidget {
  final VoidCallback onGrant;
  const BreakGlassDialog({super.key, required this.onGrant});

  @override
  Widget build(BuildContext context) {
    final reasonCtrl = TextEditingController(text: 'Cardiac arrest — covering nurse absent');
    return Dialog(
      backgroundColor: KlonnColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Emergency break-glass access',
                  style: TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w700, color: KlonnColors.red)),
              const SizedBox(height: 8),
              const Text(
                'This grants time-limited access outside your normal role and is fully logged for mandatory review. It never crosses a tenant boundary.',
                style: TextStyle(fontSize: 12.5, color: KlonnColors.ink2, height: 1.5),
              ),
              const SizedBox(height: 14),
              const Text('Patient record', style: KlonnText.cap),
              const SizedBox(height: 5),
              TextField(
                controller: TextEditingController(text: 'P-102 · Kwame Mensah'),
                decoration: const InputDecoration(isDense: true),
              ),
              const SizedBox(height: 12),
              const Text('Reason (required)', style: KlonnText.cap),
              const SizedBox(height: 5),
              TextField(
                controller: reasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(isDense: true),
              ),
              const SizedBox(height: 12),
              const Text('Duration', style: KlonnText.cap),
              const SizedBox(height: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: KlonnColors.line),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: '4 hours (default)',
                    isExpanded: true,
                    style: const TextStyle(fontSize: 12.5, color: KlonnColors.ink, fontFamily: 'Segoe UI'),
                    items: const [
                      DropdownMenuItem(value: '2 hours', child: Text('2 hours')),
                      DropdownMenuItem(value: '4 hours (default)', child: Text('4 hours (default)')),
                    ],
                    onChanged: null,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                decoration: BoxDecoration(
                  color: KlonnColors.redSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Privacy team will be alerted. A post-review is mandatory.',
                  style: TextStyle(fontSize: 11.5, color: KlonnColors.red),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel',
                        style: TextStyle(fontSize: 12.5, color: KlonnColors.ink2)),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: onGrant,
                    style: FilledButton.styleFrom(
                      backgroundColor: KlonnColors.red,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    ),
                    child: const Text('Grant emergency access',
                        style: TextStyle(fontSize: 12.5)),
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

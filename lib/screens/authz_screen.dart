import 'package:flutter/material.dart';

import '../authz/authz_models.dart';
import '../state/app_state.dart';
import '../theme/klonn_theme.dart';
import '../widgets/widgets.dart';

/// Access & Roles — a live view of the two-engine authorization model.
/// Changing the context controls (purpose, MFA, device trust, stale policy)
/// re-evaluates real decisions for the current role and shows the policy ID
/// that fired, so facility admins can see exactly what a rule would do.
class AuthzScreen extends StatelessWidget {
  final AppState app;
  final void Function(String msg) onToast;
  const AuthzScreen({super.key, required this.app, required this.onToast});

  @override
  Widget build(BuildContext context) {
    // Evaluate once per build for every action we display.
    final viewRecord = app.decide(action: 'viewRecord', patientId: 'p-102');
    final viewSensitive = app.decide(action: 'viewSensitive', patientId: 'p-102');
    final metadata = app.decide(action: 'viewFacilityMetadata', facility: 'fac-a');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHead(
          title: 'Access & Roles',
          subtitle: 'Facility-configurable rules · role templates + relationships + context · dry-run before activation',
          actions: [
            KButton('Dry-run changes', onTap: () => onToast('Dry-run: no rule change applied')),
          ],
        ),
        LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 980;
          final left = Column(
            children: [
              KCard(
                title: 'Live decision context',
                caption: 'Dry-run controls — changes apply only to this preview',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Purpose of use', style: KlonnText.cap),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final p in ['treatment', 'billing', 'emergency', 'administration'])
                          _ChoiceChip(
                            label: p,
                            selected: app.purposeOfUse == p,
                            onTap: () => app.setPurpose(p),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    _Toggle(
                      label: 'MFA completed',
                      value: app.mfa,
                      onTap: app.toggleMfa,
                    ),
                    _Toggle(
                      label: 'Trusted device',
                      value: app.trustedDevice,
                      onTap: app.toggleTrusted,
                    ),
                    _Toggle(
                      label: 'Offline policy snapshot stale (30 days)',
                      value: app.stalePolicy,
                      onTap: app.toggleStale,
                    ),
                  ],
                ),
              ),
            ],
          );
          final right = Column(
            children: [
              KCard(
                title: 'Effective permissions · ${app.role.name}',
                caption: '${app.role.role} · user ${app.role.authzUserId}',
                child: Column(
                  children: [
                    _DecisionRow('viewRecord · P-102', viewRecord),
                    _DecisionRow('viewSensitive · P-102', viewSensitive),
                    _DecisionRow('viewFacilityMetadata · fac-a', metadata),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              KCard(
                title: 'How a decision is made',
                caption: 'Two engines, one decision · default-deny · forbid always wins',
                child: const Text(
                  'A relationship graph answers which records this person may reach; a policy engine answers under what conditions and which fields are masked. '
                  'Emergency break-glass crosses the facility boundary but never the tenant boundary. Every decision carries a policy ID and a reason, written to the audit log.',
                  style: TextStyle(fontSize: 12, color: KlonnColors.ink2, height: 1.55),
                ),
              ),
            ],
          );
          if (wide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: left),
                const SizedBox(width: 16),
                Expanded(child: right),
              ],
            );
          }
          return Column(children: [left, const SizedBox(height: 16), right]);
        }),
      ],
    );
  }
}

class _ChoiceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _ChoiceChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? KlonnColors.tealSoft : KlonnColors.line2,
      borderRadius: BorderRadius.circular(100),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(100),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(100),
            border: Border.all(color: selected ? KlonnColors.teal : KlonnColors.line),
          ),
          child: Text(label,
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? KlonnColors.tealDark : KlonnColors.ink2)),
        ),
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  final String label;
  final bool value;
  final VoidCallback onTap;
  const _Toggle({required this.label, required this.value, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: InkWell(
        onTap: onTap,
        child: Row(
          children: [
            Icon(value ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 17, color: value ? KlonnColors.green : KlonnColors.ink3),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label, style: const TextStyle(fontSize: 12.5)),
            ),
            Text(value ? 'on' : 'off',
                style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: value ? KlonnColors.green : KlonnColors.ink3)),
          ],
        ),
      ),
    );
  }
}

class _DecisionRow extends StatelessWidget {
  final String label;
  final AuthzDecision decision;
  const _DecisionRow(this.label, this.decision);

  @override
  Widget build(BuildContext context) {
    final allowed = decision.allowed;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(allowed ? Icons.check_circle : Icons.block,
              size: 17, color: allowed ? KlonnColors.green : KlonnColors.red),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text('${decision.policyId} · ${decision.reason}',
                    style: const TextStyle(fontSize: 11, color: KlonnColors.ink2)),
              ],
            ),
          ),
          StatusChip(allowed ? 'ALLOW' : 'DENY',
              tone: allowed ? ChipTone.ok : ChipTone.off),
        ],
      ),
    );
  }
}

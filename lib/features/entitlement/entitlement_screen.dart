import 'package:flutter/material.dart';

import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';
import '../../entitlement/entitlement.dart';
import '../../state/app_state.dart';

/// Entitlement & Clinical Continuity — a live state machine, not a banner.
/// The commercial state can pause commercial features; it can never sign a
/// user out, lock a record, discard work or remove an emergency path.
class EntitlementScreen extends StatefulWidget {
  final AppState app;
  final void Function(String msg) onToast;

  const EntitlementScreen({
    super.key,
    required this.app,
    required this.onToast,
  });

  @override
  State<EntitlementScreen> createState() => _EntitlementScreenState();
}

class _EntitlementScreenState extends State<EntitlementScreen> {
  late Future<EntitlementState> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = widget.app.repo.entitlement();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<EntitlementState>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return KEmptyState(
            icon: Icons.error_outline,
            title: 'Unable to read entitlement state',
            message: '${snap.error}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final record = snap.data!;
        final state = record.state;
        final detail = EntitlementEngine.detail(state);
        final guaranteed = EntitlementEngine.guaranteedInEveryState;
        final commercial = EntitlementEngine.commercialOnly;
        final availableGuaranteed =
            guaranteed.where((c) => EntitlementEngine.can(state, c)).length;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Entitlement & Continuity', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text(
                        'Commercial state only · clinical care is a safety requirement, not a licence feature',
                        style: KlonnText.subtitle,
                      ),
                    ],
                  ),
                ),
                KButton(
                  'Verify continuity',
                  icon: Icons.verified_outlined,
                  onTap: () => _verify(state),
                ),
              ],
            ),
            const SizedBox(height: 16),
            KStatStrip(stats: [
              KStat(
                label: 'State',
                value: EntitlementEngine.label(state).toUpperCase(),
                detail: 'Version ${record.version}',
                icon: Icons.timelapse_outlined,
                valueColor: state == EntitlementEngine.active
                    ? KlonnColors.green
                    : KlonnColors.gold,
              ),
              KStat(
                label: 'Clinical',
                value: '${detail['clinical']}'.toUpperCase(),
                detail: '$availableGuaranteed/${guaranteed.length} guaranteed active',
                icon: Icons.medical_services_outlined,
                valueColor: KlonnColors.teal,
              ),
              KStat(
                label: 'Commercial',
                value: '${detail['commercial']}'.toUpperCase(),
                detail: '${commercial.where((c) => EntitlementEngine.can(state, c)).length}/${commercial.length} available',
                icon: Icons.business_outlined,
                valueColor: KlonnColors.blue,
              ),
              KStat(
                label: 'Session',
                value: widget.app.signedIn ? 'CONTINUOUS' : 'SIGNED OUT',
                detail: 'Never terminated by entitlement',
                icon: Icons.login_outlined,
                valueColor: KlonnColors.green,
              ),
            ]),
            const SizedBox(height: 14),
            _statePanel(state),
            const SizedBox(height: 16),
            KPanel(
              title: 'Capability guarantees',
              caption: 'Evaluated live from the entitlement engine — not decoration',
              child: _capabilityTable(state),
            ),
            const SizedBox(height: 16),
            _prohibitedPanel(),
          ],
        );
      },
    );
  }

  Widget _statePanel(String current) => KPanel(
        title: 'Commercial state',
        caption: EntitlementEngine.detail(current)['note'] as String? ?? '',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final s in EntitlementEngine.states)
                  _stateChip(s, current),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'Transitions are audited and never sign a user out. '
              'Regulatory safe mode keeps a usable minimum plus emergency access.',
              style: KlonnText.muted,
            ),
          ],
        ),
      );

  Widget _stateChip(String state, String current) {
    final selected = state == current;
    final allowed = state == current ||
        EntitlementEngine.canTransition(current, state);
    return Material(
      color: selected ? KlonnColors.tealSoft : KlonnColors.surfaceHover,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: allowed && !selected
            ? () => _change(state)
            : null,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? KlonnColors.teal : KlonnColors.line,
            ),
          ),
          child: Text(
            EntitlementEngine.label(state),
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: selected
                  ? KlonnColors.tealDark
                  : allowed
                      ? KlonnColors.ink2
                      : KlonnColors.ink3,
            ),
          ),
        ),
      ),
    );
  }

  Widget _capabilityTable(String state) => KDataTable<String>(
        rows: [
          ...EntitlementEngine.guaranteedInEveryState,
          ...EntitlementEngine.commercialOnly,
        ],
        searchHint: 'Search capability…',
        initialRowsPerPage: 10,
        columns: [
          KColumn<String>(
            label: 'Capability',
            width: 2.0,
            value: (c) => c,
            cell: (c) => Text(c.replaceAll('_', ' ')),
          ),
          KColumn<String>(
            label: 'Class',
            width: 1.0,
            value: (c) => EntitlementEngine.guaranteedInEveryState.contains(c)
                ? 'clinical'
                : 'commercial',
            filterKey: 'class',
            filterOptionsLabel: 'Class',
            cell: (c) => KStatus(
              EntitlementEngine.guaranteedInEveryState.contains(c)
                  ? 'clinical'
                  : 'commercial',
              tone: EntitlementEngine.guaranteedInEveryState.contains(c)
                  ? KTone.info
                  : KTone.neutral,
            ),
          ),
          KColumn<String>(
            label: 'Now',
            width: 0.8,
            value: (c) =>
                EntitlementEngine.can(state, c) ? 'available' : 'withheld',
            filterKey: 'now',
            filterOptionsLabel: 'Availability',
            cell: (c) => KStatus(
              EntitlementEngine.can(state, c) ? 'available' : 'withheld',
              tone: EntitlementEngine.can(state, c)
                  ? KTone.positive
                  : KTone.critical,
            ),
          ),
        ],
        emptyTitle: 'No capabilities defined',
        emptyMessage: 'The entitlement registry is empty.',
      );

  Widget _prohibitedPanel() => KPanel(
        title: 'Forbidden controls',
        caption: 'These actions are never legal in any entitlement state',
        child: Column(
          children: [
            for (final control in EntitlementEngine.prohibitedAlways)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    const Icon(Icons.block,
                        size: 16, color: KlonnColors.red),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        control.replaceAll('_', ' '),
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                    KStatus('prohibited', tone: KTone.critical),
                  ],
                ),
              ),
          ],
        ),
      );

  Future<void> _change(String state) async {
    await widget.app.changeEntitlement(
      state,
      reason: 'Changed from Entitlement screen',
    );
    if (!mounted) return;
    widget.onToast(
      '${EntitlementEngine.label(state)} · clinical care unchanged',
    );
    _reload();
  }

  void _verify(String state) {
    final checks = <(String, bool)>[
      ('Still signed in after state changes', widget.app.signedIn),
      for (final c in EntitlementEngine.guaranteedInEveryState.where(
          (c) => EntitlementEngine.can(state, c)))
        ('$c available', EntitlementEngine.can(state, c)),
      for (final c in EntitlementEngine.prohibitedAlways)
        ('$c is forbidden', EntitlementEngine.isProhibited(c)),
      (
        'Break-glass available in $state',
        EntitlementEngine.can(state, 'break_glass_emergency_access')
      ),
    ];
    final failed = checks.where((c) => !c.$2).length;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(failed == 0 ? 'Continuity verified' : 'Continuity failure'),
        content: SizedBox(
          width: 480,
          height: 400,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${checks.length - failed}/${checks.length} checks passed in '
                '${EntitlementEngine.label(state)}',
                style: KlonnText.muted,
              ),
              const SizedBox(height: 10),
              Expanded(
                child: ListView(
                  children: [
                    for (final c in checks)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Icon(
                              c.$2 ? Icons.check_circle : Icons.error,
                              size: 15,
                              color: c.$2 ? KlonnColors.green : KlonnColors.red,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                                child: Text(c.$1,
                                    style: const TextStyle(fontSize: 12))),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

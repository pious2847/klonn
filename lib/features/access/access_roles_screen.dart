import 'dart:convert';

import 'package:flutter/material.dart';

import '../../authz/authz_engine.dart';
import '../../authz/authz_models.dart';
import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';
import '../../state/app_state.dart';

/// Access & Roles — a live, inspectable authorization console.
///
/// The facility can change only non-critical permits. Every rule carries a
/// reproducible dry-run vector, so an administrator can see the exact policy
/// that would fire before enabling or disabling it. Critical safety forbids
/// are readable but can never be switched off, from this screen or directly
/// in the database.
class AccessRolesScreen extends StatefulWidget {
  final AppState app;
  final void Function(String msg) onToast;

  const AccessRolesScreen({
    super.key,
    required this.app,
    required this.onToast,
  });

  @override
  State<AccessRolesScreen> createState() => _AccessRolesScreenState();
}

class _AccessRolesScreenState extends State<AccessRolesScreen> {
  late Future<List<FacilityRule>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = widget.app.repo.facilityRules();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<FacilityRule>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return KEmptyState(
            icon: Icons.error_outline,
            title: 'Unable to load facility rules',
            message: '${snap.error}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final rules = snap.data ?? <FacilityRule>[];
        final active = rules.where((r) => r.enabled).length;
        final disabled = rules.length - active;
        final critical = rules.where((r) => r.critical).length;
        final configurable = rules.length - critical;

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
                      Text('Access & Roles', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text(
                        'Two engines, one decision · forbids always win · default deny',
                        style: KlonnText.subtitle,
                      ),
                    ],
                  ),
                ),
                KButton(
                  'Dry-run all',
                  icon: Icons.play_arrow_outlined,
                  onTap: () => _dryRunAll(rules),
                ),
              ],
            ),
            const SizedBox(height: 16),
            KStatStrip(stats: [
              KStat(
                label: 'Rules',
                value: '${rules.length}',
                detail: 'Facility registry',
                icon: Icons.rule_outlined,
                valueColor: KlonnColors.blue,
              ),
              KStat(
                label: 'Active',
                value: '$active',
                detail: 'In force locally',
                icon: Icons.check_circle_outline,
                valueColor: KlonnColors.green,
              ),
              KStat(
                label: 'Locked',
                value: '$critical',
                detail: 'Safety rules · cannot disable',
                icon: Icons.lock_outline,
                valueColor: KlonnColors.gold,
              ),
              KStat(
                label: 'Disabled',
                value: '$disabled',
                detail: '$configurable configurable',
                icon: Icons.block,
                valueColor: KlonnColors.red,
              ),
            ]),
            const SizedBox(height: 14),
            _howPanel(),
            const SizedBox(height: 16),
            LayoutBuilder(builder: (context, constraints) {
              final left = _contextPanel();
              final right = _decisionPanel();
              if (constraints.maxWidth >= 1100) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: left),
                    const SizedBox(width: 16),
                    Expanded(child: right),
                  ],
                );
              }
              return Column(
                children: [
                  left,
                  const SizedBox(height: 16),
                  right,
                ],
              );
            }),
            const SizedBox(height: 16),
            _ruleTable(rules),
            const SizedBox(height: 16),
            _roleMatrix(),
          ],
        );
      },
    );
  }

  Widget _howPanel() => KPanel(
        title: 'How a decision is made',
        caption: 'Relationship graph supplies scope · policy engine supplies the condition and the reason',
        child: LayoutBuilder(builder: (context, constraints) {
          final cells = <Widget>[
            _howCell(
              '01 · Relationship graph',
              'Care-team membership, facility and tenant decide which records are reachable at all. Cross-tenant access is never permitted.',
            ),
            _howCell(
              '02 · Policy engine',
              'Forbids are evaluated first. Any forbid wins; otherwise a permit is required. Everything else is denied by default.',
            ),
            _howCell(
              '03 · Context + audit',
              'Purpose of use, MFA, device trust and policy freshness are checked at decision time. Every result carries a policy ID and a reason.',
            ),
          ];
          if (constraints.maxWidth >= 760) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < cells.length; i++) ...[
                  if (i > 0) const VerticalDivider(width: 26, color: KlonnColors.line),
                  Expanded(child: cells[i]),
                ],
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final cell in cells)
                Padding(padding: const EdgeInsets.only(bottom: 14), child: cell),
            ],
          );
        }),
      );

  Widget _howCell(String title, String body) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title.toUpperCase(), style: KlonnText.cap),
          const SizedBox(height: 7),
          Text(body, style: KlonnText.muted.copyWith(height: 1.5)),
        ],
      );

  Widget _contextPanel() => KPanel(
        title: 'Live decision context',
        caption: 'Changes apply to this session’s decisions and are recorded in the audit trail',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Purpose of use', style: KlonnText.cap),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final p in const [
                  'treatment',
                  'billing',
                  'emergency',
                  'administration'
                ])
                  _ChoiceChip(
                    label: p,
                    selected: widget.app.purposeOfUse == p,
                    onTap: () => widget.app.setPurpose(p),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            _Toggle(
              label: 'MFA completed',
              value: widget.app.mfa,
              onTap: widget.app.toggleMfa,
            ),
            _Toggle(
              label: 'Trusted device',
              value: widget.app.trustedDevice,
              onTap: widget.app.toggleTrusted,
            ),
            _Toggle(
              label: 'Offline policy snapshot stale (30 days)',
              value: widget.app.stalePolicy,
              onTap: widget.app.toggleStale,
            ),
          ],
        ),
      );

  Widget _decisionPanel() {
    final ctx = widget.app.context;
    final role = widget.app.role;
    final rows = <(String, AuthzDecision)>[
      ('viewRecord · p-102', widget.app.authz.evaluate(
          userId: role.authzUserId,
          action: 'viewRecord',
          patientId: 'p-102',
          ctx: ctx)),
      ('viewSensitive · p-102', widget.app.authz.evaluate(
          userId: role.authzUserId,
          action: 'viewSensitive',
          patientId: 'p-102',
          ctx: ctx)),
      ('viewFacilityMetadata · fac-a', widget.app.authz.evaluate(
          userId: role.authzUserId,
          action: 'viewFacilityMetadata',
          facility: 'fac-a',
          ctx: ctx)),
    ];
    return KPanel(
      title: 'Effective permissions · ${role.name}',
      caption: '${role.role} · user ${role.authzUserId}',
      child: Column(
        children: [
          for (final r in rows) _DecisionRow(r.$1, r.$2),
        ],
      ),
    );
  }

  Widget _ruleTable(List<FacilityRule> rules) {
    return KDataTable<FacilityRule>(
      rows: rules,
      searchHint: 'Search policy, name, scope…',
      onRowTap: (r) => _openRule(r),
      columns: [
        KColumn<FacilityRule>(
          label: 'Rule',
          width: 1.8,
          value: (r) => r.name,
          cell: (r) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(r.name, overflow: TextOverflow.ellipsis),
              Text(r.policyId, style: KlonnText.muted),
            ],
          ),
        ),
        KColumn<FacilityRule>(
          label: 'Effect',
          width: 0.8,
          value: (r) => r.effect,
          filterKey: 'effect',
          filterOptionsLabel: 'Effect',
          cell: (r) => KStatus(
            r.effect,
            tone: r.effect == 'forbid' ? KTone.critical : KTone.positive,
          ),
        ),
        KColumn<FacilityRule>(
          label: 'Scope',
          width: 1.0,
          value: (r) => r.scope,
          cell: (r) => Text(r.scope, style: KlonnText.muted),
        ),
        KColumn<FacilityRule>(
          label: 'Control',
          width: 1.0,
          value: (r) => r.critical ? 'locked' : 'configurable',
          filterKey: 'control',
          filterOptionsLabel: 'Control',
          cell: (r) => Row(
            children: [
              Icon(
                r.critical ? Icons.lock_outline : Icons.tune,
                size: 14,
                color: r.critical ? KlonnColors.gold : KlonnColors.ink3,
              ),
              const SizedBox(width: 6),
              Text(
                r.critical ? 'locked' : 'configurable',
                style: KlonnText.muted,
              ),
            ],
          ),
        ),
        KColumn<FacilityRule>(
          label: 'Status',
          width: 0.9,
          value: (r) => r.enabled ? 'enabled' : 'disabled',
          filterKey: 'status',
          filterOptionsLabel: 'Status',
          cell: (r) => KStatus(
            r.enabled ? 'enabled' : 'disabled',
            tone: r.enabled ? KTone.positive : KTone.neutral,
          ),
        ),
        KColumn<FacilityRule>(
          label: 'Version',
          width: 0.6,
          value: (r) => 'v${r.version}',
          cell: (r) => Text('v${r.version}', style: KlonnText.muted),
        ),
      ],
      trailingActions: (r) => PopupMenuButton<String>(
        tooltip: 'Rule actions',
        icon: const Icon(Icons.more_vert, size: 16, color: KlonnColors.ink3),
        onSelected: (v) {
          if (v == 'dry') _openRule(r, dryRun: true);
          if (v == 'detail') _openRule(r);
          if (v == 'toggle') _toggleRule(r);
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'detail', child: Text('Inspect rule')),
          const PopupMenuItem(value: 'dry', child: Text('Dry-run vector')),
          if (!r.critical)
            PopupMenuItem(
              value: 'toggle',
              child: Text(r.enabled ? 'Disable rule' : 'Enable rule'),
            ),
        ],
      ),
      emptyTitle: 'No facility rules configured',
      emptyMessage: 'Rules are seeded from the Tovo Labs baseline policy set.',
    );
  }

  Widget _roleMatrix() {
    final engine = widget.app.authz;
    final users = engine.users.keys.toList()..sort();
    const actions = ['viewRecord', 'viewSensitive', 'viewFacilityMetadata'];
    return KPanel(
      title: 'Role matrix · current context',
      caption: 'Evaluated live from the relationship graph and policy engine — p-102, fac-a',
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          showCheckboxColumn: false,
          headingRowHeight: 34,
          dataRowMinHeight: 36,
          dataRowMaxHeight: 36,
          columns: [
            const DataColumn(label: Text('User')),
            for (final a in actions)
              DataColumn(label: Text(a.replaceFirst('view', ''))),
          ],
          rows: [
            for (final u in users)
              DataRow(cells: [
                DataCell(Text('$u · ${engine.users[u]!.roleTemplate}')),
                for (final a in actions)
                  DataCell(Icon(
                    engine.evaluate(
                      userId: u,
                      action: a,
                      patientId: a == 'viewFacilityMetadata' ? null : 'p-102',
                      facility: 'fac-a',
                    ).allowed
                        ? Icons.check_circle_outline
                        : Icons.remove_circle_outline,
                    size: 16,
                    color: engine.evaluate(
                      userId: u,
                      action: a,
                      patientId: a == 'viewFacilityMetadata' ? null : 'p-102',
                      facility: 'fac-a',
                    ).allowed
                        ? KlonnColors.green
                        : KlonnColors.ink3,
                  )),
              ]),
          ],
        ),
      ),
    );
  }

  AuthzContext _contextFor(FacilityRule rule) {
    var ctx = const AuthzContext();
    try {
      final decoded = jsonDecode(rule.testContext) as Map<String, dynamic>;
      BreakGlass? bg;
      final bgId = decoded['breakGlass'] as String?;
      if (bgId != null) {
        bg = BreakGlass(
          resourceId: bgId,
          expiresAt: AuthzEngine.defaultNow + 3600,
          mfaVerified: true,
          reason: 'Dry-run vector',
        );
      }
      ctx = AuthzContext(
        purposeOfUse: decoded['purposeOfUse'] as String? ?? 'treatment',
        trustedDevice: decoded['trustedDevice'] as bool? ?? true,
        mfa: decoded['mfa'] as bool? ?? true,
        stalePolicy: decoded['stalePolicy'] as bool? ?? false,
        inactive: decoded['inactive'] as bool? ?? false,
        breakGlass: bg,
      );
    } catch (_) {
      // A malformed stored vector falls back to the safe default context.
    }
    return ctx;
  }

  AuthzDecision _evaluate(FacilityRule rule) {
    return widget.app.authz.evaluate(
      userId: rule.testUser ?? 'u-nurse-a',
      action: rule.testAction,
      patientId: rule.testPatient,
      facility: rule.testFacility,
      ctx: _contextFor(rule),
    );
  }

  void _openRule(FacilityRule rule, {bool dryRun = false}) {
    final decision = _evaluate(rule);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(rule.name),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(rule.description, style: KlonnText.muted),
              const SizedBox(height: 12),
              _detailLine('Policy ID', rule.policyId),
              _detailLine('Effect / scope', '${rule.effect} · ${rule.scope}'),
              _detailLine(
                'Control',
                rule.critical
                    ? 'Locked — critical safety rule'
                    : 'Facility configurable',
              ),
              _detailLine('Status', rule.enabled ? 'enabled' : 'disabled'),
              _detailLine(
                'Vector',
                '${rule.testUser ?? '—'} · ${rule.testAction} · '
                    '${rule.testPatient ?? 'no patient'} · ${rule.testFacility ?? '—'}',
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: KlonnColors.canvas,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: KlonnColors.line),
                ),
                child: Row(
                  children: [
                    Icon(
                      decision.allowed ? Icons.check_circle : Icons.block,
                      size: 18,
                      color: decision.allowed ? KlonnColors.green : KlonnColors.red,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Dry-run · ${decision.allowed ? 'ALLOW' : 'DENY'}',
                            style: const TextStyle(
                                fontSize: 12.5, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${decision.policyId} · ${decision.reason}',
                            style: KlonnText.muted,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Dry runs evaluate only. Nothing is written and no audit entry is created.',
                style: KlonnText.muted.copyWith(fontSize: 11),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Close'),
          ),
          if (!rule.critical && !dryRun)
            KButton(
              rule.enabled ? 'Disable rule' : 'Enable rule',
              onTap: () {
                Navigator.of(dialogContext).pop();
                _toggleRule(rule);
              },
            ),
        ],
      ),
    );
  }

  Widget _detailLine(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 96, child: Text(label, style: KlonnText.cap)),
            Expanded(child: Text(value, style: const TextStyle(fontSize: 12.5))),
          ],
        ),
      );

  Future<void> _toggleRule(FacilityRule rule) async {
    if (rule.critical) {
      widget.onToast('Critical safety rules cannot be disabled');
      return;
    }
    try {
      await widget.app.repo.setFacilityRuleEnabled(rule.id, !rule.enabled);
      await widget.app.reloadFacilityRules();
      if (!mounted) return;
      widget.onToast(
        '${rule.name} ${rule.enabled ? 'disabled' : 'enabled'} — live decisions updated',
      );
      _reload();
    } catch (e) {
      if (mounted) widget.onToast('$e');
    }
  }

  void _dryRunAll(List<FacilityRule> rules) {
    final out = <Widget>[];
    for (final r in rules) {
      final d = _evaluate(r);
      out.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              d.allowed ? Icons.check_circle_outline : Icons.block,
              size: 15,
              color: d.allowed ? KlonnColors.green : KlonnColors.red,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.name, style: const TextStyle(fontSize: 12.5)),
                  Text(
                    '${d.allowed ? 'allow' : 'deny'} · ${d.policyId} · ${d.reason}',
                    style: KlonnText.muted,
                  ),
                ],
              ),
            ),
          ],
        ),
      ));
    }
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Dry-run · all rules'),
        content: SizedBox(
          width: 520,
          height: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Each vector evaluated against the live engine. Nothing was written.',
                style: KlonnText.muted,
              ),
              const SizedBox(height: 10),
              Expanded(child: SingleChildScrollView(child: Column(children: out))),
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

class _ChoiceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _ChoiceChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? KlonnColors.tealSoft : KlonnColors.surfaceHover,
      borderRadius: BorderRadius.circular(100),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(100),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(100),
            border: Border.all(
              color: selected ? KlonnColors.teal : KlonnColors.line,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: selected ? KlonnColors.tealDark : KlonnColors.ink2,
            ),
          ),
        ),
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  final String label;
  final bool value;
  final VoidCallback onTap;
  const _Toggle({
    required this.label,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: InkWell(
        onTap: onTap,
        child: Row(
          children: [
            Icon(
              value ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 17,
              color: value ? KlonnColors.green : KlonnColors.ink3,
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: const TextStyle(fontSize: 12.5))),
            Text(
              value ? 'on' : 'off',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: value ? KlonnColors.green : KlonnColors.ink3,
              ),
            ),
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            decision.allowed ? Icons.check_circle : Icons.block,
            size: 17,
            color: decision.allowed ? KlonnColors.green : KlonnColors.red,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(
                        fontSize: 12.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text('${decision.policyId} · ${decision.reason}',
                    style: KlonnText.muted),
              ],
            ),
          ),
          KStatus(
            decision.allowed ? 'ALLOW' : 'DENY',
            tone: decision.allowed ? KTone.positive : KTone.critical,
          ),
        ],
      ),
    );
  }
}

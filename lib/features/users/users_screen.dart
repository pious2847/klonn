import 'package:flutter/material.dart';

import '../../design/components.dart';
import '../../design/k_data_table.dart';
import '../../design/klonn_tokens.dart';
import '../../domain/models.dart';
import '../../models/nav_catalog.dart';
import '../../state/app_state.dart';

/// Users & Access — real accounts, role assignment, permission overrides and
/// audited lifecycle changes. Identity here is separate from entitlement and
/// from the role preview used in the app shell.
class UsersScreen extends StatefulWidget {
  final AppState app;
  final void Function(String msg) onToast;

  const UsersScreen({super.key, required this.app, required this.onToast});

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  late Future<List<UserAccount>> _future;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = widget.app.repo.users();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<UserAccount>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return KEmptyState(
            icon: Icons.error_outline,
            title: 'Unable to load user accounts',
            message: '${snap.error}',
            action: KButton('Retry', onTap: _reload),
          );
        }
        final rows = snap.data ?? <UserAccount>[];
        final active = rows.where((u) => u.active).length;
        final mfa = rows.where((u) => u.mfaEnabled).length;
        final overrides = rows.where((u) => u.permissions.isNotEmpty).length;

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
                      Text('Users & Access', style: KlonnText.title),
                      const SizedBox(height: 3),
                      Text(
                        'Named accounts · role templates · explicit permission overrides · every change audited',
                        style: KlonnText.subtitle,
                      ),
                    ],
                  ),
                ),
                KButton(
                  'New user',
                  icon: Icons.person_add_outlined,
                  onTap: () => _openEditor(null),
                ),
              ],
            ),
            const SizedBox(height: 16),
            KStatStrip(stats: [
              KStat(
                label: 'Accounts',
                value: '${rows.length}',
                detail: 'Named individuals',
                icon: Icons.people_outline,
                valueColor: KlonnColors.blue,
              ),
              KStat(
                label: 'Active',
                value: '$active',
                detail: '${rows.length - active} deactivated',
                icon: Icons.check_circle_outline,
                valueColor: KlonnColors.green,
              ),
              KStat(
                label: 'MFA enabled',
                value: '$mfa',
                detail: 'Required for sensitive fields',
                icon: Icons.verified_user_outlined,
                valueColor: KlonnColors.teal,
              ),
              KStat(
                label: 'Overrides',
                value: '$overrides',
                detail: 'Explicit grants or denials',
                icon: Icons.tune,
                valueColor: KlonnColors.gold,
              ),
            ]),
            const SizedBox(height: 14),
            _separationPanel(),
            const SizedBox(height: 16),
            _table(rows),
          ],
        );
      },
    );
  }

  Widget _separationPanel() => KPanel(
        title: 'Three separate controls',
        caption: 'Identity, authorization and entitlement are deliberately independent',
        child: LayoutBuilder(builder: (context, constraints) {
          final cells = <Widget>[
            _cell('Identity', 'A named user account with a role template and explicit overrides. Deactivation is an administrative act, never a licence side effect.'),
            _cell('Authorization', 'The policy engine decides per patient, purpose and context. Forbids always win; this is where clinical safety lives.'),
            _cell('Entitlement', 'A commercial state. It can pause new modules and hosted analytics, but never a session, a record or an emergency path.'),
          ];
          if (constraints.maxWidth >= 760) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < cells.length; i++) ...[
                  if (i > 0)
                    const VerticalDivider(width: 26, color: KlonnColors.line),
                  Expanded(child: cells[i]),
                ],
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final c in cells)
                Padding(padding: const EdgeInsets.only(bottom: 14), child: c),
            ],
          );
        }),
      );

  Widget _cell(String title, String body) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title.toUpperCase(), style: KlonnText.cap),
          const SizedBox(height: 7),
          Text(body, style: KlonnText.muted.copyWith(height: 1.5)),
        ],
      );

  Widget _table(List<UserAccount> rows) => KDataTable<UserAccount>(
        rows: rows,
        searchHint: 'Search name, username, role…',
        onRowTap: (u) => _openEditor(u),
        columns: [
          KColumn<UserAccount>(
            label: 'User',
            width: 1.6,
            value: (u) => u.fullName,
            cell: (u) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(u.fullName, overflow: TextOverflow.ellipsis),
                Text('@${u.username} · ${u.email ?? 'no email'}',
                    style: KlonnText.muted, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          KColumn<UserAccount>(
            label: 'Role',
            width: 1.0,
            value: (u) => u.roleId,
            filterKey: 'role',
            filterOptionsLabel: 'Role',
            cell: (u) => Text(kRoles[u.roleId]?.role ?? u.roleId,
                style: KlonnText.muted),
          ),
          KColumn<UserAccount>(
            label: 'AuthZ user',
            width: 0.9,
            value: (u) => u.authzUserId,
            cell: (u) => Text(u.authzUserId, style: KlonnText.muted),
          ),
          KColumn<UserAccount>(
            label: 'MFA',
            width: 0.7,
            value: (u) => u.mfaEnabled ? 'on' : 'off',
            filterKey: 'mfa',
            filterOptionsLabel: 'MFA',
            cell: (u) => KStatus(
              u.mfaEnabled ? 'on' : 'off',
              tone: u.mfaEnabled ? KTone.positive : KTone.warning,
            ),
          ),
          KColumn<UserAccount>(
            label: 'Overrides',
            width: 0.8,
            value: (u) => '${u.permissions.length}',
            cell: (u) => Text('${u.permissions.length}', style: KlonnText.muted),
          ),
          KColumn<UserAccount>(
            label: 'Status',
            width: 0.9,
            value: (u) => u.active ? 'active' : 'inactive',
            filterKey: 'status',
            filterOptionsLabel: 'Status',
            cell: (u) => KStatus(
              u.active ? 'active' : 'inactive',
              tone: u.active ? KTone.positive : KTone.neutral,
            ),
          ),
          KColumn<UserAccount>(
            label: 'Version',
            width: 0.6,
            value: (u) => 'v${u.version}',
            cell: (u) => Text('v${u.version}', style: KlonnText.muted),
          ),
        ],
        trailingActions: (u) => PopupMenuButton<String>(
          tooltip: 'User actions',
          icon: const Icon(Icons.more_vert, size: 16, color: KlonnColors.ink3),
          onSelected: (v) {
            if (v == 'edit') _openEditor(u);
            if (v == 'active') _toggleActive(u);
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'edit', child: Text('Edit account')),
            PopupMenuItem(
              value: 'active',
              child: Text(u.active ? 'Deactivate account' : 'Reactivate account'),
            ),
          ],
        ),
        emptyTitle: 'No user accounts',
        emptyMessage: 'Create a named account for each member of staff.',
      );

  void _openEditor(UserAccount? existing) {
    final repo = widget.app.repo;
    final name = TextEditingController(text: existing?.fullName ?? '');
    final username =
        TextEditingController(text: existing?.username ?? '');
    final email = TextEditingController(text: existing?.email ?? '');
    final phone = TextEditingController(text: existing?.phone ?? '');
    var roleId = existing?.roleId ?? 'nurse';
    var authzUserId = existing?.authzUserId ?? 'u-nurse-a';
    var mfa = existing?.mfaEnabled ?? true;
    final perms = <String, bool>{
      'viewSensitive': existing?.permissions['viewSensitive'] ?? false,
      'manageBilling': existing?.permissions['manageBilling'] ?? false,
      'manageUsers': existing?.permissions['manageUsers'] ?? false,
      'breakGlass': existing?.permissions['breakGlass'] ?? false,
    };
    final authzUsers = widget.app.authz.users.keys.toList()..sort();

    showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'New user account' : 'Edit ${existing.fullName}'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (existing == null)
                    _field('Username', username, hint: 'e.g. a.kofi'),
                  _field('Full name', name),
                  _field('Email', email, hint: 'optional'),
                  _field('Phone', phone, hint: 'optional'),
                  const SizedBox(height: 8),
                  Text('Role template', style: KlonnText.cap),
                  const SizedBox(height: 5),
                  DropdownButtonFormField<String>(
                    initialValue: roleId,
                    decoration: const InputDecoration(
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                    items: [
                      for (final r in kRoles.values)
                        DropdownMenuItem(value: r.id, child: Text(r.role)),
                    ],
                    onChanged: (v) => setDialogState(() {
                      roleId = v ?? roleId;
                      authzUserId = kRoles[roleId]?.authzUserId ?? authzUserId;
                    }),
                  ),
                  const SizedBox(height: 10),
                  Text('Authorization graph user', style: KlonnText.cap),
                  const SizedBox(height: 5),
                  DropdownButtonFormField<String>(
                    initialValue: authzUserId,
                    decoration: const InputDecoration(
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                    items: [
                      for (final u in authzUsers)
                        DropdownMenuItem(value: u, child: Text(u)),
                    ],
                    onChanged: (v) =>
                        setDialogState(() => authzUserId = v ?? authzUserId),
                  ),
                  const SizedBox(height: 10),
                  _switch(
                    'MFA required',
                    'Sensitive fields require MFA at decision time',
                    mfa,
                    (v) => setDialogState(() => mfa = v),
                  ),
                  const SizedBox(height: 12),
                  Text('Permission overrides', style: KlonnText.cap),
                  const SizedBox(height: 4),
                  Text(
                    'Overrides cannot defeat a forbid. They only add or remove authority inside the policy graph.',
                    style: KlonnText.muted,
                  ),
                  for (final key in perms.keys)
                    _switch(
                      key,
                      'Explicit override for $key',
                      perms[key] ?? false,
                      (v) => setDialogState(() => perms[key] = v),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            KButton(
              existing == null ? 'Create' : 'Save',
              onTap: () async {
                try {
                  if (existing == null) {
                    await repo.createUser(
                      username: username.text,
                      fullName: name.text,
                      roleId: roleId,
                      authzUserId: authzUserId,
                      email: email.text.trim().isEmpty
                          ? null
                          : email.text.trim(),
                      phone: phone.text.trim().isEmpty
                          ? null
                          : phone.text.trim(),
                      mfaEnabled: mfa,
                    );
                  } else {
                    await repo.updateUser(UserAccount(
                      id: existing.id,
                      username: existing.username,
                      fullName: name.text.trim(),
                      roleId: roleId,
                      authzUserId: authzUserId,
                      facilityId: existing.facilityId,
                      email: email.text.trim().isEmpty
                          ? null
                          : email.text.trim(),
                      phone: phone.text.trim().isEmpty
                          ? null
                          : phone.text.trim(),
                      active: existing.active,
                      mfaEnabled: mfa,
                      permissions: perms,
                      version: existing.version,
                    ));
                  }
                  await repo.appendAudit(
                    actorId: widget.app.role.authzUserId,
                    actorName: widget.app.role.name,
                    action: existing == null ? 'user_created' : 'user_updated',
                    policyId: 'perm-manage-users',
                    allowed: true,
                    reason: '${name.text.trim()} · role $roleId · MFA $mfa',
                  );
                  if (!mounted || !dialogContext.mounted) return;
                  Navigator.of(dialogContext).pop();
                  widget.onToast(
                      '${name.text.trim()} ${existing == null ? 'created' : 'updated'}');
                  _reload();
                } catch (e) {
                  if (mounted) widget.onToast('$e');
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(String label, TextEditingController c, {String? hint}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: TextField(
          controller: c,
          decoration: InputDecoration(
            labelText: label,
            hintText: hint,
            isDense: true,
          ),
        ),
      );

  Widget _switch(
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool> onChanged,
  ) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Material(
          color: Colors.transparent,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(title, style: const TextStyle(fontSize: 12.5)),
            subtitle: Text(subtitle, style: KlonnText.muted),
            value: value,
            onChanged: onChanged,
          ),
        ),
      );

  Future<void> _toggleActive(UserAccount u) async {
    try {
      await widget.app.repo.setUserActive(u.id, !u.active);
      await widget.app.repo.appendAudit(
        actorId: widget.app.role.authzUserId,
        actorName: widget.app.role.name,
        action: u.active ? 'user_deactivated' : 'user_reactivated',
        policyId: 'perm-manage-users',
        allowed: true,
        reason: '${u.fullName} · administrative action',
      );
      if (!mounted) return;
      widget.onToast('${u.fullName} ${u.active ? 'deactivated' : 'reactivated'}');
      _reload();
    } catch (e) {
      if (mounted) widget.onToast('$e');
    }
  }
}

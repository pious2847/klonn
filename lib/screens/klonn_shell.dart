import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/nav_catalog.dart';
import '../data/app_repository.dart';
import '../data/organisation_repository.dart';
import '../domain/models.dart';
import '../domain/organisation.dart';
import '../features/access/access_roles_screen.dart';
import '../features/audit/audit_log_screen.dart';
import '../features/entitlement/entitlement_screen.dart';
import '../features/adt/adt_screen.dart';
import '../features/billing/billing_screen.dart';
import '../features/conflicts/conflicts_screen.dart';
import '../features/lab/lab_results_screen.dart';
import '../features/meds/medication_screen.dart';
import '../features/triage/triage_screen.dart';
import '../features/careplans/care_programmes_screen.dart';
import '../features/lims/specimen_screen.dart';
import '../features/pharmacy/pharmacy_screen.dart';
import '../features/nursing/nursing_screen.dart';
import '../features/organisation/organisation_screen.dart';
import '../features/organisation/roster_screen.dart';
import '../features/facilities/facilities_screen.dart';
import '../features/procurement/procurement_screen.dart';
import '../features/organisation/organisation_admin_screen.dart';
import '../features/cpoe/cpoe_screen.dart';
import '../features/vault/document_vault_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/sync/sync_nodes_screen.dart';
import '../features/sync/sync_transport_screen.dart';
import '../features/finance/finance_ledger_screen.dart';
import '../features/governance/governance_screen.dart';
import '../features/executive/executive_screen.dart';
import '../features/users/users_screen.dart';
import '../features/dashboard/command_center_screen.dart';
import '../features/ward/ward_board_screen.dart';
import '../features/patients/patient_screen.dart';
import 'chart_screen.dart';
import '../state/app_state.dart';
import '../theme/klonn_theme.dart';
import '../widgets/break_glass_dialog.dart';
import '../widgets/guide_dialog.dart';
import '../widgets/klonn_rail.dart';
import '../widgets/widgets.dart';

class KlonnShell extends StatefulWidget {
  const KlonnShell({super.key});

  @override
  State<KlonnShell> createState() => _KlonnShellState();
}

class _KlonnShellState extends State<KlonnShell> {
  String? _toast;
  bool _guideRequested = false;

  void _toastMsg(String msg) {
    setState(() => _toast = msg);
    Future.delayed(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  void _showGuide(BuildContext context) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => GuideDialog(
        onDismiss: () {
          Navigator.of(context).pop();
          context.read<AppState>().dismissGuide();
        },
      ),
    );
  }

  void _showBreakGlass(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => BreakGlassDialog(
        onGrant: () {
          Navigator.of(context).pop();
          context.read<AppState>().grantBreakGlass(
            context.read<AppState>().selectedPatientId,
          );
          _toastMsg('Emergency access granted · 4h · privacy team alerted');
        },
      ),
    );
  }

  void _showPatientSearch(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => _PatientSearchDialog(
        repo: context.read<AppState>().repo,
        onSelected: (id) {
          Navigator.of(context).pop();
          context.read<AppState>().selectPatient(id);
        },
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    // Hydrate live employee assignments after the first frame so authorization
    // reflects the active organisation spine (units, positions, delegations).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<AppState>().syncLiveAssignments().catchError((_) {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();

    // First-run guide: show once after state loads.
    if (!app.guideSeen && app.loaded && !_guideRequested) {
      _guideRequested = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !app.guideSeen) _showGuide(context);
      });
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyB, control: true): () =>
            context.read<AppState>().toggleRail(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: KlonnColors.bg,
          body: Column(
            children: [
              _TitleBar(app: app),
              Expanded(
                child: Row(
                  children: [
                    KlonnRail(
                      role: app.role,
                      roles: app.roles,
                      nav: app.visibleNav,
                      liveAssignment: app.liveNavActive,
                      currentPage: app.page,
                      collapsed: app.railCollapsed,
                      onGo: (id) {
                        if (!context.read<AppState>().go(id)) {
                          _toastMsg('Not permitted for this role');
                        }
                      },
                      onToggleCollapse: () =>
                          context.read<AppState>().toggleRail(),
                      onOpenGuide: () => _showGuide(context),
                      onRoleChanged: (id) {
                        context.read<AppState>().setRole(id);
                        _toastMsg(
                          'Role switched — visible data now reflects its permissions',
                        );
                      },
                      onBreakGlass: () => _showBreakGlass(context),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          _TopBar(
                            app: app,
                            onGuide: () => _showGuide(context),
                            onBreakGlass: () => _showBreakGlass(context),
                            onSearch: () => _showPatientSearch(context),
                          ),
                          _PracticeContext(app: app, onToast: _toastMsg),
                          Expanded(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(
                                26,
                                22,
                                26,
                                40,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (app.expired)
                                    _ExpiryBanner(
                                      onRenew: () => context
                                          .read<AppState>()
                                          .toggleExpiry(),
                                    ),
                                  _pageFor(app, _toastMsg),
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
            ],
          ),
          bottomSheet: _toast == null ? null : _ToastView(text: _toast!),
        ),
      ),
    );
  }

  Widget _pageFor(AppState app, void Function(String) toast) {
    switch (app.page) {
      case 'dashboard':
        return CommandCenterScreen(
          app: app,
          repo: app.repo,
          onToast: toast,
          onOpenPatients: () => context.read<AppState>().go('patients'),
          onOpenChart: () => context.read<AppState>().go('chart'),
          onOpenConflicts: () => context.read<AppState>().go('conflicts'),
          onOpenOrders: () => context.read<AppState>().go('orders'),
          onOpenResults: () => context.read<AppState>().go('results'),
          onOpenBilling: () => context.read<AppState>().go('billing'),
        );
      case 'patients':
        return PatientScreen(
          repo: app.repo,
          onToast: toast,
          onOpenChart: (id) => context.read<AppState>().selectPatient(id),
        );
      case 'triage':
        return TriageScreen(
          repo: app.repo,
          onToast: toast,
          onOpenChart: (id) => context.read<AppState>().selectPatient(id),
          actorName: app.role.name,
          actorId: app.role.authzUserId,
          // Sensitive-record access is decided per chart, not granted from the
          // role preview's display flag. The screen only adds a worklist-level
          // caution; opening a row still goes through the patient-scoped chart
          // authorization check in selectPatient/go.
          allowSensitiveDetails: app.role.sensitive,
        );
      case 'ward':
        return WardBoardScreen(
          app: app,
          repo: app.repo,
          onToast: toast,
          onOpenChart: (id) => context.read<AppState>().selectPatient(id),
          onOpenAdt: () => context.read<AppState>().go('adt'),
          onOpenRoster: () => context.read<AppState>().go('roster'),
        );
      case 'careplans':
        return CareProgrammesScreen(
          repo: app.repo,
          onToast: toast,
          onOpenChart: (id) => context.read<AppState>().selectPatient(id),
          actorId: app.role.authzUserId,
          // A plan write is a patient-scoped clinical action. The policy
          // decision is made and audited here, then enforced again on each
          // write inside the screen. Entitlement state is never consulted.
          canWrite: (patientId) =>
              app.decide(action: 'writePlan', patientId: patientId).allowed,
        );
      case 'chart':
        final patientId = app.selectedPatientId;
        final record = app.decide(action: 'viewRecord', patientId: patientId);
        final sensitive = app.decide(
          action: 'viewSensitive',
          patientId: patientId,
        );
        return ChartScreen(
          app: app,
          repo: app.repo,
          patientId: patientId,
          recordDecision: record,
          sensitiveDecision: sensitive,
          onToast: toast,
        );
      case 'adt':
        return AdtScreen(repo: app.repo, onToast: toast);
      case 'orders':
        return CpoeScreen(
          repo: app.repo,
          onToast: toast,
          onOpenChart: (id) => context.read<AppState>().selectPatient(id),
          actorId: app.role.authzUserId,
          canWrite: (patientId) =>
              app.decide(action: 'writeOrder', patientId: patientId).allowed,
        );
      case 'meds':
        return MedicationScreen(repo: app.repo, onToast: toast);
      case 'results':
        return LabResultsScreen(
          repo: app.repo,
          onToast: toast,
          onOpenSpecimens: () => context.read<AppState>().go('lims'),
        );
      case 'lims':
        return SpecimenScreen(
          repo: app.repo,
          onToast: toast,
          onOpenChart: (id) => context.read<AppState>().selectPatient(id),
          actorId: app.role.authzUserId,
          canWrite: (patientId) =>
              app.decide(action: 'writeSpecimen', patientId: patientId).allowed,
        );
      case 'nursing':
        return NursingScreen(
          repo: app.repo,
          onToast: toast,
          onOpenChart: (id) => context.read<AppState>().selectPatient(id),
          actorId: app.role.authzUserId,
          canWrite: (patientId) =>
              app.decide(action: 'writeNursing', patientId: patientId).allowed,
        );
      case 'pharmacy':
        return PharmacyScreen(
          repo: app.repo,
          onToast: toast,
          onOpenChart: (id) => context.read<AppState>().selectPatient(id),
          actorId: app.role.authzUserId,
          canWrite: (patientId) =>
              app.decide(action: 'writePharmacy', patientId: patientId).allowed,
          canManageStock: () =>
              app.decide(action: 'writePharmacy', patientId: 'p-102').allowed,
        );
      case 'billing':
        return BillingScreen(
          repo: app.repo,
          onToast: toast,
          commercialReadOnly: app.expired,
        );
      case 'vault':
        return DocumentVaultScreen(
          repo: app.repo,
          onToast: toast,
          onOpenChart: (id) => context.read<AppState>().selectPatient(id),
          actorId: app.role.authzUserId,
          canWrite: (patientId) =>
              app.decide(action: 'writeVault', patientId: patientId).allowed,
        );
      case 'conflicts':
        return ConflictsScreen(repo: app.repo, onToast: toast);
      case 'sync':
        return SyncNodesScreen(repo: app.repo, onToast: toast);
      case 'sync-transport':
        return SyncTransportScreen(onToast: toast);
      case 'authz':
        return AccessRolesScreen(app: app, onToast: toast);
      case 'continuity':
        return EntitlementScreen(app: app, onToast: toast);
      case 'audit':
        return AuditLogScreen(repo: app.repo, onToast: toast);
      case 'organisation':
        return const OrganisationScreen();
      case 'roster':
        return RosterScreen();
      case 'facilities':
        return FacilitiesScreen();
      case 'procurement':
        return ProcurementScreen();
      case 'finance-ledger':
        return FinanceLedgerScreen(
          unitId: app.activeUnitId,
          onToast: toast,
          can: (action) => app.decide(action: action).allowed,
        );
      case 'governance':
        return GovernanceScreen(
          onToast: toast,
          // The role preview uses sample authz ids; governance acts through
          // real employment records, so map to the corresponding employee.
          initialActorId: const <String, String>{
            'physician': 'EMP-00201',
            'nurse': 'EMP-00045',
            'biller': 'EMP-00190',
            'director': 'EMP-00210',
            'lab': 'EMP-00201',
          }[app.role.id],
        );
      case 'executive':
        return ExecutiveScreen(
          onAlertTap: (alert) {
            if (!context.read<AppState>().go(alert.target)) {
              toast('Not permitted for this role');
            }
          },
        );
      case 'org-setup':
        return OrganisationAdminScreen();
      case 'users':
        return UsersScreen(app: app, onToast: toast);
      case 'settings':
        return SettingsScreen(app: app, onToast: toast);
      default:
        return const SizedBox.shrink();
    }
  }
}

class _TitleBar extends StatelessWidget {
  final AppState app;
  const _TitleBar({required this.app});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      color: KlonnColors.chrome,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          Container(
            width: 11,
            height: 11,
            decoration: const BoxDecoration(
              color: Color(0xFFE06A5A),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Container(
            width: 11,
            height: 11,
            decoration: const BoxDecoration(
              color: Color(0xFFE2B64E),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
          Container(
            width: 11,
            height: 11,
            decoration: const BoxDecoration(
              color: Color(0xFF5FAE86),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              "Klonn — by Tovo Labs · St. Aidan's District Hospital — Clinical Workstation 04",
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: Color(0xFFCFE0E6),
                letterSpacing: 0.2,
              ),
            ),
          ),
          const Icon(Icons.remove, size: 13, color: Color(0xFF7D98A5)),
          const SizedBox(width: 16),
          const Icon(Icons.maximize, size: 12, color: Color(0xFF7D98A5)),
          const SizedBox(width: 16),
          const Icon(Icons.close, size: 13, color: Color(0xFF7D98A5)),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final AppState app;
  final VoidCallback onGuide;
  final VoidCallback onBreakGlass;
  final VoidCallback onSearch;
  const _TopBar({
    required this.app,
    required this.onGuide,
    required this.onBreakGlass,
    required this.onSearch,
  });

  @override
  Widget build(BuildContext context) {
    final title = _titleFor(app.page);
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: KlonnColors.line)),
      ),
      child: Row(
        children: [
          Text(
            'Klonn',
            style: const TextStyle(fontSize: 12, color: KlonnColors.ink3),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              '/',
              style: TextStyle(fontSize: 12, color: Color(0xFFB8C4CB)),
            ),
          ),
          Text(
            title,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const Spacer(),
          const StatusChip('Local-first · workstation ready', tone: ChipTone.ok),
          const SizedBox(width: 8),
          StatusChip(
            app.expired ? 'Expired · care continues' : 'Licence active',
            tone: app.expired ? ChipTone.warn : ChipTone.ok,
          ),
          const SizedBox(width: 8),
          _IconBtn(
            icon: Icons.help_outline,
            tooltip: 'Quick guide',
            onTap: onGuide,
          ),
          const SizedBox(width: 6),
          _IconBtn(
            icon: Icons.warning_amber_rounded,
            tooltip: 'Emergency break-glass access',
            onTap: onBreakGlass,
          ),
          const SizedBox(width: 6),
          _IconBtn(
            icon: Icons.search,
            tooltip: 'Find patient by name or MRN',
            onTap: onSearch,
          ),
        ],
      ),
    );
  }

  String _titleFor(String page) {
    for (final n in kNavItems) {
      if (n.id == page) return n.label;
    }
    return 'Command Center';
  }
}

class _IconBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _IconBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: KlonnColors.line),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 32,
            height: 32,
            child: Icon(icon, size: 16, color: KlonnColors.ink2),
          ),
        ),
      ),
    );
  }
}

class _ExpiryBanner extends StatelessWidget {
  final VoidCallback onRenew;
  const _ExpiryBanner({required this.onRenew});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
      decoration: BoxDecoration(
        color: KlonnColors.goldSoft,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFECD8A6)),
      ),
      child: Row(
        children: [
          const Icon(Icons.access_time, size: 16, color: Color(0xFF6D5212)),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'License expired — clinical care continues normally. Commercial features are degraded. Access is logged as expired_but_in_use.',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF6D5212)),
            ),
          ),
          KButton('Simulate renewal', onTap: onRenew),
        ],
      ),
    );
  }
}

class _ToastView extends StatelessWidget {
  final String text;
  const _ToastView({required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 24),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF0A151C),
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Text(
        text,
        style: const TextStyle(color: Colors.white, fontSize: 12),
      ),
    );
  }
}

/// Facility → unit scope, visible in every module. The selector is a work
/// context, not a permission grant: authorization still reads the active
/// assignment from the organisation spine.
class _PracticeContext extends StatelessWidget {
  final AppState app;
  final void Function(String) onToast;

  const _PracticeContext({required this.app, required this.onToast});

  @override
  Widget build(BuildContext context) {
    final org = OrganisationRepository();
    return FutureBuilder<List<Unit>>(
      future: org.units(),
      builder: (context, snapshot) {
        final units = snapshot.data ?? const <Unit>[];
        final current = units.where((u) => u.id == app.activeUnitId).firstOrNull;
        final department = current?.departmentId ?? app.activeDepartmentId;
        return Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          decoration: const BoxDecoration(
            color: KlonnColors.bg,
            border: Border(bottom: BorderSide(color: KlonnColors.line)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    const Icon(Icons.account_tree_outlined,
                        size: 14, color: KlonnColors.ink3),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(app.facilityName,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.chevron_right,
                        size: 12, color: KlonnColors.ink3),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(_departmentLabel(department),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 11, color: KlonnColors.ink2)),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.chevron_right,
                        size: 12, color: KlonnColors.ink3),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(current?.name ?? 'Ward not configured',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 11, color: KlonnColors.ink2)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              const Text('Acting as',
                  style: TextStyle(fontSize: 10.5, color: KlonnColors.ink3)),
              const SizedBox(width: 6),
              Text(app.role.role,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.w600)),
              const SizedBox(width: 12),
              SizedBox(
                width: 170,
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: units.any((u) => u.id == app.activeUnitId)
                        ? app.activeUnitId
                        : null,
                    isExpanded: true,
                    iconSize: 14,
                    hint: const Text('Change ward'),
                    items: [
                      for (final u in units)
                        DropdownMenuItem(
                          value: u.id,
                          child: Text(u.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      final selected =
                          units.where((u) => u.id == v).firstOrNull;
                      if (selected == null) return;
                      app.setPracticeUnit(selected.id, selected.departmentId);
                      onToast('Practice context: ${selected.name}');
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  String _departmentLabel(String id) {
    return const <String, String>{
      'dep-nursing': 'Nursing Services',
      'dep-medicine': 'Medicine & Clinical Services',
      'dep-support': 'Diagnostic & Support Services',
      'dep-finance': 'Finance & Accounts',
      'dep-estates': 'Estates & Operations',
    }[id] ?? id;
  }
}

/// Real patient lookup. Replaces the placeholder toast so a clinician can
/// find a chart by name or MRN from any module.
class _PatientSearchDialog extends StatefulWidget {
  final AppRepository repo;
  final ValueChanged<String> onSelected;

  const _PatientSearchDialog({
    required this.repo,
    required this.onSelected,
  });

  @override
  State<_PatientSearchDialog> createState() => _PatientSearchDialogState();
}

class _PatientSearchDialogState extends State<_PatientSearchDialog> {
  final TextEditingController _controller = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Find patient'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Search by name or MRN',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v.trim()),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: FutureBuilder<List<Patient>>(
                future: widget.repo.patients(
                  search: _query.isEmpty ? null : _query,
                ),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(
                        child: SizedBox(
                      height: 24,
                      width: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ));
                  }
                  final patients = snapshot.data ?? const <Patient>[];
                  if (patients.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Text('No matching patient',
                          style: TextStyle(color: KlonnColors.ink3)),
                    );
                  }
                  return ListView.builder(
                    shrinkWrap: true,
                    itemCount: patients.length,
                    itemBuilder: (context, index) {
                      final p = patients[index];
                      return ListTile(
                        dense: true,
                        leading: const Icon(Icons.person_outline, size: 18),
                        title: Text('${p.firstName} ${p.lastName}'),
                        subtitle: Text('MRN ${p.mrn}'),
                        onTap: () => widget.onSelected(p.id),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

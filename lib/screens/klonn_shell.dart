import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/nav_catalog.dart';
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
import '../features/cpoe/cpoe_screen.dart';
import '../features/vault/document_vault_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/sync/sync_nodes_screen.dart';
import '../features/users/users_screen.dart';
import '../features/dashboard/command_center_screen.dart';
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
          context.read<AppState>().grantBreakGlass(context.read<AppState>().selectedPatientId);
          _toastMsg('Emergency access granted · 4h · privacy team alerted');
        },
      ),
    );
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
                      currentPage: app.page,
                      collapsed: app.railCollapsed,
                      onGo: (id) {
                        if (!context.read<AppState>().go(id)) {
                          _toastMsg('Not permitted for this role');
                        }
                      },
                      onToggleCollapse: () => context.read<AppState>().toggleRail(),
                      onOpenGuide: () => _showGuide(context),
                      onRoleChanged: (id) {
                        context.read<AppState>().setRole(id);
                        _toastMsg('Role switched — visible data now reflects its permissions');
                      },
                      onBreakGlass: () => _showBreakGlass(context),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          _TopBar(app: app, onToast: _toastMsg, onGuide: () => _showGuide(context), onBreakGlass: () => _showBreakGlass(context)),
                          Expanded(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(26, 22, 26, 40),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (app.expired) _ExpiryBanner(onRenew: () => context.read<AppState>().toggleExpiry()),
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
        final sensitive = app.decide(action: 'viewSensitive', patientId: patientId);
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
      case 'pharmacy':
        return PharmacyScreen(
          repo: app.repo,
          onToast: toast,
          onOpenChart: (id) => context.read<AppState>().selectPatient(id),
          actorId: app.role.authzUserId,
          canWrite: (patientId) =>
              app.decide(action: 'writePharmacy', patientId: patientId).allowed,
          canManageStock: () => app.decide(
            action: 'writePharmacy', patientId: 'p-102',
          ).allowed,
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
      case 'authz':
        return AccessRolesScreen(app: app, onToast: toast);
      case 'continuity':
        return EntitlementScreen(app: app, onToast: toast);
      case 'audit':
        return AuditLogScreen(repo: app.repo, onToast: toast);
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
          Container(width: 11, height: 11, decoration: const BoxDecoration(color: Color(0xFFE06A5A), shape: BoxShape.circle)),
          const SizedBox(width: 7),
          Container(width: 11, height: 11, decoration: const BoxDecoration(color: Color(0xFFE2B64E), shape: BoxShape.circle)),
          const SizedBox(width: 7),
          Container(width: 11, height: 11, decoration: const BoxDecoration(color: Color(0xFF5FAE86), shape: BoxShape.circle)),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              "Klonn — by Tovo Labs · St. Aidan's District Hospital — Clinical Workstation 04",
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: Color(0xFFCFE0E6), letterSpacing: 0.2),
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
  final void Function(String) onToast;
  final VoidCallback onGuide;
  final VoidCallback onBreakGlass;
  const _TopBar({required this.app, required this.onToast, required this.onGuide, required this.onBreakGlass});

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
          Text('Klonn', style: const TextStyle(fontSize: 12, color: KlonnColors.ink3)),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: Text('/', style: TextStyle(fontSize: 12, color: Color(0xFFB8C4CB))),
          ),
          Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          const Spacer(),
          StatusChip('LAN sync · 12s ago', tone: ChipTone.ok),
          const SizedBox(width: 8),
          StatusChip(
            app.expired ? 'Expired · care continues' : 'Licensed · 214 days',
            tone: app.expired ? ChipTone.warn : ChipTone.ok,
          ),
          const SizedBox(width: 8),
          _IconBtn(icon: Icons.help_outline, tooltip: 'Quick guide', onTap: onGuide),
          const SizedBox(width: 6),
          _IconBtn(icon: Icons.warning_amber_rounded, tooltip: 'Emergency break-glass access', onTap: onBreakGlass),
          const SizedBox(width: 6),
          _IconBtn(icon: Icons.search, tooltip: 'Search patients', onTap: () => onToast('Patient search opened')),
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
  const _IconBtn({required this.icon, required this.tooltip, required this.onTap});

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
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, 8))],
      ),
      child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 12)),
    );
  }
}

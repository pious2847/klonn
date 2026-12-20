import 'package:flutter/material.dart';

import '../../data/app_database.dart';
import '../../design/components.dart';
import '../../design/klonn_tokens.dart';
import '../../state/app_state.dart';

/// Settings & Customization. Every control here changes the running app and
/// is persisted locally; nothing is decorative.
class SettingsScreen extends StatelessWidget {
  final AppState app;
  final void Function(String msg) onToast;

  const SettingsScreen({
    super.key,
    required this.app,
    required this.onToast,
  });

  @override
  Widget build(BuildContext context) {
    // The shell already owns the vertical scroll; nesting a ListView here
    // produces an unbounded-height viewport assertion.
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
                  Text('Settings', style: KlonnText.title),
                  const SizedBox(height: 3),
                  Text(
                    'Accessibility, layout, notifications, facility profile and verified backups',
                    style: KlonnText.subtitle,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _accessibility(),
        const SizedBox(height: 16),
        _notifications(),
        const SizedBox(height: 16),
        _facility(),
        const SizedBox(height: 16),
        _backup(context),
        const SizedBox(height: 16),
        _about(),
      ],
    );
  }

  Widget _accessibility() => KPanel(
        title: 'Accessibility & layout',
        caption: 'Applied immediately and remembered on this device',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.text_fields_outlined,
                    size: 17, color: KlonnColors.ink2),
                const SizedBox(width: 9),
                const SizedBox(
                    width: 150, child: Text('Text scale', style: KlonnText.muted)),
                Expanded(
                  child: Slider(
                    value: app.a11y.fontScale,
                    min: 0.8,
                    max: 1.6,
                    divisions: 8,
                    label: '${(app.a11y.fontScale * 100).round()}%',
                    onChanged: app.setFontScale,
                  ),
                ),
                SizedBox(
                  width: 50,
                  child: Text(
                    '${(app.a11y.fontScale * 100).round()}%',
                    textAlign: TextAlign.end,
                    style: KlonnText.muted,
                  ),
                ),
              ],
            ),
            _switch(
              'High contrast',
              'Stronger ink, borders and focus for low-vision use',
              app.a11y.highContrast,
              app.setHighContrast,
            ),
            _switch(
              'Reduce motion',
              'Remove page transitions for motion-sensitive users',
              app.a11y.reduceMotion,
              app.setReduceMotion,
            ),
            const SizedBox(height: 10),
            Text('Table density', style: KlonnText.cap),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final d in KDensity.values)
                  _choice(
                    d.name,
                    app.density == d,
                    () => app.setDensity(d),
                  ),
              ],
            ),
          ],
        ),
      );

  Widget _notifications() => KPanel(
        title: 'Notifications',
        caption: 'Clinical alerts are never suppressed by commercial state',
        child: Column(
          children: [
            for (final entry in app.notifications.entries)
              _switch(
                entry.key.replaceAll(RegExp(r'(?<!^)(?=[A-Z])'), ' '),
                _notificationHint(entry.key),
                entry.value,
                (v) => app.setNotification(entry.key, v),
              ),
          ],
        ),
      );

  String _notificationHint(String key) => switch (key) {
        'criticalResults' => 'Critical lab values always reach the ordering clinician',
        'criticalConflicts' => 'Safety conflicts that abstain to human review',
        'syncEvents' => 'Node replication failures and quarantine events',
        'licenceNotices' => 'Non-blocking commercial notices — never a lockout',
        'systemMaintenance' => 'Planned local maintenance windows',
        _ => '',
      };

  Widget _facility() => KPanel(
        title: 'Facility profile',
        caption: 'Used on reports and claim exports; stored locally',
        child: Column(
          children: [
            for (final key in app.facility.keys)
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: TextField(
                  controller: TextEditingController(text: app.facility[key]),
                  onSubmitted: (v) => app.setFacilityField(key, v),
                  decoration: InputDecoration(
                    labelText: key.replaceAll(RegExp(r'(?<!^)(?=[A-Z])'), ' '),
                    isDense: true,
                  ),
                ),
              ),
            const SizedBox(height: 4),
            Text(
              'Values are saved when you press Enter.',
              style: KlonnText.muted,
            ),
          ],
        ),
      );

  Widget _backup(BuildContext context) => KPanel(
        title: 'Backup & verified restore',
        caption: 'Snapshots contain every table, including the audit hash chain',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                KButton(
                  'Create backup',
                  icon: Icons.backup_outlined,
                  onTap: () => _createBackup(),
                ),
                KButton(
                  'Verify latest',
                  icon: Icons.fact_check_outlined,
                  onTap: () => _verifyBackup(),
                ),
                KButton(
                  'Restore drill',
                  icon: Icons.restore_outlined,
                  onTap: () => _restoreDrill(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'A restore drill verifies the snapshot and reports what would be '
              'restored without changing a row. A real restore requires explicit '
              'consent and always takes a pre-restore snapshot first.',
              style: KlonnText.muted,
            ),
          ],
        ),
      );

  Widget _about() => KPanel(
        title: 'About',
        caption: 'Klonn — by Tovo Labs',
        child: Text(
          'Windows desktop build · schema v${AppDatabase.schemaVersion} · '
          'local-first SQLite · offline operation without internet',
          style: KlonnText.muted,
        ),
      );

  Widget _switch(
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool> onChanged,
  ) =>
      Material(
        color: Colors.transparent,
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(title, style: const TextStyle(fontSize: 12.5)),
          subtitle: Text(subtitle, style: KlonnText.muted),
          value: value,
          onChanged: onChanged,
        ),
      );

  Widget _choice(String label, bool selected, VoidCallback onTap) => Material(
        color: selected ? KlonnColors.tealSoft : KlonnColors.surfaceHover,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border:
                  Border.all(color: selected ? KlonnColors.teal : KlonnColors.line),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: selected ? KlonnColors.tealDark : KlonnColors.ink2,
              ),
            ),
          ),
        ),
      );

  Future<void> _createBackup() async {
    try {
      final payload = await app.repo.createBackup(label: 'settings');
      final path = await app.repo.saveBackupToDisk(payload);
      final report = app.repo.verifyBackup(payload);
      onToast('Backup saved · ${report.rowCount} rows · ${path.split('\\').last}');
    } catch (e) {
      onToast('$e');
    }
  }

  Future<void> _verifyBackup() async {
    try {
      final payload = await app.repo.loadBackupFromDisk();
      final report = app.repo.verifyBackup(payload);
      onToast(report.valid ? report.detail : 'VERIFY FAILED · ${report.detail}');
    } catch (e) {
      onToast('$e');
    }
  }

  Future<void> _restoreDrill() async {
    try {
      final payload = await app.repo.loadBackupFromDisk();
      final report = await app.repo.restoreBackup(payload, dryRun: true);
      onToast(report.valid ? report.detail : 'DRILL FAILED · ${report.detail}');
    } catch (e) {
      onToast('$e');
    }
  }
}

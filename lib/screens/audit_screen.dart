import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../theme/klonn_theme.dart';
import '../widgets/widgets.dart';

/// Audit Log — rendered from the live decision trail recorded by AppState.
/// Every authorization decision in a session appears here with its policy ID.
class AuditScreen extends StatelessWidget {
  final AppState app;
  final void Function(String msg) onToast;
  const AuditScreen({super.key, required this.app, required this.onToast});

  @override
  Widget build(BuildContext context) {
    final entries = app.audit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHead(
          title: 'Audit Log',
          subtitle: 'Append-only · tamper-evident · every authorization decision explainable',
          actions: [
            KButton('Export', onTap: () => onToast('Audit export queued (${entries.length} events)')),
          ],
        ),
        KCard(
          title: 'Recent events · ${entries.length}',
          caption: 'Hash-chained · never edited or deleted',
          child: KTable(
            columns: const ['Time', 'Actor', 'Event'],
            rows: [
              for (final e in entries)
                [
                  Text(e.time),
                  Text(e.actor),
                  DotText(
                    e.label,
                    color: e.allowed ? KlonnColors.green : KlonnColors.red,
                    bold: !e.allowed,
                  ),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

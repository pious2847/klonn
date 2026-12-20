import 'package:flutter/material.dart';

import '../theme/klonn_theme.dart';
import '../widgets/widgets.dart';

class ResultsScreen extends StatelessWidget {
  final void Function(String msg) onToast;
  const ResultsScreen({super.key, required this.onToast});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHead(
          title: 'Lab Results',
          subtitle: '3 critical · 1 amended · all results immutable with retained originals',
          actions: [KButton('Acknowledge criticals', kind: KButtonKind.danger, onTap: () => onToast('Criticals acknowledged · logged'))],
        ),
        KCard(
          title: 'Recent results',
          caption: 'Immutable · corrections are amendments, never overwrites',
          child: KTable(
            columns: const ['Test', 'Patient', 'Status'],
            rows: [
              [const Text('Potassium 6.4 mmol/L'), const Text('Ama Serwaa · Bed 11'), const DotText('CRITICAL · unacked', color: KlonnColors.red, bold: true)],
              [const Text('HbA1c 7.8 %'), const Text('Kwame Mensah · Bed 04'), const DotText('High', color: KlonnColors.gold)],
              [const Text('Creatinine 96 µmol/L'), const Text('Yaw Boateng · Bed 18'), const DotText('Normal', color: KlonnColors.green)],
              [const Text('WBC 12.1 ×10⁹/L'), const Text('Ama Serwaa · Bed 11'), const DotText('Amended', color: KlonnColors.blue)],
            ],
          ),
        ),
      ],
    );
  }
}

class BillingScreen extends StatelessWidget {
  final void Function(String msg) onToast;
  const BillingScreen({super.key, required this.onToast});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHead(
          title: 'Billing / Claims',
          subtitle: 'Charge capture with NHIA/NHIS fields · separated from cash billing',
          actions: [KButton('Export claims', kind: KButtonKind.primary, onTap: () => onToast('Claim export queued for NHIA portal'))],
        ),
        KCard(
          title: 'Open claims this week',
          caption: 'Facility-scoped — a biller at this facility sees only its own',
          child: KTable(
            columns: const ['Claim', 'Patient', 'Status'],
            rows: [
              [const Text('CLM-2026-0412'), const Text('Kwame Mensah'), const DotText('Submitted', color: KlonnColors.green)],
              [const Text('CLM-2026-0413'), const Text('Ama Serwaa'), const DotText('Pending review', color: KlonnColors.gold)],
              [const Text('CLM-2026-0414'), const Text('Yaw Boateng'), const DotText('Draft', color: KlonnColors.ink2)],
            ],
          ),
        ),
      ],
    );
  }
}

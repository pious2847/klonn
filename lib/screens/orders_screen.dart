import 'package:flutter/material.dart';

import '../theme/klonn_theme.dart';
import '../widgets/widgets.dart';

/// Simple list screen reused for Orders and Medication Admin.
class SimpleOrderScreen extends StatelessWidget {
  final String title, subtitle;
  final void Function(String msg) onToast;
  const SimpleOrderScreen({super.key, required this.title, required this.subtitle, required this.onToast});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHead(
          title: title,
          subtitle: subtitle,
          actions: [KButton('+ New order', kind: KButtonKind.primary, onTap: () => onToast('Order entry opened'))],
        ),
        KCard(
          title: 'Pending',
          caption: 'Due within the hour',
          child: KTable(
            columns: const ['Order', 'Patient', 'Status'],
            rows: [
              [const Text('Ceftriaxone 1g IV'), const Text('Kwame Mensah · Bed 04'), const DotText('Due 15:00', color: KlonnColors.red, bold: true)],
              [const Text('Paracetamol 1g PO'), const Text('Yaw Boateng · Bed 18'), const DotText('Scheduled', color: KlonnColors.gold)],
              [const Text('CBC repeat'), const Text('Ama Serwaa · Bed 11'), const DotText('Collected', color: KlonnColors.green)],
            ],
          ),
        ),
      ],
    );
  }
}

class MedsScreen extends StatelessWidget {
  final void Function(String msg) onToast;
  const MedsScreen({super.key, required this.onToast});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHead(
          title: 'Medication Administration',
          subtitle: 'Medication Administration Record · Medical Ward · this shift',
          actions: [KButton('+ Record administration', kind: KButtonKind.primary, onTap: () => onToast('Administration recorded'))],
        ),
        KCard(
          title: 'This shift',
          caption: 'Five rights · always verified',
          child: KTable(
            columns: const ['Patient', 'Medication', 'Status'],
            rows: [
              [const Text('Kwame Mensah'), const Text('Ceftriaxone 1g IV · 14:00'), const DotText('Due', color: KlonnColors.red, bold: true)],
              [const Text('Yaw Boateng'), const Text('Paracetamol 1g PO · 14:30'), const DotText('Due', color: KlonnColors.gold)],
              [const Text('Ama Serwaa'), const Text('Metformin 500mg PO · 08:00'), const DotText('Given', color: KlonnColors.green)],
            ],
          ),
        ),
      ],
    );
  }
}

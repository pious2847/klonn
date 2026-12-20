import 'package:flutter/material.dart';

import '../theme/klonn_theme.dart';
import '../widgets/widgets.dart';

class AdtScreen extends StatelessWidget {
  final void Function(String msg) onToast;
  const AdtScreen({super.key, required this.onToast});

  @override
  Widget build(BuildContext context) {
    final beds = ['01','02','03','04','05','06','07','08','09','10','11','12'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHead(
          title: 'ADT / Bed Board',
          subtitle: 'Medical Ward · 24 beds · 21 occupied',
          actions: [KButton('+ Admit patient', kind: KButtonKind.primary, onTap: () => onToast('Admission dialog opened'))],
        ),
        KCard(
          title: 'Bed occupancy',
          caption: 'Tap a bed to assign or discharge',
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final b in beds) _Bed(id: b, status: _statusFor(b)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        KCard(
          title: 'Recent movements',
          caption: 'Encounter events · append-only',
          child: KTable(
            columns: const ['Time', 'Patient', 'Event'],
            rows: [
              [const Text('14:02'), const Text('Ama Serwaa'), const DotText('Admitted · Bed 11', color: KlonnColors.green)],
              [const Text('13:47'), const Text('Yaw Boateng'), const DotText('Discharge ordered', color: KlonnColors.gold)],
              [const Text('11:20'), const Text('Kwame Mensah'), const DotText('Transferred within ward', color: KlonnColors.ink2)],
            ],
          ),
        ),
      ],
    );
  }

  String _statusFor(String id) {
    if (const ['04', '11', '18'].contains(id)) return 'occupied';
    if (id == '08') return 'cleaning';
    return 'free';
  }
}

class _Bed extends StatelessWidget {
  final String id;
  final String status;
  const _Bed({required this.id, required this.status});

  @override
  Widget build(BuildContext context) {
    final (bg, border, fg) = switch (status) {
      'occupied' => (KlonnColors.tealSoft, KlonnColors.teal, KlonnColors.tealDark),
      'cleaning' => (KlonnColors.goldSoft, const Color(0xFFECD8A6), KlonnColors.gold),
      _ => (KlonnColors.line2, KlonnColors.line, KlonnColors.ink3),
    };
    return Container(
      width: 62,
      height: 54,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(id, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: fg)),
          Text(status == 'occupied' ? 'in use' : status, style: TextStyle(fontSize: 8.5, color: fg)),
        ],
      ),
    );
  }
}

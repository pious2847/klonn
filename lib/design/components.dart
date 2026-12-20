import 'package:flutter/material.dart';

import 'klonn_tokens.dart';

/// A blended surface section. No shadow — it shares the canvas family and is
/// outlined by a hairline, so it reads as part of the interface.
class KPanel extends StatelessWidget {
  final String? title;
  final String? caption;
  final Widget? action;
  final Widget child;
  final EdgeInsetsGeometry padding;

  const KPanel({
    super.key,
    this.title,
    this.caption,
    this.action,
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: KlonnColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: KlonnColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null || action != null)
            Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: KlonnColors.line)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title!, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                        if (caption != null) ...[
                          const SizedBox(height: 2),
                          Text(caption!, style: KlonnText.muted),
                        ],
                      ],
                    ),
                  ),
                  ?action,
                ],
              ),
            ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// An inline stat band — one container with dividers between metrics. It sits
/// flush in the page rather than floating as separate cards.
class KStatStrip extends StatelessWidget {
  final List<KStat> stats;
  const KStatStrip({super.key, required this.stats});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth >= 1000
          ? stats.length.clamp(1, 5)
          : c.maxWidth >= 620
              ? 2
              : 1;
      final rows = (stats.length / cols).ceil();
      return Container(
        decoration: BoxDecoration(
          color: KlonnColors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: KlonnColors.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var r = 0; r < rows; r++)
              IntrinsicHeight(
                child: Row(
                  children: [
                    for (var i = r * cols; i < (r + 1) * cols && i < stats.length; i++) ...[
                      if (i > r * cols) const VerticalDivider(width: 1, color: KlonnColors.line),
                      Expanded(child: _StatCell(stat: stats[i])),
                    ],
                  ],
                ),
              ),
          ],
        ),
      );
    });
  }
}

class KStat {
  final String label;
  final String value;
  final String? detail;
  final String? delta;
  final Color? valueColor;
  final IconData? icon;

  const KStat({
    required this.label,
    required this.value,
    this.detail,
    this.delta,
    this.valueColor,
    this.icon,
  });
}

class _StatCell extends StatelessWidget {
  final KStat stat;
  const _StatCell({required this.stat});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (stat.icon != null) ...[
                Icon(stat.icon, size: 14, color: KlonnColors.ink3),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(stat.label.toUpperCase(), style: KlonnText.cap,
                    overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(stat.value,
              style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                  color: stat.valueColor ?? KlonnColors.ink,
                  fontFamily: 'Segoe UI')),
          if (stat.detail != null) ...[
            const SizedBox(height: 2),
            Text(stat.detail!, style: KlonnText.muted, overflow: TextOverflow.ellipsis),
          ],
          if (stat.delta != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: KlonnColors.greenSoft,
                borderRadius: BorderRadius.circular(100),
              ),
              child: Text(stat.delta!,
                  style: const TextStyle(
                      fontSize: 10, fontWeight: FontWeight.w700, color: KlonnColors.green)),
            ),
          ],
        ],
      ),
    );
  }
}

enum KTone { neutral, positive, warning, critical, info, brand }

class KStatus extends StatelessWidget {
  final String label;
  final KTone tone;
  final bool dot;
  const KStatus(this.label, {super.key, this.tone = KTone.neutral, this.dot = true});

  @override
  Widget build(BuildContext context) {
    final c = switch (tone) {
      KTone.positive => (KlonnColors.greenSoft, KlonnColors.green),
      KTone.warning => (KlonnColors.goldSoft, KlonnColors.gold),
      KTone.critical => (KlonnColors.redSoft, KlonnColors.red),
      KTone.info => (KlonnColors.blueSoft, KlonnColors.blue),
      KTone.brand => (KlonnColors.tealSoft, KlonnColors.tealDark),
      KTone.neutral => (KlonnColors.surfaceHover, KlonnColors.ink2),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: c.$1,
        borderRadius: BorderRadius.circular(100),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(width: 6, height: 6,
                decoration: BoxDecoration(color: c.$2, shape: BoxShape.circle)),
            const SizedBox(width: 6),
          ],
          Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: c.$2)),
        ],
      ),
    );
  }
}

enum KButtonKind { standard, primary, danger, ghost }

class KButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final KButtonKind kind;
  final VoidCallback? onTap;
  const KButton(this.label, {super.key, this.icon, this.kind = KButtonKind.standard, this.onTap});

  @override
  Widget build(BuildContext context) {
    final (bg, fg, border) = switch (kind) {
      KButtonKind.primary => (KlonnColors.teal, Colors.white, KlonnColors.teal),
      KButtonKind.danger => (KlonnColors.red, Colors.white, KlonnColors.red),
      KButtonKind.ghost => (Colors.transparent, KlonnColors.ink2, Colors.transparent),
      KButtonKind.standard => (KlonnColors.surface, KlonnColors.ink, KlonnColors.line),
    };
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 15, color: fg), const SizedBox(width: 6)],
              Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}

class KIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  const KIconButton({
    super.key, required this.icon, required this.tooltip, required this.onTap, this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? KlonnColors.tealSoft : KlonnColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: active ? KlonnColors.teal : KlonnColors.line),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 34, height: 34,
            child: Icon(icon, size: 16,
                color: active ? KlonnColors.tealDark : KlonnColors.ink2),
          ),
        ),
      ),
    );
  }
}

class KAvatar extends StatelessWidget {
  final String initials;
  final double size;
  const KAvatar(this.initials, {super.key, this.size = 32});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size, height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: KlonnColors.tealSoft,
        border: Border.all(color: KlonnColors.teal.withValues(alpha: 0.25)),
      ),
      child: Text(initials,
          style: TextStyle(
              fontSize: size * 0.36, fontWeight: FontWeight.w700, color: KlonnColors.tealDark)),
    );
  }
}

class KEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  const KEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52, height: 52,
            decoration: BoxDecoration(
              color: KlonnColors.surfaceHover,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, size: 24, color: KlonnColors.ink3),
          ),
          const SizedBox(height: 14),
          Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          const SizedBox(height: 5),
          Text(message, textAlign: TextAlign.center, style: KlonnText.muted),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}

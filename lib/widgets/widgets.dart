import 'package:flutter/material.dart';

import '../theme/klonn_theme.dart';

/// A titled surface card — the main content primitive.
class KCard extends StatelessWidget {
  final String? title;
  final String? caption;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Widget? trailing;

  const KCard({
    super.key,
    this.title,
    this.caption,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: KlonnColors.surface,
        borderRadius: BorderRadius.circular(KlonnTheme.radius),
        border: Border.all(color: KlonnColors.line),
        boxShadow: const [
          BoxShadow(color: Color(0x0D10202A), blurRadius: 34, offset: Offset(0, 10)),
          BoxShadow(color: Color(0x0D10202A), blurRadius: 2, offset: Offset(0, 1)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (caption != null) ...[
            Text(caption!.toUpperCase(), style: KlonnText.cap),
            const SizedBox(height: 2),
          ],
          if (title != null || trailing != null) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null)
                  Expanded(
                    child: Text(title!,
                        style: const TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w700, color: KlonnColors.ink)),
                  ),
                ?trailing,              ],
            ),
            const SizedBox(height: 8),
          ],
          child,
        ],
      ),
    );
  }
}

enum ChipTone { ok, warn, off, info, neutral }

class StatusChip extends StatelessWidget {
  final String label;
  final ChipTone tone;
  final bool dot;

  const StatusChip(this.label, {super.key, this.tone = ChipTone.ok, this.dot = true});

  @override
  Widget build(BuildContext context) {
    final (bg, fg, border) = switch (tone) {
      ChipTone.ok => (KlonnColors.greenSoft, KlonnColors.green, const Color(0xFFC7E6D7)),
      ChipTone.warn => (KlonnColors.goldSoft, KlonnColors.gold, const Color(0xFFECD8A6)),
      ChipTone.off => (KlonnColors.redSoft, KlonnColors.red, const Color(0xFFF1C8D3)),
      ChipTone.info => (KlonnColors.blueSoft, KlonnColors.blue, const Color(0xFFC7DAF1)),
      ChipTone.neutral => (KlonnColors.line2, KlonnColors.ink2, KlonnColors.line),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(100),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
          ],
          Text(label,
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: fg)),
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
      KButtonKind.standard => (Colors.white, KlonnColors.ink, KlonnColors.line),
    };
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(KlonnTheme.radiusSm),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KlonnTheme.radiusSm),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(KlonnTheme.radiusSm),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: fg),
                const SizedBox(width: 6),
              ],
              Text(label,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Page heading: title, subtitle, and optional trailing actions.
class PageHead extends StatelessWidget {
  final String title;
  final String subtitle;
  final List<Widget> actions;

  const PageHead({super.key, required this.title, required this.subtitle, this.actions = const []});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: KlonnText.pageTitle),
                const SizedBox(height: 3),
                Text(subtitle, style: KlonnText.pageSub),
              ],
            ),
          ),
          ...actions.map((a) => Padding(padding: const EdgeInsets.only(left: 8), child: a)),
        ],
      ),
    );
  }
}

/// A compact key/value table row used on several screens.
class KTable extends StatelessWidget {
  final List<String> columns;
  final List<List<Widget>> rows;

  const KTable({super.key, required this.columns, required this.rows});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: const BoxDecoration(
            color: KlonnColors.line2,
            borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
          ),
          child: Row(
            children: [
              for (var i = 0; i < columns.length; i++)
                Expanded(
                  flex: i == 0 ? 3 : 2,
                  child: Text(columns[i].toUpperCase(), style: KlonnText.cap),
                ),
            ],
          ),
        ),
        for (var r = 0; r < rows.length; r++)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              border: const Border(bottom: BorderSide(color: KlonnColors.line2)),
              color: r.isEven ? Colors.white : const Color(0xFFFAFCFD),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < columns.length; i++)
                  Expanded(
                    flex: i == 0 ? 3 : 2,
                    child: DefaultTextStyle(
                      style: const TextStyle(fontSize: 12, color: KlonnColors.ink),
                      child: rows[r][i],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A small dot + text status indicator used in tables.
class DotText extends StatelessWidget {
  final String text;
  final Color color;
  final bool bold;
  const DotText(this.text, {super.key, this.color = KlonnColors.green, this.bold = false});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text,
              style: TextStyle(
                  fontSize: 12,
                  color: KlonnColors.ink,
                  fontWeight: bold ? FontWeight.w600 : FontWeight.w400)),
        ),
      ],
    );
  }
}

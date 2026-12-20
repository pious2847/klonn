import 'package:flutter/material.dart';

import '../models/models.dart';
import '../models/nav_catalog.dart';
import '../theme/klonn_theme.dart';

/// The collapsible navigation rail. Expanded: icon + label.
/// Collapsed: icon only, with the label shown as a tooltip on hover.
///
/// This is the Flutter realisation of the prototype's sidebar requirement:
/// "once they collapse it they only have the icons, with a tooltip where
/// they hover they'll see what it is."
class KlonnRail extends StatelessWidget {
  final RoleProfile role;
  final String currentPage;
  final bool collapsed;
  final ValueChanged<String> onGo;
  final VoidCallback onToggleCollapse;
  final VoidCallback onOpenGuide;
  final ValueChanged<String> onRoleChanged;
  final VoidCallback onBreakGlass;

  const KlonnRail({
    super.key,
    required this.role,
    required this.currentPage,
    required this.collapsed,
    required this.onGo,
    required this.onToggleCollapse,
    required this.onOpenGuide,
    required this.onRoleChanged,
    required this.onBreakGlass,
  });

  static const double expandedWidth = 232;
  static const double collapsedWidth = 68;

  @override
  Widget build(BuildContext context) {
    final visible = <NavItem>[];
    for (final item in kNavItems) {
      if (role.nav.contains(item.id)) visible.add(item);
    }
    final clinical = visible.where((i) => i.group == 'Clinical').toList();
    final foundation = visible.where((i) => i.group == 'Foundation').toList();
    final administration = visible.where((i) => i.group == 'Administration').toList();

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      width: collapsed ? collapsedWidth : expandedWidth,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [KlonnColors.railTop, KlonnColors.railBottom],
        ),
      ),
      child: Column(
        crossAxisAlignment:
            collapsed ? CrossAxisAlignment.center : CrossAxisAlignment.stretch,
        children: [
          _Brand(collapsed: collapsed),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: collapsed
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.stretch,
                children: [
                  if (clinical.isNotEmpty) ...[
                    _GroupLabel('Clinical', collapsed: collapsed),
                    ...clinical.map((i) => _NavRow(
                          item: i,
                          active: i.id == currentPage,
                          collapsed: collapsed,
                          onTap: () => onGo(i.id),
                        )),
                  ],
                  if (foundation.isNotEmpty) ...[
                    _GroupLabel('Foundation', collapsed: collapsed),
                    ...foundation.map((i) => _NavRow(
                          item: i,
                          active: i.id == currentPage,
                          collapsed: collapsed,
                          onTap: () => onGo(i.id),
                        )),
                  ],
                  if (administration.isNotEmpty) ...[
                    _GroupLabel('Administration', collapsed: collapsed),
                    ...administration.map((i) => _NavRow(
                          item: i,
                          active: i.id == currentPage,
                          collapsed: collapsed,
                          onTap: () => onGo(i.id),
                        )),
                  ],
                ],
              ),
            ),
          ),
          _ActionButton(
            collapsed: collapsed,
            icon: collapsed ? Icons.chevron_right : Icons.chevron_left,
            label: collapsed ? 'Expand' : 'Collapse',
            tooltip: 'Collapse sidebar (Ctrl+B)',
            onTap: onToggleCollapse,
          ),
          _ActionButton(
            collapsed: collapsed,
            icon: Icons.help_outline,
            label: 'Quick guide',
            tooltip: 'Quick guide',
            onTap: onOpenGuide,
          ),
          const SizedBox(height: 4),
          _UserCard(
            role: role,
            collapsed: collapsed,
            onRoleChanged: onRoleChanged,
            onBreakGlass: onBreakGlass,
          ),
        ],
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  final bool collapsed;
  const _Brand({required this.collapsed});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(collapsed ? 0 : 18, 16, collapsed ? 0 : 18, 12),
      child: Row(
        mainAxisAlignment:
            collapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [KlonnColors.teal, Color(0xFF37A9AD)],
              ),
              boxShadow: const [
                BoxShadow(color: Color(0x660E7C86), blurRadius: 12, offset: Offset(0, 4)),
              ],
            ),
            child: const Text('K',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
          ),
          if (!collapsed) ...[
            const SizedBox(width: 10),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Klonn',
                    style: TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14)),
                Text('BY TOVO LABS',
                    style: TextStyle(
                        color: Color(0xFF6F8B98), fontSize: 9, letterSpacing: 1.3)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  final String text;
  final bool collapsed;
  const _GroupLabel(this.text, {required this.collapsed});

  @override
  Widget build(BuildContext context) {
    if (collapsed) return const SizedBox(height: 8);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 6),
      child: Text(text.toUpperCase(),
          style: const TextStyle(
              color: Color(0xFF5F7D8A),
              fontSize: 9,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.4)),
    );
  }
}

class _NavRow extends StatelessWidget {
  final NavItem item;
  final bool active;
  final bool collapsed;
  final VoidCallback onTap;
  const _NavRow({
    required this.item,
    required this.active,
    required this.collapsed,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: EdgeInsets.symmetric(horizontal: collapsed ? 10 : 12, vertical: 2),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          hoverColor: Colors.white.withValues(alpha: 0.06),
          child: Container(
            height: 38,
            padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 10),
            decoration: active
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    gradient: const LinearGradient(
                      colors: [Color(0x520E7C86), Color(0x140E7C86)],
                    ),
                    border: const Border(
                      left: BorderSide(color: KlonnColors.teal, width: 3),
                    ),
                  )
                : null,
            child: Row(
              mainAxisAlignment:
                  collapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
              children: [
                Icon(item.icon,
                    size: 17,
                    color: active ? Colors.white : const Color(0xFFA9C0CA)),
                if (!collapsed) ...[
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(item.label,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: active ? Colors.white : const Color(0xFFA9C0CA),
                            fontSize: 12.5)),
                  ),
                  if (item.badge != null) _Badge(text: item.badge!, soft: item.badgeSoft),
                ],
              ],
            ),
          ),
        ),
      ),
    );

    if (!collapsed) return row;

    // Collapsed: icon only, with label as a tooltip on hover/focus.
    // The badge floats on a Stack rather than a Row to keep Positioned valid.
    return Tooltip(
      message: item.label,
      preferBelow: false,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          row,
          if (item.badge != null)
            Positioned(
              right: 12,
              top: 5,
              child: _Badge(text: item.badge!, soft: item.badgeSoft, mini: true),
            ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  final bool soft;
  final bool mini;
  const _Badge({required this.text, required this.soft, this.mini = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: mini ? 4 : 6, vertical: 1),
      decoration: BoxDecoration(
        color: soft ? Colors.white.withValues(alpha: 0.14) : KlonnColors.red,
        borderRadius: BorderRadius.circular(100),
      ),
      child: Text(text,
          style: TextStyle(
              color: Colors.white, fontSize: mini ? 8 : 9, fontWeight: FontWeight.w700)),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final bool collapsed;
  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  const _ActionButton({
    required this.collapsed,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final btn = Padding(
      padding: EdgeInsets.symmetric(horizontal: collapsed ? 10 : 12, vertical: 3),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          hoverColor: Colors.white.withValues(alpha: 0.07),
          child: Container(
            height: 34,
            width: double.infinity,
            alignment: collapsed ? Alignment.center : Alignment.centerLeft,
            padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Row(
              mainAxisSize: collapsed ? MainAxisSize.min : MainAxisSize.max,
              children: [
                Icon(icon, size: 17, color: const Color(0xFF9DB4BF)),
                if (!collapsed) ...[
                  const SizedBox(width: 9),
                  Text(label,
                      style: const TextStyle(fontSize: 11.5, color: Color(0xFF9DB4BF))),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (!collapsed) return Tooltip(message: tooltip, child: btn);
    return Tooltip(message: tooltip, preferBelow: false, child: btn);
  }
}

class _UserCard extends StatelessWidget {
  final RoleProfile role;
  final bool collapsed;
  final ValueChanged<String> onRoleChanged;
  final VoidCallback onBreakGlass;
  const _UserCard({
    required this.role,
    required this.collapsed,
    required this.onRoleChanged,
    required this.onBreakGlass,
  });

  @override
  Widget build(BuildContext context) {
    final avatar = Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [Color(0xFF3D7D86), Color(0xFF2C5E6B)],
        ),
      ),
      child: Text(role.initials,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 11)),
    );

    if (collapsed) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
        child: Tooltip(
          message: '${role.name}\n${role.role}',
          preferBelow: false,
          child: avatar,
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 14),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              avatar,
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(role.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                    Text(role.role,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: KlonnColors.railMuted, fontSize: 10)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Container(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF1C3844),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFF2C4A57)),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: role.id,
                isExpanded: true,
                iconSize: 16,
                iconEnabledColor: const Color(0xFF9DB4BF),
                dropdownColor: const Color(0xFF1C3844),
                style: const TextStyle(color: Color(0xFFCFE0E6), fontSize: 10.5),
                onChanged: (v) {
                  if (v != null) onRoleChanged(v);
                },
                items: const [
                  DropdownMenuItem(value: 'physician', child: Text('Physician · Medical Ward')),
                  DropdownMenuItem(value: 'nurse', child: Text('Nurse · Medical Ward')),
                  DropdownMenuItem(value: 'biller', child: Text('Biller · Accounts')),
                  DropdownMenuItem(value: 'director', child: Text('Facility Director')),
                  DropdownMenuItem(value: 'lab', child: Text('Lab Scientist')),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../design/klonn_logo.dart';
import '../design/klonn_tokens.dart';

/// Split-screen login: form on the left, branded visual on the right —
/// modeled on the Qoder reference. On narrow widths it stacks gracefully.
class LoginScreen extends StatefulWidget {
  final VoidCallback onSignIn;
  const LoginScreen({super.key, required this.onSignIn});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _user = TextEditingController(text: 'a.kofi');
  final _pass = TextEditingController(text: '••••••••');
  bool _obscure = true;
  bool _remember = true;
  String _lang = 'English';

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KlonnColors.surface,
      body: LayoutBuilder(builder: (context, c) {
        final split = c.maxWidth >= 900;
        if (split) {
          return Row(
            children: [
              SizedBox(width: c.maxWidth * 0.44, child: _formPane(context)),
              Expanded(child: _visualPane(context)),
            ],
          );
        }
        return SingleChildScrollView(child: _formPane(context, compact: true));
      }),
    );
  }

  Widget _formPane(BuildContext context, {bool compact = false}) {
    // A fixed-height split pane must survive short, wide windows (e.g. 1080x620).
    // Use a scroll view with a minimum-height constraint instead of a Spacer in
    // a bounded Column — that is what produced the bottom overflow.
    return LayoutBuilder(builder: (context, constraints) {
      final h = constraints.maxHeight;
      final topGap = compact ? 28.0 : (h * 0.07).clamp(18.0, 72.0).toDouble();
      final gapBeforeFooter = compact ? 24.0 : (h * 0.05).clamp(20.0, 48.0).toDouble();
      final padH = compact ? 24.0 : 56.0;
      final padV = compact ? 24.0 : 28.0;

      return SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: compact ? 0.0 : (h - padV * 2).clamp(0.0, double.infinity),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const KlonnLogo(size: 40, showWordmark: true),
              SizedBox(height: topGap),
              const Text(
                'Welcome back',
                style: TextStyle(
                    fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.7),
              ),
              const SizedBox(height: 6),
              const Text(
                'Sign in to your clinical workspace',
                style: TextStyle(fontSize: 14, color: KlonnColors.ink2),
              ),
              SizedBox(height: compact ? 24 : 28),
              _field('Username or staff ID', Icons.person_outline, _user),
              const SizedBox(height: 14),
              _field(
                'Password',
                Icons.lock_outline,
                _pass,
                obscure: _obscure,
                suffix: IconButton(
                  icon: Icon(
                    _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    size: 18,
                    color: KlonnColors.ink3,
                  ),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: Checkbox(
                      value: _remember,
                      onChanged: (v) => setState(() => _remember = v ?? false),
                      side: const BorderSide(color: KlonnColors.lineStrong),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Flexible(
                    child: Text('Remember this device', style: KlonnText.muted),
                  ),
                  TextButton(
                    onPressed: () {},
                    child: const Text('Forgot password?',
                        style: TextStyle(fontSize: 11.5, color: KlonnColors.teal)),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: widget.onSignIn,
                  style: FilledButton.styleFrom(
                    backgroundColor: KlonnColors.teal,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Sign in securely',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: KlonnColors.tealSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 15, color: KlonnColors.tealDark),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Offline-first: you can keep working on the facility LAN even if the internet is unavailable.',
                        style: TextStyle(fontSize: 11, color: KlonnColors.tealDark, height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: gapBeforeFooter),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  DropdownButton<String>(
                    value: _lang,
                    iconSize: 14,
                    underline: const SizedBox.shrink(),
                    style: const TextStyle(fontSize: 11.5, color: KlonnColors.ink2),
                    onChanged: (v) {
                      if (v != null) setState(() => _lang = v);
                    },
                    items: const [
                      DropdownMenuItem(value: 'English', child: Text('English')),
                      DropdownMenuItem(value: 'Twi', child: Text('Twi')),
                      DropdownMenuItem(value: 'Français', child: Text('Français')),
                    ],
                  ),
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton(
                        onPressed: () {},
                        child: const Text("Can't sign in?",
                            style: TextStyle(fontSize: 11, color: KlonnColors.ink2)),
                      ),
                      TextButton(
                        onPressed: () {},
                        child: const Text('Network settings',
                            style: TextStyle(fontSize: 11, color: KlonnColors.ink2)),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text('Klonn — by Tovo Labs · v1.0.0',
                  style: TextStyle(fontSize: 10, color: KlonnColors.ink3)),
            ],
          ),
        ),
      );
    });
  }

  Widget _field(
    String label,
    IconData icon,
    TextEditingController controller, {
    bool obscure = false,
    Widget? suffix,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 18, color: KlonnColors.ink3),
        suffixIcon: suffix,
        labelStyle: const TextStyle(fontSize: 12, color: KlonnColors.ink2),
      ),
    );
  }

  Widget _visualPane(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(0, 20, 20, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: KlonnColors.chrome,
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Coded abstract "calm clinical" scene — lush teal depth with light.
          CustomPaint(painter: _ScenePainter()),
          Positioned(
            left: 40,
            top: 40,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(100),
                border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.health_and_safety_outlined, size: 15, color: Colors.white),
                  SizedBox(width: 8),
                  Text('Care that never stops',
                      style: TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
          Positioned(
            left: 40,
            right: 40,
            bottom: 44,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Built for the ward.\nReady for anything.',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                      letterSpacing: -0.5),
                ),
                const SizedBox(height: 12),
                Text(
                  'Offline-first clinical records, facility-defined permissions, and continuity when networks fail.',
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: 12.5,
                      height: 1.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScenePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final bg = Paint()
      ..shader = LinearGradient(
        colors: const [Color(0xFF06333A), Color(0xFF0B5B60), Color(0xFF0E7C86)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, bg);

    // Soft radial light, like sun through leaves.
    final light = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.55, 0.28),
        radius: 0.75,
        colors: [
          Colors.white.withValues(alpha: 0.22),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, light);

    // Layered organic bands, like a canopy/forest horizon.
    final bands = [
      (0.62, const Color(0xFF0A4A50)),
      (0.74, const Color(0xFF084045)),
      (0.86, const Color(0xFF06363B)),
    ];
    for (final (y, color) in bands) {
      final path = Path()
        ..moveTo(0, size.height * (y + 0.05))
        ..quadraticBezierTo(size.width * 0.3, size.height * (y - 0.06),
            size.width * 0.55, size.height * y)
        ..quadraticBezierTo(size.width * 0.8, size.height * (y + 0.06),
            size.width, size.height * (y - 0.02))
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

import 'package:flutter/material.dart';

/// Klonn design tokens — "calm clinical premium".
/// Sourced from the validated prototype (research/prototype/HMS_Prototype.html)
/// so the built app and the visual contract share one palette.
class KlonnColors {
  // Surfaces & ink
  static const bg = Color(0xFFEEF1F4);
  static const surface = Color(0xFFFFFFFF);
  static const ink = Color(0xFF16242E);
  static const ink2 = Color(0xFF526571);
  static const ink3 = Color(0xFF7D8F9B);
  static const line = Color(0xFFDDE4E9);
  static const line2 = Color(0xFFEAF0F3);

  // Brand / chrome
  static const chrome = Color(0xFF0D1C26);
  static const chrome2 = Color(0xFF12242F);
  static const railTop = Color(0xFF122A35);
  static const railBottom = Color(0xFF0F232C);
  static const railText = Color(0xFFC3D5DC);
  static const railMuted = Color(0xFF8FA9B5);

  // Accent
  static const teal = Color(0xFF0E7C86);
  static const tealDark = Color(0xFF0A626B);
  static const tealSoft = Color(0xFFE5F3F2);
  static const slate = Color(0xFF2B4A5B);
  static const gold = Color(0xFFA8761C);
  static const goldSoft = Color(0xFFFBF2DD);

  // Status
  static const red = Color(0xFFB02A43);
  static const redSoft = Color(0xFFFBE9EE);
  static const green = Color(0xFF137A53);
  static const greenSoft = Color(0xFFE5F3EC);
  static const blue = Color(0xFF2A5F9E);
  static const blueSoft = Color(0xFFE8F0F9);
  static const violet = Color(0xFF5B45A6);
  static const violetSoft = Color(0xFFEFEAF9);
}

class KlonnTheme {
  static const double radius = 12;
  static const double radiusSm = 8;

  static ThemeData get light {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: const ColorScheme.light(
        primary: KlonnColors.teal,
        onPrimary: Colors.white,
        secondary: KlonnColors.slate,
        surface: KlonnColors.surface,
        onSurface: KlonnColors.ink,
        error: KlonnColors.red,
      ),
      scaffoldBackgroundColor: KlonnColors.bg,
      fontFamily: 'Segoe UI',
    );

    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: KlonnColors.ink,
        displayColor: KlonnColors.ink,
      ),
      dividerTheme: const DividerThemeData(
        color: KlonnColors.line,
        thickness: 1,
        space: 1,
      ),
      cardTheme: CardThemeData(
        color: KlonnColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: const BorderSide(color: KlonnColors.line),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: const Color(0xFF0A151C),
          borderRadius: BorderRadius.circular(6),
        ),
        textStyle: const TextStyle(
          color: Colors.white,
          fontSize: 11.5,
          fontWeight: FontWeight.w500,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        waitDuration: const Duration(milliseconds: 120),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: KlonnColors.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: const BorderSide(color: KlonnColors.line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: const BorderSide(color: KlonnColors.line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          borderSide: const BorderSide(color: KlonnColors.teal, width: 1.5),
        ),
      ),
    );
  }
}

/// Small reusable text styles used across screens.
class KlonnText {
  static const pageTitle = TextStyle(
    fontSize: 21,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    color: KlonnColors.ink,
  );
  static const pageSub = TextStyle(
    fontSize: 12.5,
    color: KlonnColors.ink2,
  );
  static const cap = TextStyle(
    fontSize: 10.5,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.7,
    color: KlonnColors.ink3,
  );
  static const section = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.1,
    color: KlonnColors.ink3,
  );
  static const body = TextStyle(
    fontSize: 12.5,
    color: KlonnColors.ink,
    height: 1.5,
  );
  static const muted = TextStyle(
    fontSize: 11.5,
    color: KlonnColors.ink2,
  );
}

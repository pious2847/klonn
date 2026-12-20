import 'package:flutter/material.dart';

/// Klonn production design tokens.
///
/// The define characteristic: surfaces BLEND. Panels share the canvas family
/// and are divided by hairlines, not shadows. Depth is reserved for modals.
class KlonnColors {
  // Canvas family — panels live in this range so they blend.
  static const canvas = Color(0xFFF4F6F7);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceAlt = Color(0xFFFAFBFC);
  static const surfaceHover = Color(0xFFF2F5F6);

  // Ink
  static const ink = Color(0xFF14232D);
  static const ink2 = Color(0xFF51636F);
  static const ink3 = Color(0xFF8496A1);

  // Hairlines
  static const line = Color(0xFFE1E7EA);
  static const lineStrong = Color(0xFFCFD8DD);

  // Chrome
  static const chrome = Color(0xFF0D1C26);
  static const chromeSoft = Color(0xFF142B36);

  // Brand
  static const teal = Color(0xFF0E7C86);
  static const tealDark = Color(0xFF0A626B);
  static const tealSoft = Color(0xFFE6F3F2);

  // Status
  static const red = Color(0xFFB02A43);
  static const redSoft = Color(0xFFFBEDEF);
  static const green = Color(0xFF137A53);
  static const greenSoft = Color(0xFFE9F3EE);
  static const gold = Color(0xFF9A6A12);
  static const goldSoft = Color(0xFFFBF3DE);
  static const blue = Color(0xFF2A5F9E);
  static const blueSoft = Color(0xFFEBF1F8);
  static const violet = Color(0xFF5B45A6);
  static const violetSoft = Color(0xFFF0ECF9);
}

enum KDensity { compact, comfortable, spacious }

extension KDensityX on KDensity {
  double get rowHeight => switch (this) {
        KDensity.compact => 38,
        KDensity.comfortable => 48,
        KDensity.spacious => 60,
      };
  double get cellPadding => switch (this) {
        KDensity.compact => 8,
        KDensity.comfortable => 12,
        KDensity.spacious => 16,
      };
}

/// Accessibility preferences — adjustable at runtime from Settings.
class KAccessibility {
  final double fontScale;
  final bool highContrast;
  final bool reduceMotion;

  const KAccessibility({
    this.fontScale = 1.0,
    this.highContrast = false,
    this.reduceMotion = false,
  });

  KAccessibility copyWith({
    double? fontScale,
    bool? highContrast,
    bool? reduceMotion,
  }) {
    return KAccessibility(
      fontScale: fontScale ?? this.fontScale,
      highContrast: highContrast ?? this.highContrast,
      reduceMotion: reduceMotion ?? this.reduceMotion,
    );
  }
}

class KlonnTheme {
  static ThemeData light({
    KAccessibility a11y = const KAccessibility(),
    KDensity density = KDensity.comfortable,
  }) {
    final hc = a11y.highContrast;
    final ink = hc ? const Color(0xFF000000) : KlonnColors.ink;
    final ink2 = hc ? const Color(0xFF1A1A1A) : KlonnColors.ink2;
    final line = hc ? const Color(0xFF4A4A4A) : KlonnColors.line;
    final primary = hc ? const Color(0xFF005C66) : KlonnColors.teal;
    final error = hc ? const Color(0xFF8B0021) : KlonnColors.red;
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: ColorScheme.light(
        primary: primary,
        onPrimary: Colors.white,
        surface: KlonnColors.surface,
        onSurface: ink,
        error: error,
        outline: line,
      ),
      scaffoldBackgroundColor: hc ? Colors.white : KlonnColors.canvas,
      fontFamily: 'Segoe UI',
      visualDensity: switch (density) {
        KDensity.compact => VisualDensity.compact,
        KDensity.comfortable => VisualDensity.standard,
        KDensity.spacious => VisualDensity.comfortable,
      },
      materialTapTargetSize: density == KDensity.compact
          ? MaterialTapTargetSize.shrinkWrap
          : MaterialTapTargetSize.padded,
      pageTransitionsTheme: a11y.reduceMotion
          ? const PageTransitionsTheme(
              builders: {
                TargetPlatform.windows: _NoMotionTransitions(),
                TargetPlatform.macOS: _NoMotionTransitions(),
                TargetPlatform.linux: _NoMotionTransitions(),
                TargetPlatform.android: _NoMotionTransitions(),
                TargetPlatform.iOS: _NoMotionTransitions(),
              },
            )
          : const PageTransitionsTheme(),
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(
        bodyColor: ink,
        displayColor: ink,
        fontFamily: 'Segoe UI',
      ).merge(_scaled(a11y.fontScale)),
      dividerTheme: DividerThemeData(
        color: line,
        thickness: hc ? 2 : 1,
        space: 1,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: KlonnColors.chrome,
          borderRadius: BorderRadius.circular(6),
        ),
        textStyle: const TextStyle(color: Colors.white, fontSize: 11.5),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        waitDuration: const Duration(milliseconds: 120),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: hc ? const Color(0xFFF2F2F2) : KlonnColors.surface,
        hintStyle: TextStyle(color: ink2),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: _inputBorder(line),
        enabledBorder: _inputBorder(line),
        focusedBorder: _inputBorder(primary, width: hc ? 2.5 : 1.5),
      ),
    );
  }

  static OutlineInputBorder _inputBorder(Color c, {double width = 1}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: c, width: width),
      );

  static TextTheme _scaled(double s) => TextTheme(
        displayLarge: TextStyle(fontSize: 57 * s),
        displayMedium: TextStyle(fontSize: 45 * s),
        displaySmall: TextStyle(fontSize: 36 * s),
        headlineLarge: TextStyle(fontSize: 32 * s),
        headlineMedium: TextStyle(fontSize: 28 * s),
        headlineSmall: TextStyle(fontSize: 24 * s),
        titleLarge: TextStyle(fontSize: 22 * s),
        titleMedium: TextStyle(fontSize: 16 * s),
        titleSmall: TextStyle(fontSize: 14 * s),
        bodyLarge: TextStyle(fontSize: 16 * s),
        bodyMedium: TextStyle(fontSize: 13.5 * s),
        bodySmall: TextStyle(fontSize: 11.5 * s),
        labelLarge: TextStyle(fontSize: 13 * s),
        labelMedium: TextStyle(fontSize: 11 * s),
        labelSmall: TextStyle(fontSize: 10 * s),
      );
}

class _NoMotionTransitions extends PageTransitionsBuilder {
  const _NoMotionTransitions();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      child;
}

class KlonnText {
  static const title = TextStyle(
    fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.4,
    color: KlonnColors.ink, fontFamily: 'Segoe UI');
  static const subtitle = TextStyle(
    fontSize: 12.5, color: KlonnColors.ink2, fontFamily: 'Segoe UI');
  static const cap = TextStyle(
    fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: 0.9,
    color: KlonnColors.ink3, fontFamily: 'Segoe UI');
  static const body = TextStyle(
    fontSize: 13, color: KlonnColors.ink, height: 1.5, fontFamily: 'Segoe UI');
  static const muted = TextStyle(
    fontSize: 11.5, color: KlonnColors.ink2, fontFamily: 'Segoe UI');
}

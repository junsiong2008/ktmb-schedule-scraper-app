import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Design tokens for the NextStop redesign.
///
/// Every screen reads colours through `context.ns` so dark and light mode
/// stay in step. Dark is the default look; light keeps the same hierarchy.
@immutable
class NsColors extends ThemeExtension<NsColors> {
  final Color ground;
  final Color surface;
  final Color surface2;
  final Color border;
  final Color borderStrong;
  final Color text;
  final Color muted;
  final Color label;
  final Color signal; // amber: the one action colour
  final Color onSignal;
  final Color live; // mint: anything that is live right now
  final Color danger;

  const NsColors({
    required this.ground,
    required this.surface,
    required this.surface2,
    required this.border,
    required this.borderStrong,
    required this.text,
    required this.muted,
    required this.label,
    required this.signal,
    required this.onSignal,
    required this.live,
    required this.danger,
  });

  static const dark = NsColors(
    ground: Color(0xFF0A0F1C),
    surface: Color(0xFF131A2B),
    surface2: Color(0xFF1F2A42),
    border: Color(0xFF263049),
    borderStrong: Color(0xFF2B3654),
    text: Color(0xFFF2F4F8),
    muted: Color(0xFF9AA4B8),
    label: Color(0xFF7F89A3),
    signal: Color(0xFFFFB23E),
    onSignal: Color(0xFF1A1204),
    live: Color(0xFF34D399),
    danger: Color(0xFFF87171),
  );

  static const light = NsColors(
    ground: Color(0xFFF4F6FA),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFEEF1F7),
    border: Color(0xFFE1E6EF),
    borderStrong: Color(0xFFCFD6E3),
    text: Color(0xFF0E1526),
    muted: Color(0xFF586379),
    label: Color(0xFF6B7690),
    signal: Color(0xFFF5A623),
    onSignal: Color(0xFF1A1204),
    live: Color(0xFF0E9F6E),
    danger: Color(0xFFDC2626),
  );

  @override
  NsColors copyWith() => this;

  @override
  NsColors lerp(ThemeExtension<NsColors>? other, double t) {
    if (other is! NsColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return NsColors(
      ground: l(ground, other.ground),
      surface: l(surface, other.surface),
      surface2: l(surface2, other.surface2),
      border: l(border, other.border),
      borderStrong: l(borderStrong, other.borderStrong),
      text: l(text, other.text),
      muted: l(muted, other.muted),
      label: l(label, other.label),
      signal: l(signal, other.signal),
      onSignal: l(onSignal, other.onSignal),
      live: l(live, other.live),
      danger: l(danger, other.danger),
    );
  }
}

/// Colours for the train lines. The API sends its own colours too; these are
/// used when a line is known by name so it looks the same on every screen.
class LineColors {
  static const seremban = Color(0xFF4C8DFF);
  static const portKlang = Color(0xFFF26B6B);
  static const ets = Color(0xFFC08CFF);
  static const skyPark = Color(0xFF2DD4BF);
  static const fallback = Color(0xFF8FA3C8);

  static Color forName(String name, {String? apiColor}) {
    final n = name.toUpperCase();
    if (n.contains('ETS') ||
        n.contains('GEMAS') ||
        n.contains('BUTTERWORTH') ||
        n.contains('PADANG BESAR')) {
      return ets;
    }
    if (n.contains('SKY PARK') || n.contains('TERMINAL SKYPARK')) {
      return skyPark;
    }
    if (n.contains('SEREMBAN') ||
        n.contains('BATU CAVES') ||
        n.contains('PULAU SEBANG')) {
      return seremban;
    }
    if (n.contains('PELABUHAN') ||
        n.contains('PORT KLANG') ||
        n.contains('TANJUNG MALIM')) {
      return portKlang;
    }
    if (apiColor != null && apiColor.isNotEmpty) return parse(apiColor);
    return fallback;
  }

  static Color parse(String hex) {
    final h = hex.replaceAll('#', '').trim();
    if (h.length == 6) {
      final v = int.tryParse(h, radix: 16);
      if (v != null) return Color(0xFF000000 | v);
    }
    return fallback;
  }

  static String toHex(Color c) {
    final v = c.toARGB32() & 0xFFFFFF;
    return '#${v.toRadixString(16).padLeft(6, '0')}';
  }
}

/// Motion tokens. Everything collapses to zero when the phone asks for
/// reduced motion.
class Motion {
  static const fast = Duration(milliseconds: 180);
  static const normal = Duration(milliseconds: 280);
  static const slow = Duration(milliseconds: 480);
  static const stagger = Duration(milliseconds: 40);
  static const curve = Curves.easeOutCubic;

  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  static Duration of(BuildContext context, Duration d) =>
      reduced(context) ? Duration.zero : d;
}

extension NsThemeX on BuildContext {
  NsColors get ns => Theme.of(this).extension<NsColors>() ?? NsColors.dark;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
}

class AppTheme {
  /// Space Grotesk for headings and times.
  static TextStyle display(
    BuildContext context, {
    double size = 28,
    FontWeight weight = FontWeight.w700,
    Color? color,
  }) {
    return GoogleFonts.spaceGrotesk(
      fontSize: size,
      fontWeight: weight,
      color: color ?? context.ns.text,
      height: 1.1,
      letterSpacing: size >= 24 ? -0.6 : -0.2,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  /// Small caps-style label above a group.
  static TextStyle overline(BuildContext context, {Color? color}) {
    return GoogleFonts.inter(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      letterSpacing: 1.1,
      color: color ?? context.ns.label,
    );
  }

  static TextStyle body(
    BuildContext context, {
    double size = 14,
    FontWeight weight = FontWeight.w500,
    Color? color,
  }) {
    return GoogleFonts.inter(
      fontSize: size,
      fontWeight: weight,
      color: color ?? context.ns.text,
    );
  }

  static ThemeData get darkTheme => _build(NsColors.dark, Brightness.dark);
  static ThemeData get lightTheme => _build(NsColors.light, Brightness.light);

  static ThemeData _build(NsColors c, Brightness b) {
    final base = ThemeData(brightness: b, useMaterial3: true);
    final text = GoogleFonts.interTextTheme(
      base.textTheme,
    ).apply(bodyColor: c.text, displayColor: c.text);
    final scheme = ColorScheme.fromSeed(seedColor: c.signal, brightness: b)
        .copyWith(
          primary: c.signal,
          onPrimary: c.onSignal,
          secondary: c.live,
          surface: c.surface,
          onSurface: c.text,
          outline: c.border,
          error: c.danger,
        );
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: c.ground,
      canvasColor: c.ground,
      textTheme: text,
      extensions: [c],
      appBarTheme: AppBarTheme(
        backgroundColor: c.ground,
        foregroundColor: c.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: GoogleFonts.spaceGrotesk(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: c.text,
        ),
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: c.border),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: c.borderStrong,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dividerTheme: DividerThemeData(color: c.border, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surface2,
        hintStyle: TextStyle(color: c.label),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: c.signal, width: 1.5),
        ),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: c.surface2,
        headerForegroundColor: c.text,
      ),
      timePickerTheme: TimePickerThemeData(backgroundColor: c.surface),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.surface2,
        contentTextStyle: TextStyle(color: c.text),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

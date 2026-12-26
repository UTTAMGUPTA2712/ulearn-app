import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The app's colours. Quiet slate and navy, with one soft blue for the thing to do next.
abstract final class Palette {
  static const ink = Color(0xFF0F172A);
  static const petrol = Color(0xFF1E3A5F);
  static const mist = Color(0xFFF4F6F8);
  static const night = Color(0xFF0F172A);
  static const accent = Color(0xFF9DB8E8);

  /// Error text on a topic's colour.
  static const errorText = Color(0xFFFFDAD3);

  /// The accent for text on a topic's colour.
  static const accentText = Color(0xFFC9D8F5);

  /// Answers and ratings. All are light enough for [ink] text.
  static const again = Color(0xFFF2B8B5);
  static const hard = Color(0xFFEBD9A6);
  static const good = Color(0xFFB4DCC2);
  static const easy = Color(0xFFB5CFEA);

  /// One per topic. All are dark enough for white text, also with water on top.
  static const worlds = [
    Color(0xFF1F3A5F), // navy
    Color(0xFF334155), // slate
    Color(0xFF134E4A), // pine
    Color(0xFF312E81), // indigo
    Color(0xFF3F3A52), // graphite violet
    Color(0xFF334039), // olive
  ];

  /// The same topic always gets the same colour.
  static Color world(String topic) {
    var h = 0;
    for (final c in topic.trim().toLowerCase().codeUnits) {
      h = (h * 31 + c) & 0x3fffffff;
    }
    return worlds[h % worlds.length];
  }
}

final lightTheme = _build(ColorScheme.fromSeed(seedColor: Palette.petrol).copyWith(
  primary: Palette.petrol,
  onPrimary: Colors.white,
  primaryContainer: const Color(0xFFD6E2F3),
  onPrimaryContainer: Palette.ink,
  secondaryContainer: const Color(0xFFE2E8F0),
  onSecondaryContainer: Palette.ink,
  error: const Color(0xFFB3372B),
  surface: Palette.mist,
  onSurface: Palette.ink,
  onSurfaceVariant: const Color(0xFF475569),
  outline: const Color(0xFF64748B),
  outlineVariant: const Color(0xFFD5DCE5),
  surfaceContainerLowest: Colors.white,
  surfaceContainerLow: const Color(0xFFFAFBFC),
  surfaceContainer: const Color(0xFFFFFFFF),
  surfaceContainerHigh: const Color(0xFFFFFFFF),
  surfaceContainerHighest: const Color(0xFFE2E8F0),
));

final darkTheme = _build(_dark(Palette.night, Palette.accent, const Color(0xFF0B1B33)));

final _worldThemes = <Color, ThemeData>{};

/// The theme of a full-screen page in a topic's colour. The same by day and night.
ThemeData worldTheme(Color world) =>
    _worldThemes[world] ??= _build(_dark(world, Palette.accent, Palette.ink), accentText: Palette.accentText);

ColorScheme _dark(Color surface, Color primary, Color onPrimary) {
  Color lift(double by) => Color.lerp(surface, Colors.white, by)!;
  return ColorScheme.fromSeed(seedColor: surface, brightness: Brightness.dark).copyWith(
    primary: primary,
    onPrimary: onPrimary,
    primaryContainer: lift(0.2),
    onPrimaryContainer: Colors.white,
    secondaryContainer: lift(0.16),
    onSecondaryContainer: Colors.white,
    error: Palette.errorText,
    onError: Palette.ink,
    surface: surface,
    onSurface: Colors.white,
    onSurfaceVariant: Color.lerp(surface, Colors.white, 0.86),
    outline: lift(0.5),
    outlineVariant: lift(0.22),
    surfaceContainerLowest: Color.lerp(surface, Colors.black, 0.25),
    surfaceContainerLow: lift(0.05),
    surfaceContainer: lift(0.05),
    surfaceContainerHigh: lift(0.09),
    surfaceContainerHighest: Color.lerp(surface, Colors.black, 0.3),
  );
}

ThemeData _build(ColorScheme scheme, {Color? accentText}) {
  final base = ThemeData(colorScheme: scheme, fontFamily: 'Atkinson');
  TextStyle? head(TextStyle? s, FontWeight weight, double height) =>
      s?.copyWith(fontFamily: 'Atkinson', fontWeight: weight, height: height, letterSpacing: 0);
  final t = base.textTheme;
  final text = t.copyWith(
    displayLarge: head(t.displayLarge, FontWeight.w600, 1.1),
    displayMedium: head(t.displayMedium, FontWeight.w600, 1.15),
    displaySmall: head(t.displaySmall, FontWeight.w600, 1.15),
    headlineMedium: head(t.headlineMedium, FontWeight.w600, 1.25),
    headlineSmall: head(t.headlineSmall, FontWeight.w600, 1.3),
    titleLarge: head(t.titleLarge, FontWeight.w600, 1.3),
    titleMedium: t.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w600, letterSpacing: 0),
    titleSmall: t.titleSmall?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0),
    bodyLarge: t.bodyLarge?.copyWith(fontSize: 17, height: 1.5, letterSpacing: 0),
    bodyMedium: t.bodyMedium?.copyWith(fontSize: 15, height: 1.4, letterSpacing: 0),
    bodySmall: t.bodySmall?.copyWith(fontSize: 13, letterSpacing: 0),
    labelLarge: t.labelLarge?.copyWith(fontSize: 15, fontWeight: FontWeight.w600, letterSpacing: 0),
    labelMedium: t.labelMedium?.copyWith(letterSpacing: 0),
    labelSmall: t.labelSmall?.copyWith(fontSize: 12, letterSpacing: 0),
  );
  final dark = scheme.brightness == Brightness.dark;
  final button = RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
  const buttonSize = Size(64, 48);
  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      scrolledUnderElevation: 0,
      titleTextStyle: text.titleLarge?.copyWith(fontSize: 20, color: scheme.onSurface),
      systemOverlayStyle: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: scheme.primaryContainer,
      height: 72,
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? scheme.onPrimaryContainer : scheme.onSurfaceVariant)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => text.labelSmall?.copyWith(
          color: s.contains(WidgetState.selected) ? scheme.onSurface : scheme.onSurfaceVariant)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
    cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10), side: BorderSide(color: scheme.outlineVariant))),
    filledButtonTheme:
        FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: buttonSize, shape: button)),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
            minimumSize: buttonSize,
            shape: button,
            foregroundColor: accentText,
            side: BorderSide(color: scheme.outline))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(minimumSize: buttonSize, shape: button, foregroundColor: accentText)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerLowest,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: scheme.outlineVariant)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: scheme.outlineVariant)),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: scheme.surfaceContainerLowest,
      selectedColor: scheme.primaryContainer,
      side: BorderSide(color: scheme.outlineVariant),
      labelStyle: text.labelLarge?.copyWith(fontSize: 14, color: scheme.onSurface),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
    listTileTheme: ListTileThemeData(
      iconColor: scheme.primary,
      selectedColor: accentText,
      titleTextStyle: text.titleMedium?.copyWith(color: scheme.onSurface),
      subtitleTextStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(shape: button, side: BorderSide(color: scheme.outline))),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

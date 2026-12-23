import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The app's colours. Calm water tones, with marigold for the one thing to do next.
abstract final class Palette {
  static const ink = Color(0xFF10252E);
  static const petrol = Color(0xFF0E4656);
  static const mist = Color(0xFFE9F1F2);
  static const night = Color(0xFF0B2530);
  static const marigold = Color(0xFFF6B93B);

  /// Error text on a topic's colour.
  static const errorText = Color(0xFFFFDAD3);

  /// Marigold for text on a topic's colour.
  static const accentText = Color(0xFFFFE0A3);

  /// Answers and ratings. All are light enough for [ink] text.
  static const again = Color(0xFFFFB3A6);
  static const hard = Color(0xFFFFD58A);
  static const good = Color(0xFFA9E5C0);
  static const easy = Color(0xFFA9DCF2);

  /// One per topic. All are dark enough for white text, also with water on top.
  static const worlds = [
    Color(0xFF12525F), // lagoon
    Color(0xFF5C3054), // plum
    Color(0xFF28523A), // moss
    Color(0xFF1D4B80), // ocean
    Color(0xFF7D3529), // brick
    Color(0xFF4A3B86), // dusk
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
  primaryContainer: const Color(0xFFC5E3E7),
  onPrimaryContainer: Palette.ink,
  secondaryContainer: const Color(0xFFD5E6E9),
  onSecondaryContainer: Palette.ink,
  error: const Color(0xFFB3372B),
  surface: Palette.mist,
  onSurface: Palette.ink,
  onSurfaceVariant: const Color(0xFF45606A),
  outline: const Color(0xFF6D8790),
  outlineVariant: const Color(0xFFC3D3D7),
  surfaceContainerLowest: Colors.white,
  surfaceContainerLow: const Color(0xFFF6FAFA),
  surfaceContainer: const Color(0xFFF6FAFA),
  surfaceContainerHigh: const Color(0xFFF6FAFA),
  surfaceContainerHighest: const Color(0xFFD9E6E8),
));

final darkTheme = _build(_dark(Palette.night, const Color(0xFF93D5DF), const Color(0xFF06303A)));

final _worldThemes = <Color, ThemeData>{};

/// The theme of a full-screen page in a topic's colour. The same by day and night.
ThemeData worldTheme(Color world) =>
    _worldThemes[world] ??= _build(_dark(world, Palette.marigold, Palette.ink), accentText: Palette.accentText);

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
      s?.copyWith(fontFamily: 'Gabarito', fontWeight: weight, height: height, letterSpacing: 0);
  final t = base.textTheme;
  final text = t.copyWith(
    displayLarge: head(t.displayLarge, FontWeight.w700, 1),
    displayMedium: head(t.displayMedium, FontWeight.w700, 1.05),
    displaySmall: head(t.displaySmall, FontWeight.w700, 1.1),
    headlineMedium: head(t.headlineMedium, FontWeight.w700, 1.2),
    headlineSmall: head(t.headlineSmall, FontWeight.w500, 1.25),
    titleLarge: head(t.titleLarge, FontWeight.w700, 1.25),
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
  final button = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  const buttonSize = Size(64, 48);
  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      scrolledUnderElevation: 0,
      titleTextStyle: text.titleLarge?.copyWith(fontSize: 24, color: scheme.onSurface),
      systemOverlayStyle: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: Palette.marigold,
      height: 72,
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? Palette.ink : scheme.onSurfaceVariant)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => text.labelSmall?.copyWith(
          color: s.contains(WidgetState.selected) ? scheme.onSurface : scheme.onSurfaceVariant)),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: Palette.marigold, foregroundColor: Palette.ink, elevation: 2),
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
          borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.outlineVariant)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: scheme.outlineVariant)),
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

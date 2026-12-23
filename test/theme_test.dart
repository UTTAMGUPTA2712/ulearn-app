import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ulearn_app/features/common/theme.dart';
import 'package:ulearn_app/features/common/tide.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return x > y ? (x + 0.05) / (y + 0.05) : (y + 0.05) / (x + 0.05);
}

void main() {
  test('text is readable on every topic colour, above and below the water', () {
    for (final world in Palette.worlds) {
      final theme = worldTheme(world);
      final scheme = theme.colorScheme;
      for (final back in [world, ImmersiveScaffold.waterOn(world)]) {
        for (final text in [scheme.onSurface, scheme.onSurfaceVariant, scheme.error, Palette.accentText]) {
          expect(_contrast(text, back), greaterThanOrEqualTo(4.5), reason: '$text on $back');
        }
      }
      expect(_contrast(scheme.onPrimaryContainer, scheme.primaryContainer), greaterThanOrEqualTo(4.5));
    }
  });

  test('text is readable on answers, and by day and night', () {
    for (final c in [Palette.again, Palette.hard, Palette.good, Palette.easy, Palette.marigold]) {
      expect(_contrast(Palette.ink, c), greaterThanOrEqualTo(4.5));
    }
    for (final s in [lightTheme.colorScheme, darkTheme.colorScheme]) {
      for (final text in [s.onSurface, s.onSurfaceVariant, s.primary, s.error]) {
        expect(_contrast(text, s.surface), greaterThanOrEqualTo(4.5), reason: '$text on ${s.surface}');
      }
    }
  });

  test('a topic keeps its colour', () {
    expect(Palette.world('Node.js'), Palette.world(' node.js '));
  });
}

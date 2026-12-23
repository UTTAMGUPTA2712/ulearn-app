import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

Duration _motion(BuildContext context, int ms) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : Duration(milliseconds: ms);

/// A full-screen page in a topic's colour, with water that rises with [level].
class ImmersiveScaffold extends StatelessWidget {
  const ImmersiveScaffold({
    super.key,
    required this.world,
    required this.level,
    required this.builder,
    this.title,
    this.actions,
  });

  final Color world;

  static Color waterOn(Color world) => Color.lerp(world, Colors.white, 0.13)!;

  /// Progress, 0 to 1.
  final double level;

  /// Gets a context with the page's own colours.
  final WidgetBuilder builder;
  final String? title;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => Theme(
        data: worldTheme(world),
        child: Builder(
          builder: (context) => ColoredBox(
            color: world,
            child: Stack(
              children: [
                Positioned.fill(child: Tide(level: level, color: waterOn(world))),
                Scaffold(
                  backgroundColor: Colors.transparent,
                  appBar: title == null
                      ? null
                      : AppBar(backgroundColor: Colors.transparent, title: Text(title!), actions: actions),
                  body: Builder(builder: builder),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Still water that moves only when its level changes.
class Tide extends StatelessWidget {
  const Tide({super.key, required this.level, required this.color});

  final double level;
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: level.clamp(0.0, 1.0)),
          duration: _motion(context, 900),
          curve: Curves.easeOutCubic,
          builder: (_, value, _) => RepaintBoundary(child: CustomPaint(painter: _TidePainter(value, color))),
        ),
      );
}

class _TidePainter extends CustomPainter {
  _TidePainter(this.level, this.color);

  final double level;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    // A little is always visible at the bottom, and a little room is left at the top.
    final y = size.height * (0.84 - 0.74 * level);
    for (final (offset, height, shift) in [(0.0, 9.0, 0.0), (16.0, 12.0, 2.1)]) {
      final path = Path()..moveTo(0, size.height);
      for (var x = 0.0; x <= size.width + 6; x += 6) {
        path.lineTo(x, y + offset + math.sin(x / size.width * math.pi * 2.2 + shift + level * 9) * height);
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.6));
    }
  }

  @override
  bool shouldRepaint(_TidePainter old) => old.level != level || old.color != color;
}

/// How much is still remembered over the coming days, as falling water.
class MemoryCurve extends StatelessWidget {
  const MemoryCurve({super.key, required this.values});

  /// Laid over the page's colour, also below the curve.
  static const water = Color(0x1FFFFFFF);

  /// Share remembered, 0 to 1, one per day from today.
  final List<double> values;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: _motion(context, 1100),
          curve: Curves.easeOutCubic,
          builder: (_, t, _) => CustomPaint(size: Size.infinite, painter: _CurvePainter(values, t)),
        ),
      );
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.values, this.progress);

  final List<double> values;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    Offset at(int i) => Offset(size.width * i / (values.length - 1), size.height * (1 - values[i] * progress));
    final line = Path()..moveTo(0, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      line.lineTo(at(i).dx, at(i).dy);
    }
    final water = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas
      ..drawPath(water, Paint()..color = MemoryCurve.water)
      ..drawPath(
          line,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..strokeJoin = StrokeJoin.round
            ..color = Palette.marigold);
  }

  @override
  bool shouldRepaint(_CurvePainter old) => old.progress != progress || old.values != values;
}

/// Slides its child in once, to show what a tap brought up.
class Reveal extends StatelessWidget {
  const Reveal({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: _motion(context, 280),
        curve: Curves.easeOutCubic,
        builder: (_, t, child) =>
            Opacity(opacity: t, child: Transform.translate(offset: Offset(0, 24 * (1 - t)), child: child)),
        child: child,
      );
}

/// One answer of a multiple-choice question.
class AnswerOption extends StatelessWidget {
  const AnswerOption({super.key, required this.text, required this.onPick, this.right, this.picked = false});

  final String text;
  final VoidCallback onPick;

  /// Whether this is the right answer, or null while the question is open.
  final bool? right;
  final bool picked;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = right == true
        ? Palette.good
        : right == false && picked
            ? Palette.again
            : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: FilledButton(
        onPressed: right == null ? onPick : null,
        style: FilledButton.styleFrom(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.all(16),
          minimumSize: const Size.fromHeight(56),
          backgroundColor: scheme.primaryContainer,
          foregroundColor: scheme.onPrimaryContainer,
          disabledBackgroundColor: fill ?? scheme.surfaceContainerHigh,
          disabledForegroundColor: fill == null ? scheme.onSurfaceVariant : Palette.ink,
        ),
        child: Row(
          children: [
            Expanded(child: Text(text)),
            if (fill != null) Icon(right! ? Icons.check : Icons.close, semanticLabel: right! ? 'Right' : 'Wrong'),
          ],
        ),
      ),
    );
  }
}

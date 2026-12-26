import 'package:flutter/material.dart';

import 'theme.dart';

/// The words the app uses about itself. Also in the README and docs/STORE_LISTING.md.
abstract final class Brand {
  static const name = 'LearnKnock';
  static const tagline = 'Short questions. Lasting knowledge.';
}

/// The logo: an L with a notification dot, because questions arrive as notifications.
/// Same shape as android/app/src/main/res/drawable/ic_launcher_foreground.xml.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 56, this.dot = Palette.accent});

  final double size;
  final Color dot;

  @override
  Widget build(BuildContext context) =>
      ExcludeSemantics(child: CustomPaint(size: Size.square(size), painter: _MarkPainter(dot)));
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.dot);

  final Color dot;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / 56)
      ..translate(-26, -26);
    final letter = Path()
      ..moveTo(40, 36)
      ..lineTo(40, 71)
      ..lineTo(66, 71);
    canvas
      ..drawCircle(const Offset(63, 42), 8, Paint()..color = dot)
      ..drawPath(
          letter,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 9
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = Colors.white);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.dot != dot;
}

/// Logo and name for an app bar.
class BrandTitle extends StatelessWidget {
  const BrandTitle({super.key});

  @override
  Widget build(BuildContext context) => const Row(children: [
        BrandMark(size: 32),
        SizedBox(width: 10),
        Flexible(child: Text(Brand.name, overflow: TextOverflow.ellipsis)),
      ]);
}

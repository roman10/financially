import 'package:flutter/widgets.dart';

/// The app's own signs, each drawn in a square of 16.
enum Glyph {
  tick,
  cross,
  gap,
  none,
  question,
  home,
  review,
  transactions,
  file,
  price,
  phone,
  people,
  accounts,
  plus,
  down,
  back,
  forward,
  report,
  rising,
  menu,
  sidebar,
  eye,
  eyeShut,
  lock,
  plug,
  calendar,
}

class GlyphIcon extends StatelessWidget {
  const GlyphIcon(
    this.glyph, {
    this.color,
    this.size = 16,
    this.stroke = 1.6,
    this.drawn = 1,
    super.key,
  });
  final Glyph glyph;

  /// Null is the colour of the text around it.
  final Color? color;
  final double size, stroke;

  /// How much of each of its lines is there, from 0 to 1, as if a pen drew them.
  final double drawn;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _GlyphPainter(
      glyph,
      color ?? DefaultTextStyle.of(context).style.color!,
      stroke,
      drawn,
    ),
  );
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.glyph, this.color, this.stroke, this.drawn);
  final Glyph glyph;
  final Color color;
  final double stroke, drawn;

  Path get _path {
    final whole = _paths[glyph]!;
    if (drawn >= 1) return whole;
    final part = Path();
    for (final line in whole.computeMetrics()) {
      part.addPath(line.extractPath(0, line.length * drawn), Offset.zero);
    }
    return part;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 16);
    canvas.drawPath(
      _path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      old.glyph != glyph || old.color != color || old.stroke != stroke || old.drawn != drawn;
}

final _paths = {
  Glyph.tick: _lines([(3.5, 8.4), (6.5, 11.4), (12.5, 4.6)]),
  Glyph.cross: Path()
    ..addPath(_lines([(4.5, 4.5), (11.5, 11.5)]), Offset.zero)
    ..addPath(_lines([(11.5, 4.5), (4.5, 11.5)]), Offset.zero),
  Glyph.gap: Path()
    ..addPath(_lines([(3, 11.5), (6.6, 8.3)]), Offset.zero)
    ..addPath(_lines([(13, 4.5), (9.4, 7.7)]), Offset.zero),
  Glyph.none: _lines([(5, 8), (11, 8)]),
  Glyph.question: Path()
    ..moveTo(6, 6)
    ..relativeArcToPoint(const Offset(2.6, 1.9), radius: const Radius.circular(2), largeArc: true)
    ..relativeCubicTo(-0.5, 0.2, -0.6, 0.5, -0.6, 1.1)
    ..moveTo(8, 11.8)
    ..relativeLineTo(0, 0.1),
  Glyph.home: _lines([
    (2.5, 7),
    (8, 2.6),
    (13.5, 7),
    (13.5, 13.2),
    (9.5, 13.2),
    (9.5, 9.6),
    (6.5, 9.6),
    (6.5, 13.2),
    (2.5, 13.2),
    (2.5, 7),
  ]),
  Glyph.review: Path()
    ..addPath(
      _lines([(2.5, 9.5), (5.5, 9.5), (6.5, 11.5), (9.5, 11.5), (10.5, 9.5), (13.5, 9.5)]),
      Offset.zero,
    )
    ..addPath(
      _lines([
        (2.5, 9.5),
        (4.1, 3.5),
        (11.9, 3.5),
        (13.5, 9.5),
        (13.5, 13.3),
        (2.5, 13.3),
        (2.5, 9.5),
      ]),
      Offset.zero,
    ),
  Glyph.transactions: Path()
    ..addPath(_lines([(3, 4.5), (13, 4.5)]), Offset.zero)
    ..addPath(_lines([(3, 8), (13, 8)]), Offset.zero)
    ..addPath(_lines([(3, 11.5), (9, 11.5)]), Offset.zero),
  Glyph.file: Path()
    ..addPath(_lines([(4, 2), (9, 2), (12, 5), (12, 14), (4, 14), (4, 2)]), Offset.zero)
    ..addPath(_lines([(9, 2), (9, 5), (12, 5)]), Offset.zero),
  // A tag with its hole.
  Glyph.price: Path()
    ..addPath(
      _lines([(2.5, 2.5), (8.2, 2.5), (13.8, 8.1), (8.1, 13.8), (2.5, 8.2), (2.5, 2.5)]),
      Offset.zero,
    )
    ..addOval(Rect.fromCircle(center: const Offset(5.6, 5.6), radius: 0.9)),
  Glyph.phone: Path()
    ..addRRect(RRect.fromLTRBR(4.5, 2, 11.5, 14, const Radius.circular(1.6)))
    ..addPath(_lines([(7.3, 11.8), (8.7, 11.8)]), Offset.zero),
  // A wallet with its clasp. Piles of coins would look like the bars of the reports.
  // Two people, the second one behind the first.
  Glyph.people: Path()
    ..addOval(Rect.fromCircle(center: const Offset(6, 5.2), radius: 2.3))
    ..moveTo(1.8, 13)
    ..cubicTo(1.8, 8.6, 10.2, 8.6, 10.2, 13)
    ..moveTo(10.2, 3.1)
    ..cubicTo(12.9, 3.1, 12.9, 7.3, 10.2, 7.3)
    ..moveTo(11.9, 9.6)
    ..cubicTo(13.4, 10.1, 14.2, 11.3, 14.2, 13),
  Glyph.accounts: Path()
    ..addRRect(RRect.fromLTRBR(2.2, 5, 13.8, 13.4, const Radius.circular(1.8)))
    ..addPath(_lines([(3.4, 5), (11.2, 2.5), (11.2, 5)]), Offset.zero)
    ..addPath(_lines([(13.8, 7.8), (10.6, 7.8), (10.6, 10.6), (13.8, 10.6)]), Offset.zero),
  Glyph.plus: Path()
    ..addPath(_lines([(8, 3), (8, 13)]), Offset.zero)
    ..addPath(_lines([(3, 8), (13, 8)]), Offset.zero),
  Glyph.down: _lines([(4.5, 6.5), (8, 10), (11.5, 6.5)]),
  Glyph.back: _lines([(9.8, 3.5), (5.4, 8), (9.8, 12.5)]),
  Glyph.forward: _lines([(6.2, 3.5), (10.6, 8), (6.2, 12.5)]),
  // Three bars of a chart. A line would look like [Glyph.rising].
  Glyph.report: Path()
    ..addPath(_lines([(3.5, 13), (3.5, 9)]), Offset.zero)
    ..addPath(_lines([(8, 13), (8, 3.5)]), Offset.zero)
    ..addPath(_lines([(12.5, 13), (12.5, 6.5)]), Offset.zero),
  // A line that goes up, with its arrow.
  Glyph.rising: Path()
    ..addPath(_lines([(2.5, 11.8), (6.3, 7.6), (9, 9.8), (13.5, 4.4)]), Offset.zero)
    ..addPath(_lines([(10.2, 4.2), (13.6, 4.2), (13.6, 7.6)]), Offset.zero),
  // Three lines of one length. Those of [Glyph.transactions] end like text.
  Glyph.menu: Path()
    ..addPath(_lines([(2.5, 4), (13.5, 4)]), Offset.zero)
    ..addPath(_lines([(2.5, 8), (13.5, 8)]), Offset.zero)
    ..addPath(_lines([(2.5, 12), (13.5, 12)]), Offset.zero),
  // A window with something at its left.
  Glyph.sidebar: Path()
    ..addRRect(RRect.fromLTRBR(2, 3.2, 14, 12.8, const Radius.circular(1.8)))
    ..addPath(_lines([(6.3, 3.2), (6.3, 12.8)]), Offset.zero),
  Glyph.eye: Path()
    ..addPath(_eye, Offset.zero)
    ..addOval(Rect.fromCircle(center: const Offset(8, 8), radius: 2)),
  // The same with a line through it.
  Glyph.eyeShut: Path()
    ..addPath(_eye, Offset.zero)
    ..addPath(_lines([(3, 13), (13, 3)]), Offset.zero),
  Glyph.lock: Path()
    ..addRRect(RRect.fromLTRBR(3.2, 7, 12.8, 13.8, const Radius.circular(1.6)))
    ..moveTo(5.2, 7)
    ..lineTo(5.2, 5)
    ..arcToPoint(const Offset(10.8, 5), radius: const Radius.circular(2.8))
    ..lineTo(10.8, 7),
  // A plug with its cord, for what is connected to the app.
  Glyph.plug: Path()
    ..addPath(_lines([(5.8, 2), (5.8, 5.4)]), Offset.zero)
    ..addPath(_lines([(10.2, 2), (10.2, 5.4)]), Offset.zero)
    ..moveTo(3.4, 5.4)
    ..lineTo(12.6, 5.4)
    ..lineTo(12.6, 7)
    ..arcToPoint(const Offset(3.4, 7), radius: const Radius.circular(4.6))
    ..close()
    ..addPath(_lines([(8, 11.6), (8, 14)]), Offset.zero),
  // A page of a calendar with a tick on it.
  Glyph.calendar: Path()
    ..addRRect(RRect.fromLTRBR(2.4, 3.4, 13.6, 13.8, const Radius.circular(1.6)))
    ..addPath(_lines([(5.4, 2), (5.4, 4.8)]), Offset.zero)
    ..addPath(_lines([(10.6, 2), (10.6, 4.8)]), Offset.zero)
    ..addPath(_lines([(5.6, 9.2), (7.3, 10.9), (10.5, 7.3)]), Offset.zero),
};

final _eye = Path()
  ..moveTo(1.8, 8)
  ..quadraticBezierTo(8, 0.8, 14.2, 8)
  ..quadraticBezierTo(8, 15.2, 1.8, 8);

Path _lines(List<(double, double)> points) {
  final path = Path()..moveTo(points.first.$1, points.first.$2);
  for (final (x, y) in points.skip(1)) {
    path.lineTo(x, y);
  }
  return path;
}

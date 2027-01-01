import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// A cell for each month of an account, with the newest at the right.
class Ribbon extends StatelessWidget {
  const Ribbon(this.months, {super.key});
  final List<(Month, Known)> months;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 3,
    children: [
      for (final (_, known) in months)
        Expanded(
          child: SizedBox(height: 7, child: CustomPaint(painter: _Cell(known, context.tones))),
        ),
    ],
  );
}

/// The same with the first and the last month below it, where nothing else says which they are.
class LabelledRibbon extends StatelessWidget {
  const LabelledRibbon(this.months, {super.key});
  final List<(Month, Known)> months;

  @override
  Widget build(BuildContext context) {
    if (months.isEmpty) return const SizedBox.shrink();
    final style = Type.small.copyWith(color: context.tones.ink3);
    String said(Month month) => '${month.short} ${month.year}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 3,
      children: [
        Ribbon(months),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          // Below each other in large text.
          spacing: 12,
          children: [
            Text(said(months.first.$1), style: style),
            Text(said(months.last.$1), style: style),
          ],
        ),
      ],
    );
  }
}

class _Cell extends CustomPainter {
  const _Cell(this.known, this.tones);
  final Known known;
  final Tones tones;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(2));
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = tones.line2;
    switch (known) {
      case Known.nothing:
        break;
      case Known.addsUp:
        canvas.drawRRect(cell, Paint()..color = tones.quiet);
      case Known.gap:
        canvas.drawRRect(cell, Paint()..color = tones.gap);
      case Known.noBalance:
        canvas.drawRRect(cell.deflate(0.5), edge);
      case Known.noFile:
        DashedEdge(tones.ink3, stroke: 1, radius: 2).paint(canvas, size);
    }
  }

  @override
  bool shouldRepaint(_Cell old) => old.known != known || old.tones != tones;
}

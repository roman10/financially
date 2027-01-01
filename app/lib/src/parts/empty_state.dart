import 'package:material_ui/material_ui.dart';

import '../theme/tones.dart';
import '../theme/type.dart';

/// What a screen shows in the middle when it has nothing to show, or something went wrong. It says
/// what the person can do about it.
class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.title,
    this.text,
    this.action,
    this.note,
    this.picture,
    this.isPlaceToDrop = false,
    super.key,
  });
  final String title;
  final String? text;

  /// Usually a button.
  final Widget? action;

  /// Below the button, in smaller words.
  final String? note;

  /// Above the title. It only decorates.
  final Widget? picture;

  /// Draws the dashed edge around it that asks for files.
  final bool isPlaceToDrop;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    final content = Center(
      child: SingleChildScrollView(
        // The dock of the phone is over the bottom.
        padding:
            const EdgeInsets.all(24) +
            EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (picture case final picture?)
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: ExcludeSemantics(child: picture),
              ),
            Semantics(
              header: true,
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: isPlaceToDrop ? Type.large : Type.question,
              ),
            ),
            if (text case final text?)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Text(
                    text,
                    textAlign: TextAlign.center,
                    style: type(isPlaceToDrop ? 15 : 14, color: tones.ink2),
                  ),
                ),
              ),
            if (action case final action?)
              Padding(padding: const EdgeInsets.only(top: 22), child: action),
            if (note case final note?)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  note,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: tones.ink2),
                ),
              ),
          ],
        ),
      ),
    );
    if (!isPlaceToDrop) return content;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: CustomPaint(painter: DashedEdge(tones.line2), child: content),
    );
  }
}

/// A dashed edge with round corners, around where files can be dropped.
class DashedEdge extends CustomPainter {
  const DashedEdge(this.color, {this.stroke = 2, this.radius = 12});
  final Color color;
  final double stroke, radius;

  @override
  void paint(Canvas canvas, Size size) {
    final edge = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(stroke / 2),
          Radius.circular(radius - stroke / 2),
        ),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    for (final line in edge.computeMetrics()) {
      // A whole number of dashes, so that the last one meets the first.
      final count = (line.length / (stroke * 3)).round(), step = line.length / count;
      for (var i = 0; i < count; i++) {
        canvas.drawPath(line.extractPath(i * step, i * step + stroke * 2), paint);
      }
    }
  }

  @override
  bool shouldRepaint(DashedEdge old) =>
      old.color != color || old.stroke != stroke || old.radius != radius;
}

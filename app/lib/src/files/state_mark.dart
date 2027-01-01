import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// The round sign beside a file: whether its rows add up.
class StateMark extends StatelessWidget {
  const StateMark(this.state, {this.size = 20, super.key});

  /// Null for a file that nothing was read from.
  final FileState? state;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    final (glyph, color, back) = switch (state) {
      FileState.proven => (Glyph.tick, tones.onInk, tones.proof),
      FileState.missing || FileState.unread => (Glyph.gap, tones.onInk, tones.gap),
      FileState.unproven => (Glyph.none, tones.ink3, null),
      null => (Glyph.question, tones.ink3, null),
    };
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: state == null ? DashedEdge(tones.line2, stroke: 1.5, radius: size / 2) : null,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: back,
            border: state == FileState.unproven ? Border.all(color: tones.line2, width: 1.5) : null,
          ),
          child: Center(
            child: GlyphIcon(glyph, color: color, size: size * 0.6, stroke: 2.2),
          ),
        ),
      ),
    );
  }
}

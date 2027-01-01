import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../reports/report_head.dart' show MissingMark;
import '../screen.dart';

/// How much one thing of several is, such as what a category cost: its name, the amount, a quiet line
/// about it, and a thin bar at the lower edge that compares it with the others.
class AmountRow extends StatelessWidget {
  const AmountRow({
    required this.name,
    required this.amount,
    required this.part,
    required this.color,
    required this.label,
    required this.onPressed,
    this.about = '',
    this.isUnsorted = false,
    this.isStrong = false,
    super.key,
  });
  final String name, amount;

  /// How long the bar is, from 0 to 1.
  final double part;
  final Color color;

  /// Below the name. Empty if there is nothing to say.
  final String about;

  /// Whether nobody has said yet what it is. Then the bar is only a dashed edge.
  final bool isUnsorted;

  /// Whether the amount stands out.
  final bool isStrong;

  /// For VoiceOver.
  final String label;
  final VoidCallback onPressed;

  /// [amount] beside the largest of all, for [part].
  static double partOf(Decimal amount, Iterable<Decimal> all) {
    final most = all.fold(Decimal.zero, (most, one) => one > most ? one : most);
    return most.isZero ? 0 : double.parse('${amount / most}').clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    final title = Row(
      spacing: 7,
      children: [
        if (isUnsorted) const MissingMark(),
        Expanded(
          child: Text(name, style: Type.name.copyWith(color: isUnsorted ? tones.ink2 : null)),
        ),
      ],
    );
    final number = Text(amount, style: isStrong ? Type.strong : null);
    return Pressable(
      onPressed: onPressed,
      isLink: true,
      label: label,
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 9),
            // With large text, there is no room for both beside each other.
            if (hasLargeText(context)) ...[
              Row(
                spacing: 12,
                children: [
                  Expanded(child: title),
                  PressSign.ofRow(context, state),
                ],
              ),
              number,
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Expanded(child: title),
                  number,
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: PressSign.ofRow(context, state),
                  ),
                ],
              ),
            if (about.isNotEmpty) Text(about, style: Type.small.copyWith(color: tones.ink2)),
            const SizedBox(height: 7),
            _Edge(part, color: color, isDashed: isUnsorted),
          ],
        ),
      ),
    );
  }
}

/// The line below a row, with the bar on it.
class _Edge extends StatelessWidget {
  const _Edge(this.part, {required this.color, required this.isDashed});
  final double part;
  final Color color;
  final bool isDashed;

  static const _height = 4.0, _dashedHeight = 6.0;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return SizedBox(
      height: _dashedHeight,
      child: LayoutBuilder(
        builder: (context, space) {
          // Something is always more than nothing, and a dashed edge needs room for its dashes.
          final width = part == 0 ? 0.0 : max(part * space.maxWidth, isDashed ? 12.0 : 2.0);
          return Stack(
            alignment: Alignment.bottomLeft,
            children: [
              const Rule(),
              if (isDashed)
                ColoredBox(
                  color: tones.paper,
                  child: CustomPaint(
                    size: Size(width, _dashedHeight),
                    painter: DashedEdge(tones.ink3, stroke: 1, radius: 2.5),
                  ),
                )
              else
                DecoratedBox(
                  decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
                  child: SizedBox(width: width, height: _height),
                ),
            ],
          );
        },
      ),
    );
  }
}

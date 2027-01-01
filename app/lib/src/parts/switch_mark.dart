import 'package:material_ui/material_ui.dart';

import '../theme/theme.dart';
import '../theme/tones.dart';
import 'glyph.dart';

/// Whether something is on, at the end of its words. It only shows that: what is pressed is around it.
class SwitchMark extends StatelessWidget {
  const SwitchMark({required this.isOn, super.key});
  final bool isOn;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return AnimatedContainer(
      duration: motion(context, 140),
      width: 32,
      height: 19,
      padding: const EdgeInsets.all(2),
      alignment: isOn ? Alignment.centerRight : Alignment.centerLeft,
      decoration: ShapeDecoration(
        color: isOn ? tones.lead : tones.line2,
        shape: const StadiumBorder(),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(color: tones.paper, shape: BoxShape.circle),
        child: const SizedBox.square(dimension: 15),
      ),
    );
  }
}

/// The same for one of several things that can be chosen beside each other.
class TickMark extends StatelessWidget {
  const TickMark({required this.isOn, super.key});
  final bool isOn;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isOn ? tones.lead : null,
        border: Border.all(color: isOn ? tones.lead : tones.line2),
        borderRadius: BorderRadius.circular(5),
      ),
      child: isOn ? GlyphIcon(Glyph.tick, size: 13, stroke: 2, color: tones.onLead) : null,
    );
  }
}

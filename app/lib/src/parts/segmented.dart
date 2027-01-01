import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../theme/sizes.dart';
import '../theme/theme.dart';
import '../theme/tones.dart';
import '../theme/type.dart';
import 'pressable.dart';

/// A few ways to see the same thing, of which one is chosen.
class Segmented<T> extends StatelessWidget {
  const Segmented({
    required this.options,
    required this.selected,
    required this.onChanged,
    this.said = const {},
    this.isLow = false,
    super.key,
  });

  /// With the word for each.
  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onChanged;

  /// What VoiceOver says instead of a word that is too short to be clear.
  final Map<T, String> said;

  /// Whether it is lower on a phone. A finger still has all of its height.
  final bool isLow;

  static final _style = type(13, weight: 540);

  /// How wide it is with these [words], for those who want to know whether it fits.
  static double widthOf(BuildContext context, Iterable<String> words) {
    var width = _edge * 2;
    for (final word in words) {
      final text = TextPainter(
        text: TextSpan(text: word, style: DefaultTextStyle.of(context).style.merge(_style)),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      width += max(text.width.ceilToDouble() + _side * 2, _least) + _gap;
      text.dispose();
    }
    return width;
  }

  static const _side = 12.0, _gap = 2.0, _edge = 3.0;

  /// How wide each is at least, so that a finger finds a short word too.
  static const _least = 44.0;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, isLow = this.isLow && isPhone(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: tones.ground, borderRadius: BorderRadius.circular(9)),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: _edge, vertical: isLow ? 0 : _edge),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: _gap,
          children: [
            for (final MapEntry(key: option, value: word) in options.entries)
              Pressable(
                onPressed: () => onChanged(option),
                isSelected: option == selected,
                label: said[option] ?? word,
                radius: Sizes.rowRadius,
                builder: (context, state) => Padding(
                  padding: EdgeInsets.symmetric(vertical: isLow ? _edge : 0),
                  child: DecoratedBox(
                    decoration: option != selected
                        ? const BoxDecoration()
                        : BoxDecoration(
                            color: tones.paper,
                            borderRadius: BorderRadius.circular(Sizes.rowRadius),
                            boxShadow: [BoxShadow(color: tones.line, spreadRadius: 1)],
                          ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: _side,
                        // High enough for a finger.
                        vertical: isLow
                            ? 9
                            : isPhone(context)
                            ? 13
                            : 6,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: _least - _side * 2),
                        child: Text(
                          word,
                          textAlign: TextAlign.center,
                          style: _style.copyWith(
                            color: option == selected || state.isHovered ? tones.ink : tones.ink2,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

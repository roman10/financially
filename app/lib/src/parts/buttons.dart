import 'package:material_ui/material_ui.dart';

import '../theme/sizes.dart';
import '../theme/theme.dart';
import '../theme/tones.dart';
import '../theme/type.dart';
import 'empty_state.dart';
import 'glyph.dart';
import 'pressable.dart';

/// A button. There is at most one on a screen that isn't [isQuiet], for what the person most likely
/// wants to do.
class Button extends StatelessWidget {
  const Button(
    this.label, {
    required this.onPressed,
    this.isQuiet = false,
    this.says,
    this.hint,
    this.glyph,
    this.focusNode,
    this.autofocus = false,
    super.key,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool isQuiet;

  /// For VoiceOver, if [label] alone doesn't say what it does.
  final String? says;

  /// The key that does the same, such as “return”. Phones don't show it.
  final String? hint;
  final Glyph? glyph;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, ink = isQuiet ? tones.ink : tones.onLead;
    return Pressable(
      onPressed: onPressed,
      focusNode: focusNode,
      autofocus: autofocus,
      label: says ?? label,
      radius: Sizes.buttonRadius,
      builder: (context, state) => Opacity(
        opacity: !state.isEnabled
            ? 0.38
            : state.isHovered && !isQuiet
            ? 0.88
            : 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: !isQuiet
                ? tones.lead
                : state.isHovered
                ? tones.sunk
                : null,
            border: isQuiet ? Border.all(color: tones.line2) : null,
            borderRadius: BorderRadius.circular(Sizes.buttonRadius),
          ),
          child: Padding(
            padding: isPhone(context)
                ? const EdgeInsets.symmetric(horizontal: 18, vertical: 12)
                : const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 8,
              children: [
                if (glyph case final glyph?) GlyphIcon(glyph, color: ink),
                Flexible(
                  child: Text(
                    label,
                    maxLines: isPhone(context) ? 3 : 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Type.label.copyWith(color: ink),
                  ),
                ),
                if (hint case final hint? when !isPhone(context)) KeyHint(hint, color: ink),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A key on the keyboard, such as “return”.
class KeyHint extends StatelessWidget {
  const KeyHint(this.name, {this.color, super.key});
  final String name;

  /// Of the text behind it. Null is the usual ink.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ink = color ?? context.tones.ink;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: ink.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        child: Text(name, style: type(11, weight: 600, color: ink)),
      ),
    );
  }
}

/// Says what a press does: [Glyph.forward] opens another screen, and [Glyph.down] shows more right
/// here. It grows with the text beside it.
class PressSign extends StatelessWidget {
  const PressSign(this.glyph, {this.color, this.isTurned = false, super.key});

  /// At the end of a row of a list, or beside a number. It is grey until the pointer is there, because
  /// there are many below each other.
  PressSign.ofRow(
    BuildContext context,
    PressState state, {
    this.glyph = Glyph.forward,
    this.isTurned = false,
    super.key,
  }) : color = state.isHovered ? context.tones.lead : context.tones.wentOut;
  final Glyph glyph;

  /// Null is the colour of what to press.
  final Color? color;

  /// Whether what it shows is there, and a press hides it.
  final bool isTurned;

  static double widthOf(BuildContext context) => MediaQuery.textScalerOf(context).scale(11);

  @override
  Widget build(BuildContext context) => AnimatedRotation(
    turns: isTurned ? 0.5 : 0,
    duration: motion(context, 160),
    child: GlyphIcon(glyph, size: widthOf(context), stroke: 2, color: color ?? context.tones.lead),
  );
}

/// Words that open or do something, in the colour of what to press.
class TextLink extends StatelessWidget {
  const TextLink(
    this.text, {
    required this.onPressed,
    this.sign,
    this.said,
    this.style,
    this.label,
    this.isAlone = false,
    this.align = TextAlign.start,
    super.key,
  }) : _isFact = false;

  /// A whole sentence that leads to what it is about. It would be too much in the colour of what to
  /// press, so only its sign is.
  const TextLink.fact(
    this.text, {
    required this.onPressed,
    this.style,
    this.label,
    this.isAlone = false,
    super.key,
  }) : _isFact = true,
       sign = Glyph.forward,
       said = null,
       align = TextAlign.start;
  final String text;
  final VoidCallback? onPressed;

  /// What a press does, if that isn't what [text] says by itself, such as “Undo”.
  final Glyph? sign;

  /// What is said before [text]. It can be pressed too, but doesn't look like it.
  final String? said;

  /// Its size. It has a colour only where that of what to press can't be, such as on [Tones.ink], and
  /// is underlined then. A [TextLink.fact] takes all of it.
  final TextStyle? style;

  /// For VoiceOver, if [text] alone doesn't say what it opens.
  final String? label;

  /// Whether it stands by itself and isn't part of a text, so that a finger has all the room it
  /// needs.
  final bool isAlone;

  /// Where a short word is in that room.
  final TextAlign align;
  final bool _isFact;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onPressed,
    isLink: true,
    label: label ?? (said == null ? text : '$said $text'),
    builder: (context, state) => Padding(
      padding: EdgeInsets.symmetric(
        vertical: !isPhone(context)
            ? 0
            : isAlone
            ? 13
            : 8,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: isAlone && isPhone(context) ? 44 : 0),
        child: _words(context, state),
      ),
    ),
  );

  Widget _words(BuildContext context, PressState state) {
    final tones = context.tones, own = style?.color;
    final link =
        type(
          style?.fontSize ?? 13,
          weight: 580,
          color: state.isEnabled ? own ?? tones.lead : tones.ink3,
        ).copyWith(
          decoration: state.isHovered || (own != null && state.isEnabled)
              ? TextDecoration.underline
              : null,
        );
    if (!_isFact && said == null) {
      final words = Text(text, textAlign: align, style: link);
      return sign == null
          ? words
          : Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Flexible(child: words),
                PressSign(sign!),
              ],
            );
    }
    return Text.rich(
      TextSpan(
        style: TextStyle(color: tones.ink2).merge(style),
        children: [
          if (said case final said?) TextSpan(text: '$said '),
          TextSpan(
            text: text,
            style: !_isFact
                ? link
                : TextStyle(decoration: state.isHovered ? TextDecoration.underline : null),
          ),
          if (sign case final sign?) ...[
            // So that the sign is never alone on a line.
            const TextSpan(text: '\u2060'),
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                // The text around it scales it already.
                child: MediaQuery.withNoTextScaling(child: PressSign(sign)),
              ),
            ),
          ],
        ],
      ),
      textAlign: align,
    );
  }
}

/// Something that stands by itself with more behind it: a fact, others like it, or a value that can be
/// changed here ([hasEdge]). Only for a few on a screen, or they are all that is seen.
class LinkChip extends StatelessWidget {
  const LinkChip(
    this.text, {
    required this.onPressed,
    this.sign = Glyph.forward,
    this.isTurned = false,
    this.hasEdge = false,
    this.isWide = false,
    this.label,
    super.key,
  });
  final String text;
  final VoidCallback? onPressed;

  /// As in a [PressSign]. [Glyph.back] is before the text.
  final Glyph sign;
  final bool isTurned, hasEdge;

  /// Whether it takes all of the width.
  final bool isWide;

  /// For VoiceOver, if [text] alone doesn't say what it opens.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, onPhone = isPhone(context);
    final mark = PressSign(sign, isTurned: isTurned);
    return Pressable(
      onPressed: onPressed,
      isLink: sign != Glyph.down,
      label: label ?? text,
      radius: Sizes.buttonRadius,
      // On a phone, a finger has more room than what is seen.
      builder: (context, state) => Padding(
        padding: EdgeInsets.symmetric(vertical: onPhone ? 4 : 0),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: state.isHovered
                ? tones.chosen
                : hasEdge
                ? null
                : tones.sunk,
            border: Border.all(color: hasEdge ? tones.line2 : tones.line),
            borderRadius: BorderRadius.circular(Sizes.buttonRadius),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 11, vertical: onPhone ? 9 : 5),
            child: Row(
              mainAxisSize: isWide ? MainAxisSize.max : MainAxisSize.min,
              spacing: 6,
              children: [
                if (sign == Glyph.back) mark,
                Flexible(
                  fit: isWide ? FlexFit.tight : FlexFit.loose,
                  child: Text(text, style: Type.name),
                ),
                if (sign != Glyph.back) mark,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One of several short answers beside each other, such as a category.
class Choice extends StatelessWidget {
  const Choice(
    this.label, {
    required this.isSelected,
    required this.onPressed,
    this.isProposed = false,
    super.key,
  });
  final String label;
  final bool isSelected;

  /// Whether the app proposes it. Its edge is dashed, because nobody has said it yet.
  final bool isProposed;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Pressable(
      onPressed: onPressed,
      isSelected: isSelected,
      label: isProposed ? '$label, proposed' : label,
      radius: Sizes.buttonRadius,
      builder: (context, state) => CustomPaint(
        foregroundPainter: isProposed
            ? DashedEdge(tones.lead, stroke: 1.5, radius: Sizes.buttonRadius)
            : null,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: isSelected
                ? tones.lead
                : state.isHovered
                ? tones.ground
                : null,
            border: isProposed ? null : Border.all(color: isSelected ? tones.lead : tones.line2),
            borderRadius: BorderRadius.circular(Sizes.buttonRadius),
          ),
          child: Padding(
            padding: isPhone(context)
                ? const EdgeInsets.symmetric(horizontal: 13, vertical: 12)
                : const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Text(
              label,
              style: Type.name.copyWith(
                color: isSelected
                    ? tones.onLead
                    : isProposed
                    ? tones.lead
                    : tones.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

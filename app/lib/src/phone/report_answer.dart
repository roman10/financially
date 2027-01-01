import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'text_room.dart';

/// What a report says: the number large, and the rest beside it if that fits on one line.
///
/// It always has the room that the longest answer about any of its months takes. The chart is below,
/// and mustn't move under a finger that goes from one month to the next.
class PhoneAnswer extends StatelessWidget {
  const PhoneAnswer(this.said, {required this.others, required this.months, super.key});
  final Said said;

  /// What can take its place.
  final Iterable<Said> others;

  /// Those that a title can name. A long name is shortened if the title takes one line then.
  final List<Month> months;

  static final _title = type(20, weight: 640, spacing: -0.01, height: 1.25);
  static const _beside = 8.0, _below = 3.0;

  /// The one sentence as it goes on after the number. Null if there are more.
  static String? _onOneLine(String text) {
    if (!text.endsWith('.') || text.contains('. ')) return null;
    final sentence = text.substring(0, text.length - 1);
    // But not the letters of a currency.
    return sentence.startsWith(RegExp('[A-Z][a-z ]'))
        ? '${sentence[0].toLowerCase()}${sentence.substring(1)}'
        : sentence;
  }

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: context.tones.ink2);
    return LayoutBuilder(
      builder: (context, space) {
        final width = space.maxWidth;
        double widthOf(String text, TextStyle style) => sizeOfText(context, text, style).width;
        double heightOf(String text, TextStyle style) =>
            sizeOfText(context, text, style, maxWidth: width).height;
        Said fitted(Said said) {
          if (widthOf(said.title, _title) <= width) return said;
          final short = months.fold(
            said.title,
            (title, month) => title.replaceFirst(month.name, month.short),
          );
          return widthOf(short, _title) <= width ? (title: short, text: said.text) : said;
        }

        String? besideIn(Said said) {
          final text = _onOneLine(said.text);
          return text != null &&
                  widthOf(said.title, _title) + _beside + widthOf(text, muted) <= width
              ? text
              : null;
        }

        double heightOfAll(Said said) =>
            heightOf(said.title, _title) +
            (said.text.isEmpty || besideIn(said) != null ? 0 : _below + heightOf(said.text, muted));
        final said = fitted(this.said), beside = besideIn(said);
        final title = Semantics(header: true, child: Text(said.title, style: _title));
        return ConstrainedBox(
          constraints: BoxConstraints(minHeight: others.map(fitted).map(heightOfAll).fold(0, max)),
          child: Semantics(
            container: true,
            liveRegion: true,
            child: beside != null
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    spacing: _beside,
                    children: [
                      title,
                      Flexible(child: Text(beside, style: muted)),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: _below,
                    children: [
                      title,
                      if (said.text.isNotEmpty) Text(said.text, style: muted),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

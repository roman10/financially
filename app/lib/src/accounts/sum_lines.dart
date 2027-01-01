import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// Amounts below each other, and what they come to.
class SumLines extends StatelessWidget {
  const SumLines(this.lines, {this.results, super.key});
  final List<ThingLine> lines;

  /// Which of the [lines] are what those above come to. Null is only the last one.
  final Set<int>? results;

  /// With large text, there is no room for both beside each other.
  static Widget _line(BuildContext context, Widget name, Widget amount) => hasLargeText(context)
      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, amount])
      : Row(
          spacing: 12,
          children: [
            Expanded(
              child: Align(alignment: Alignment.centerLeft, child: name),
            ),
            amount,
          ],
        );

  @override
  Widget build(BuildContext context) {
    final results = this.results ?? {lines.length - 1};
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, (:name, :amount, :opens)) in lines.indexed) ...[
            if (i > 0 && results.contains(i)) const Rule(),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: MergeSemantics(
                child: _line(
                  context,
                  opens == null
                      ? Text(name, style: results.contains(i) ? Type.strong : null)
                      : TextLink(
                          name,
                          sign: Glyph.forward,
                          onPressed: () => App.of(context).places.open(opens),
                        ),
                  Text(
                    amount?.text ?? 'not known',
                    style: results.contains(i) ? Type.strong : null,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

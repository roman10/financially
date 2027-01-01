import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'question_page.dart';

/// Which row is about the same money? With the row in question above, and those it can be below.
class AskedWhichView extends StatelessWidget {
  const AskedWhichView(
    this.asked, {
    required this.scroll,
    required this.chosen,
    required this.onAnswered,
    super.key,
  });
  final AskedWhich asked;
  final ScrollController scroll;

  /// The answer that return accepts, as one of `asked.answers`.
  final int chosen;
  final ValueChanged<int> onAnswered;

  @override
  Widget build(BuildContext context) => AmountsHere.write(context, () => _content(context));

  Widget _content(BuildContext context) {
    final AskedWhich(:about, :candidates, :answers, :isTransfer) = asked;
    return QuestionPage(
      scroll: scroll,
      hasAmounts: true,
      question: asked.question,
      explanation: asked.explanation,
      children: [
        const SizedBox(height: 26),
        SidesView([
          SeenCard(about, isSide: isTransfer),
          // One goes beside it, and several are below it.
          if (candidates.length > 1) null,
          for (final (i, other) in candidates.indexed)
            SeenCard(other, near: about.day, isMarked: i == chosen, isSide: isTransfer),
        ]),
        const SizedBox(height: 26),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final (i, answer) in answers.indexed)
              Button(
                answer,
                isQuiet: i != chosen,
                hint: i == chosen
                    ? 'return'
                    : i == candidates.length
                    ? 'N'
                    : null,
                onPressed: () => onAnswered(i),
              ),
          ],
        ),
      ],
    );
  }
}

/// Two beside each other, or all below each other if there is too little room. Null leaves a place
/// empty.
class SidesView extends StatelessWidget {
  const SidesView(this.cards, {super.key});
  final List<Widget?> cards;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 20.0;
      if (constraints.maxWidth < 560) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [...cards.nonNulls],
        );
      }
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Column(
          spacing: gap,
          children: [
            for (var i = 0; i < cards.length; i += 2)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: gap,
                children: [
                  Expanded(child: cards[i] ?? const SizedBox.shrink()),
                  Expanded(child: cards.elementAtOrNull(i + 1) ?? const SizedBox.shrink()),
                ],
              ),
          ],
        ),
      );
    },
  );
}

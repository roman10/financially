import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'asked_which_view.dart';
import 'question_page.dart';

/// What was matched without asking, with a way to take it apart.
class MatchedView extends StatelessWidget {
  const MatchedView(this.pair, {required this.scroll, required this.onSeparated, super.key});
  final MatchedPair pair;
  final ScrollController scroll;
  final VoidCallback onSeparated;

  @override
  Widget build(BuildContext context) => AmountsHere.write(context, () => _content(context));

  Widget _content(BuildContext context) => QuestionPage(
    scroll: scroll,
    hasAmounts: true,
    question: pair.question,
    explanation: pair.explanation,
    children: [
      const SizedBox(height: 26),
      SidesView([
        for (final row in [pair.first, pair.other])
          SeenCard(
            row,
            near: row == pair.first ? null : pair.first.day,
            isMarked: !pair.isProven,
            isSide: pair.isTransfer,
          ),
      ]),
      const SizedBox(height: 26),
      Button('Separate them', isQuiet: true, hint: 'N', onPressed: onSeparated),
      const SizedBox(height: 12),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 490),
        child: Text(pair.toDo, style: TextStyle(color: context.tones.ink2)),
      ),
    ],
  );
}

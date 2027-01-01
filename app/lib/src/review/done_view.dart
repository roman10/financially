import 'package:material_ui/material_ui.dart';

import '../screen.dart';

/// When nothing is left to ask in a month.
class DoneView extends StatelessWidget {
  const DoneView(this.review, {required this.matched, this.onNext, this.onSee, super.key});
  final Review review;

  /// How many pairs were matched without asking.
  final int matched;

  /// Null if the button for the next month is elsewhere.
  final VoidCallback? onNext;

  /// Shows what was matched, and the other months. Null if they are on the screen already.
  final VoidCallback? onSee;

  static String titleOf(Review review) => review.next == null
      ? 'Nothing left to review'
      : 'Nothing left in ${review.month?.name ?? 'this month'}';

  @override
  Widget build(BuildContext context) {
    final tones = context.tones, today = App.of(context).today, next = review.next;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(color: tones.proofWash, shape: BoxShape.circle),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: GlyphIcon(Glyph.tick, color: tones.proof, size: 20, stroke: 2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 6),
              child: Semantics(
                header: true,
                child: Text(
                  titleOf(review),
                  textAlign: TextAlign.center,
                  style: type(21, weight: 600),
                ),
              ),
            ),
            if (matched > 0)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 340),
                child: Text(
                  '${counted(matched, 'pair')} ${matched == 1 ? 'was' : 'were'} certain, so '
                  '${matched == 1 ? 'it was' : 'they were'} matched for you. You can still '
                  'separate ${matched == 1 ? 'the two' : 'them'}.',
                  textAlign: TextAlign.center,
                  style: type(14, color: tones.ink2),
                ),
              ),
            if (onSee case final onSee?)
              TextLink(
                matched > 0 ? 'See them' : 'See other months',
                sign: Glyph.forward,
                isAlone: true,
                onPressed: onSee,
              ),
            if (next != null && onNext != null)
              Padding(
                padding: const EdgeInsets.only(top: 22),
                child: Button(
                  'Go on with ${next.month.near(today)}',
                  hint: 'return',
                  onPressed: onNext,
                ),
              ),
            if (next != null && onNext != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  counted(next.questions, 'question'),
                  style: TextStyle(color: tones.ink2),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

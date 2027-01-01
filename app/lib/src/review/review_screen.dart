import 'package:material_ui/material_ui.dart';

import '../screen.dart';
import 'review_body.dart';

/// The questions of one month at a time or of all at once, with one answer for all rows that are alike.
class ReviewScreen extends StatelessWidget {
  const ReviewScreen(this.place, {super.key});
  final ReviewPlace place;

  @override
  Widget build(BuildContext context) => LedgerBuilder(
    query: place.isEverywhere
        ? const ReviewQuery.everywhere()
        : ReviewQuery(place.month, entryId: place.month == null ? place.entryId : null),
    waiting: const Column(children: [TopBar('Review', hint: _hint)]),
    builder: (context, review) => Column(
      children: [
        TopBar(
          'Review',
          hint: _hint,
          children: [
            if (review.isEverywhere)
              TextLink(
                'Month by month',
                sign: Glyph.forward,
                onPressed: () => App.of(context).places.replace(const ReviewPlace()),
              )
            else if (review.isAskedElsewhere)
              TextLink(
                'All months at once',
                sign: Glyph.forward,
                onPressed: () => App.of(context).places.replace(const ReviewPlace.everywhere()),
              ),
            if (review.month != null) _Months(review),
          ],
        ),
        Expanded(child: ReviewBody(review, place)),
      ],
    ),
  );

  static const _hint = 'Arrow keys move, return accepts';
}

/// The month that is shown, and the way to the ones beside it.
class _Months extends StatelessWidget {
  const _Months(this.review);
  final Review review;

  @override
  Widget build(BuildContext context) {
    final App(:places, :today) = App.of(context);
    Widget step(Month? to, {required bool isBack}) {
      final name = to?.near(today) ?? 'No ${isBack ? 'older' : 'newer'} month';
      return Tooltip(
        message: name,
        excludeFromSemantics: true,
        child: Pressable(
          onPressed: to == null ? null : () => places.replace(ReviewPlace(month: to)),
          label: '${isBack ? 'Older' : 'Newer'}: $name',
          radius: Sizes.rowRadius,
          builder: (context, state) => Opacity(
            opacity: state.isEnabled ? 1 : 0.3,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: state.isHovered ? context.tones.ground : null,
                borderRadius: BorderRadius.circular(Sizes.rowRadius),
              ),
              child: Padding(
                padding: const EdgeInsets.all(7),
                child: RotatedBox(quarterTurns: isBack ? 0 : 2, child: const GlyphIcon(Glyph.back)),
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        step(review.older, isBack: true),
        SizedBox(
          width: 116,
          child: Text(review.month!.near(today), textAlign: TextAlign.center, style: Type.label),
        ),
        step(review.newer, isBack: false),
      ],
    );
  }
}

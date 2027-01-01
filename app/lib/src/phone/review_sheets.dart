import 'package:material_ui/material_ui.dart';

import '../review/answers.dart';
import '../review/change_menu.dart' show askApartName, typeHint;
import '../review/review_flow.dart' show PurposeGroup;
import '../screen.dart';
import 'phone_page.dart';
import 'phone_sheet.dart';

/// How much of the phone they take. What is behind them stays in sight, so that it is clear where
/// closing them leads.
const _height = 0.94;

/// Everything there is to answer in the month of [review] and the others, and what was matched there.
/// [chosen] is the question that is open, and the entries [apart] are asked by themselves. Null if
/// the person changed their mind.
Future<Place?> chooseQuestion(
  BuildContext context,
  Review review, {
  required String? chosen,
  required Set<String> apart,
  required Map<String, Instead> Function(Review) changesIn,
}) {
  // The sheet is above it.
  final App(:ledger, :today) = App.of(context);
  return showPhoneSheet(
    context,
    (_) => _AllQuestions(review, ledger, today, chosen: chosen, apart: apart, changesIn: changesIn),
  );
}

class _AllQuestions extends StatefulWidget {
  const _AllQuestions(
    this.from,
    this.ledger,
    this.today, {
    required this.chosen,
    required this.apart,
    required this.changesIn,
  });
  final Review from;
  final LedgerModel ledger;
  final Day today;
  final String? chosen;
  final Set<String> apart;
  final Map<String, Instead> Function(Review) changesIn;

  @override
  State<_AllQuestions> createState() => _AllQuestionsState();
}

class _AllQuestionsState extends State<_AllQuestions> {
  late Month? _month = widget.from.month;

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: _height,
    child: LedgerBuilder(
      of: widget.ledger,
      query: widget.from.isEverywhere ? const ReviewQuery.everywhere() : ReviewQuery(_month),
      builder: _list,
    ),
  );

  Widget _list(BuildContext context, Review review) {
    final Review(:isEverywhere, :month, :matched) = review;
    final _AllQuestions(:ledger, :today) = widget;
    final answered = Answers.of(ledger).entryIds;
    final asked = review.left(
      answered: answered,
      apart: {...widget.apart, ?widget.chosen},
      changes: widget.changesIn(review),
    );
    final isHere = month == widget.from.month;
    void leave(Place to) => Navigator.of(context).pop(to);

    final rows = <Widget Function()>[
      for (final one in asked)
        () => _Row(
          one.title,
          one.subtitle,
          isSelected: isHere && one.id == widget.chosen,
          onPressed: () => leave(
            isEverywhere
                ? ReviewPlace.everywhere(entryId: one.id)
                : ReviewPlace(month: month, entryId: one.id),
          ),
        ),
      if (isEverywhere)
        () => _Link('Month by month', onPressed: () => leave(const ReviewPlace()))
      else if (review.isAskedElsewhere)
        () => _Link('All months at once', onPressed: () => leave(const ReviewPlace.everywhere())),
      if (matched.isNotEmpty) () => const GroupLabel('Matched for you'),
      for (final pair in matched)
        if (!answered.contains(pair.id))
          () => _Row(
            pair.title,
            pair.subtitle,
            onPressed: () => leave(TransactionsPlace(entryId: pair.first.entryId)),
          ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
          child: Row(
            children: [
              if (!isEverywhere) _step(review.older, today, isBack: true),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Padding(
                        padding: EdgeInsets.only(left: isEverywhere ? 12 : 0),
                        child: Semantics(
                          header: true,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              isEverywhere ? 'All months' : month!.near(today),
                              style: Type.title,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (!isEverywhere) _step(review.newer, today, isBack: false),
                  ],
                ),
              ),
              Pressable(
                onPressed: () => Navigator.of(context).pop(),
                label: 'Close',
                builder: (context, _) => const Padding(
                  padding: EdgeInsets.all(13),
                  child: GlyphIcon(Glyph.cross, size: 18),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            // Another month begins at its top.
            key: ValueKey(month),
            padding: EdgeInsets.fromLTRB(10, 0, 10, 18 + MediaQuery.paddingOf(context).bottom),
            itemCount: rows.length,
            itemBuilder: (_, i) => rows[i](),
          ),
        ),
      ],
    );
  }

  Widget _step(Month? to, Day today, {required bool isBack}) {
    final name = to?.near(today) ?? 'No ${isBack ? 'older' : 'newer'} month';
    return Pressable(
      onPressed: to == null ? null : () => setState(() => _month = to),
      label: '${isBack ? 'Older' : 'Newer'}: $name',
      builder: (context, state) => Opacity(
        opacity: state.isEnabled ? 1 : 0.3,
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: RotatedBox(
            quarterTurns: isBack ? 0 : 2,
            child: const GlyphIcon(Glyph.back, size: 18),
          ),
        ),
      ),
    );
  }
}

class _Link extends StatelessWidget {
  const _Link(this.text, {required this.onPressed});
  final String text;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 11),
    child: Align(
      alignment: Alignment.centerLeft,
      child: TextLink(text, sign: Glyph.forward, isAlone: true, onPressed: onPressed),
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row(this.title, this.subtitle, {required this.onPressed, this.isSelected = false});
  final String title, subtitle;
  final bool isSelected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final isLarge = hasLargeText(context);
    Text line(String text, TextStyle style) => Text(
      text,
      maxLines: isLarge ? null : 2,
      overflow: isLarge ? null : TextOverflow.ellipsis,
      style: style,
    );
    return ListRow(
      onPressed: onPressed,
      isSelected: isSelected,
      label: '$title, $subtitle',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line(title, Type.strong),
          line(subtitle, TextStyle(color: context.tones.ink2)),
        ],
      ),
    );
  }
}

/// Asks what [asked] was for by typing. [matching] is what fits, and a new category if nothing has that
/// name. Null if the person changed their mind.
Future<Purpose?> typePurpose(
  BuildContext context,
  AskedFor asked,
  List<Purpose> Function(String typed) matching,
) async => (await showPhoneSheet<PickedPurpose>(
  context,
  (_) => _Typing(asked, (typed) => typed.isEmpty ? const [] : [(null, matching(typed))]),
))?.$1;

/// What the person picked for one of many: a purpose, or to be asked about it by itself.
typedef PickedPurpose = (Purpose? purpose, {bool isApart});

/// Asks what [part] was for instead of what is proposed, from all that [groupsFor] has for what is
/// typed. Null if the person changed their mind.
Future<PickedPurpose?> changePurpose(
  BuildContext context,
  AskedFor part,
  List<PurposeGroup> Function(String typed) groupsFor,
) => showPhoneSheet(context, (_) => _Typing(part, groupsFor, isChange: true));

class _Typing extends StatefulWidget {
  const _Typing(this.asked, this.groupsFor, {this.isChange = false});
  final AskedFor asked;
  final List<PurposeGroup> Function(String typed) groupsFor;

  /// Whether it is one of many. Then the categories are in sight at once and not the keyboard, and it
  /// can be asked by itself.
  final bool isChange;

  @override
  State<_Typing> createState() => _TypingState();
}

class _TypingState extends State<_Typing> {
  final _typed = TextEditingController();

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final typed = _typed.text.trim(), quiet = TextStyle(color: context.tones.ink2);
    final isLarge = hasLargeText(context);
    final _Typing(:asked, :groupsFor, :isChange) = widget;
    void leave([PickedPurpose? picked]) => Navigator.of(context).pop(picked);
    final field = Input(
      label: 'Find or make a category',
      hint: isLarge ? 'Category' : typeHint,
      controller: _typed,
      autofocus: !isChange,
      corrects: false,
      onChanged: (_) => setState(() {}),
    );
    final cancel = TextLink('Cancel', isAlone: true, onPressed: leave);
    final below = MediaQuery.paddingOf(context).bottom + MediaQuery.viewInsetsOf(context).bottom;
    final list = ListView(
      padding: EdgeInsets.fromLTRB(phoneEdge, 20, phoneEdge, 18 + (isChange ? 0 : below)),
      children: [
        Semantics(
          header: true,
          child: Text(
            asked.question,
            maxLines: isLarge ? null : 2,
            overflow: isLarge ? null : TextOverflow.ellipsis,
            style: Type.heading,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 6),
          child: isLarge
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    field,
                    Align(alignment: Alignment.centerLeft, child: cancel),
                  ],
                )
              : Row(
                  spacing: 14,
                  children: [
                    Expanded(child: field),
                    cancel,
                  ],
                ),
        ),
        if (typed.isEmpty && !isChange)
          Text('A category or one of your accounts. A new name makes a category.', style: quiet)
        else
          for (final (name, purposes) in groupsFor(typed)) ...[
            if (name != null)
              Padding(
                padding: const EdgeInsets.only(top: 18, bottom: 4),
                child: Text(name, style: quiet),
              ),
            for (final purpose in purposes)
              Pressable(
                onPressed: () => leave((purpose, isApart: false)),
                isSelected: isChange ? purpose == asked.purpose : null,
                builder: (context, _) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  child: Row(
                    spacing: 14,
                    children: [
                      Expanded(child: Text(purpose.choice, style: Type.name)),
                      if (isChange && purpose == asked.purpose)
                        const GlyphIcon(Glyph.tick, size: 18),
                    ],
                  ),
                ),
              ),
          ],
      ],
    );
    return FractionallySizedBox(
      heightFactor: _height,
      child: !isChange
          ? list
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: list),
                const Rule(),
                Padding(
                  padding: EdgeInsets.fromLTRB(phoneEdge, 4, phoneEdge, 4 + below),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextLink(
                      askApartName,
                      isAlone: true,
                      onPressed: () => leave((null, isApart: true)),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

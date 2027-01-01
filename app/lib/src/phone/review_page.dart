import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../review/asked_all_view.dart';
import '../review/change_menu.dart' show otherBankName, typeHint;
import '../review/done_view.dart';
import '../review/question_page.dart';
import '../review/review_flow.dart';
import '../screen.dart';
import 'above_bar.dart';
import 'double_tap.dart';
import 'phone_page.dart';
import 'review_sheets.dart';

/// What the app can't tell by itself, one question at a time. An answer takes one tap, and the next
/// question comes at once. Everything there is to answer is in a sheet.
class ReviewPage extends StatelessWidget {
  const ReviewPage(this.place, {super.key});
  final ReviewPlace place;

  @override
  Widget build(BuildContext context) => LedgerBuilder(
    query: place.isEverywhere
        ? const ReviewQuery.everywhere()
        : ReviewQuery(place.month, entryId: place.month == null ? place.entryId : null),
    waiting: const PhonePage(title: 'Review', child: SizedBox.shrink()),
    builder: (context, review) => _Questions(review, place),
  );
}

class _Questions extends ReviewView {
  const _Questions(super.review, super.place);

  @override
  State<_Questions> createState() => _QuestionsState();
}

class _QuestionsState extends ReviewFlow<_Questions> {
  final _doubleTap = DoubleTap();

  /// Whether the last question went away by itself, which is said above this one.
  bool _isOther = false;

  /// Around the person's own accounts, which can be below what is in sight.
  final _accounts = GlobalKey();

  /// They have pages of their own, where they can be separated.
  @override
  bool get opensMatched => false;

  @override
  void dispose() {
    _doubleTap.dispose();
    super.dispose();
  }

  @override
  void onGone() {
    _isOther = item != null;
    _doubleTap.wait();
  }

  @override
  void choose(Object? item) {
    _isOther = false;
    super.choose(item);
  }

  /// Does what leads to another question, unless a second tap asks for it.
  void _once(VoidCallback act) => _doubleTap.once(() {
    unawaited(HapticFeedback.selectionClick());
    act();
  });

  /// It comes round again after the others.
  void _later() => choose(asked[(chosen! + 1) % asked.length]);

  void _showAccounts() {
    setState(() => withAccounts = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final accounts = _accounts.currentContext;
      if (accounts == null) return;
      unawaited(
        Scrollable.ensureVisible(
          accounts,
          duration: motion(context, 260),
          curve: Curves.easeOutCubic,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ),
      );
    });
  }

  Future<void> _seeAll() async {
    final places = App.of(context).places, from = places.current;
    final to = await chooseQuestion(
      context,
      widget.review,
      chosen: item == null ? null : ReviewFlow.idOf(item!),
      apart: apart,
      changesIn: changesIn,
    );
    if (to == null || !mounted || places.current != from) return;
    // The sheet is on its way out, and lets a second tap through.
    _doubleTap.wait();
    to is ReviewPlace ? places.replace(to) : places.open(to);
  }

  /// Asks what one of many was for instead, which files nothing yet.
  Future<void> _change(AskedFor about) async {
    if (_doubleTap.isWaiting) return;
    final picked = await changePurpose(context, about, (typed) => groupsToChange(about, typed));
    if (picked == null || !mounted) return;
    // As below. It can have become a question of its own too, and then this is no answer to it.
    final ids = about.entryIds.toSet();
    final now = asked
        .whereType<AskedAll>()
        .expand((asked) => asked.parts)
        .where((part) => part.entryIds.any(ids.contains))
        .firstOrNull;
    if (now == null) return;
    // A second tap would go through to the button that files everything.
    _doubleTap.wait();
    unawaited(HapticFeedback.selectionClick());
    final (purpose, :isApart) = picked;
    if (isApart) {
      askApart(now);
    } else if (purpose != null) {
      change(now, purpose);
    }
  }

  Future<void> _type(AskedFor about) async {
    final purpose = await typePurpose(context, about, (typed) => matching(about, typed));
    if (purpose == null || !mounted) return;
    // It may have got an answer on another device meanwhile.
    final now = asked.whereType<AskedFor>().where((asked) => asked.id == about.id).firstOrNull;
    if (now == null) return;
    _doubleTap.wait();
    file(now, purpose);
  }

  @override
  Widget build(BuildContext context) {
    final App(:today, :places) = App.of(context);
    final Review(:month, :isEverywhere, :older, :newer) = widget.review;
    if (month == null && !isEverywhere) {
      return const PhonePage(
        title: 'Review',
        child: EmptyState(
          title: 'Nothing left to review',
          text: 'What the app can’t tell by itself is asked here.',
        ),
      );
    }
    final item = this.item as Asked?, bar = _barFor(item);
    final canSee = matched.isNotEmpty || older != null || newer != null;
    return PhonePage(
      title: isEverywhere ? 'All months' : month!.near(today),
      trailing: item == null ? null : _Left(asked.length, onPressed: () => unawaited(_seeAll())),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_isOther && item != null) const _Notice(),
          Expanded(
            child: AboveBar(
              // Another page has it at its own place.
              showsToasts: places.current is ReviewPlace,
              bar: bar,
              child: AmountsHere(
                key: keyOf(item),
                what: 'question',
                builder: (context) => switch (item) {
                  final AskedAll asked => AskedAllView(
                    asked,
                    scroll: scroll,
                    onAccepted: null,
                    onChanged: (part, purpose) {
                      if (!_doubleTap.isWaiting) change(part, purpose);
                    },
                    rowBuilder: (part, row) => row(context, () => unawaited(_change(part))),
                  ),
                  final AskedWhich asked => AmountsHere.write(context, () => _which(asked)),
                  final AskedFor asked => AmountsHere.write(context, () => _whatFor(asked)),
                  null => DoneView(
                    widget.review,
                    matched: matched.length,
                    onSee: canSee ? () => unawaited(_seeAll()) : null,
                  ),
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _which(AskedWhich asked) {
    final AskedWhich(:about, :candidates, :answers, :isTransfer) = asked;
    final isOnly = candidates.length == 1;
    return QuestionPage(
      scroll: scroll,
      hasAmounts: true,
      question: asked.question,
      explanation: asked.explanation,
      children: [
        const SizedBox(height: 18),
        SeenCard(about, isSide: isTransfer),
        for (final (i, other) in candidates.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: SeenCard(
              other,
              near: about.day,
              isSide: isTransfer,
              action: isOnly
                  ? null
                  : Button(
                      'This one',
                      says: 'This one, ${answers[i]}',
                      isQuiet: true,
                      onPressed: () => _once(() => answerWhich(asked, i)),
                    ),
            ),
          ),
      ],
    );
  }

  Widget _whatFor(AskedFor asked) {
    final proposed = asked.proposal?.purpose, groups = groupsFor(asked);
    return QuestionPage(
      scroll: scroll,
      hasAmounts: true,
      question: asked.question,
      explanation: asked.explanation,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: asked.rows.length > 1 ? SeenRows(asked) : SeenCard(asked.newest),
        ),
        for (final (i, (name, purposes)) in groups.indexed)
          Column(
            key: withAccounts && i == groups.length - 1 ? _accounts : null,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (name != null)
                Padding(
                  padding: const EdgeInsets.only(top: 18, bottom: 8),
                  child: Text(name, style: TextStyle(color: context.tones.ink2)),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  // Whatever group it belongs to.
                  if (i == 0 && proposed != null) _choice(asked, proposed, isProposed: true),
                  for (final purpose in purposes)
                    if (purpose != proposed) _choice(asked, purpose),
                  if (i == 0 && !withAccounts)
                    Choice('My own account…', isSelected: false, onPressed: _showAccounts),
                  if (withAccounts && i == groups.length - 1)
                    Choice(
                      otherBankName,
                      isSelected: false,
                      onPressed: () => unawaited(_type(asked)),
                    ),
                ],
              ),
            ],
          ),
      ],
    );
  }

  Widget _choice(AskedFor asked, Purpose purpose, {bool isProposed = false}) => Choice(
    purpose.name,
    isSelected: false,
    isProposed: isProposed,
    onPressed: () => _once(() => file(asked, purpose)),
  );

  /// What is always in reach of a thumb: the first of it as wide as there is room for.
  List<Widget> _barFor(Asked? asked) {
    final next = widget.review.next;
    return [
      ...switch (asked) {
        final AskedAll asked => [
          Button(asked.answer, onPressed: () => _once(() => fileAll(asked))),
        ],
        AskedWhich(:final answers) => [
          for (final (i, answer) in answers.indexed)
            if (answers.length == 2 || i == answers.length - 1)
              Button(answer, isQuiet: i > 0, onPressed: () => _once(() => answerWhich(asked, i))),
        ],
        final AskedFor asked => [_TypeField(onPressed: () => unawaited(_type(asked)))],
        null when next != null => [
          Button(
            'Go on with ${next.month.near(App.of(context).today)}',
            onPressed: () => _once(goOn),
          ),
        ],
        null => const [],
      },
      if (asked != null && this.asked.length > 1)
        Button('Later', isQuiet: true, onPressed: () => _once(_later)),
    ];
  }
}

/// How many questions are left, and the way to all of them.
class _Left extends StatelessWidget {
  const _Left(this.count, {required this.onPressed});
  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ink = context.tones.ink2;
    return Pressable(
      onPressed: onPressed,
      label: '${counted(count, 'question')} left. Show all',
      builder: (context, _) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Text('$count left', style: TextStyle(color: ink)),
            GlyphIcon(Glyph.down, size: 16, color: ink),
          ],
        ),
      ),
    );
  }
}

/// Says that the question isn't the one that was here a moment ago.
class _Notice extends StatelessWidget {
  const _Notice();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(phoneEdge, 4, phoneEdge, 8),
    child: Panel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Semantics(
        liveRegion: true,
        child: Text(
          'The last question has an answer now. This is the next one.',
          style: TextStyle(color: context.tones.ink2),
        ),
      ),
    ),
  );
}

/// Looks like the field that it opens, which needs the keyboard and all the room above it.
class _TypeField extends StatelessWidget {
  const _TypeField({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onPressed,
    label: typeHint,
    radius: Sizes.buttonRadius,
    builder: (context, _) => DecoratedBox(
      decoration: BoxDecoration(
        color: context.tones.sunk,
        border: Border.all(color: context.tones.line),
        borderRadius: BorderRadius.circular(Sizes.buttonRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Text(typeHint, style: TextStyle(color: context.tones.ink3)),
      ),
    ),
  );
}

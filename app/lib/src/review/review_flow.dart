import 'dart:async';
import 'dart:math';

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../screen.dart';
import 'answers.dart';
import 'done_view.dart';

/// Some of what money can be for, under a name of their own if they need one.
typedef PurposeGroup = (String? name, List<Purpose> purposes);

/// Shows one question of a [review] at a time. The state of it is a [ReviewFlow].
abstract class ReviewView extends StatefulWidget {
  const ReviewView(this.review, this.place, {super.key});
  final Review review;
  final ReviewPlace place;
}

/// Which question is open, what comes after each answer, and how the answers get to the ledger. The
/// same for the Mac and for phones, which only ask differently.
abstract class ReviewFlow<T extends ReviewView> extends State<T> {
  late App _app;
  Answers? _answers;
  Answers get answers => _answers!;

  /// Every question starts at its top, so nothing is kept.
  final scroll = ScrollController(keepScrollOffset: false);

  /// The entries that were taken out of a question about many, to be asked by themselves.
  final apart = <String>{};

  /// What the person wants instead of what is proposed, by entry, for the list of each month and that of
  /// all months. It is there again when they come back to that month.
  final _changes = <(Month?, bool), Map<String, Instead>>{};
  Map<String, Instead> changesIn(Review review) =>
      _changes[(review.month, review.isEverywhere)] ??= {};

  /// The entries that the person answered here, and whether the question was which row is the same.
  /// If that is asked again, they took the answer back.
  final _answered = <String, bool>{};

  /// What there is, and which of it is open, counted through both. Null if the month is done.
  List<Asked> asked = const [];
  List<MatchedPair> matched = const [];
  int? chosen;

  /// Where the open one was, for when it is gone, and which it was, for when others come before it.
  int _last = 0;
  String? _lastId;

  /// Whether the person's own accounts are among the answers.
  bool withAccounts = false;

  /// Whether a pair that was matched can be open, like a question.
  bool get opensMatched => true;

  int get count => asked.length + (opensMatched ? matched.length : 0);
  Object at(int i) => i < asked.length ? asked[i] : matched[i - asked.length];
  Object? get item => chosen == null ? null : at(chosen!);

  static String idOf(Object item) => switch (item) {
    Asked(:final id) => id,
    MatchedPair(:final id) => id,
    _ => throw ArgumentError.value(item),
  };

  /// Another one for each question, so that what was opened in one isn't open in the next. The question
  /// about many has the same id in every month.
  Key keyOf(Object? item) =>
      ValueKey((widget.review.month, widget.review.isEverywhere, item == null ? null : idOf(item)));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _app = App.of(context);
    if (_answers == null) {
      _answers = Answers.of(_app.ledger)
        ..seen(widget.review.revision)
        ..addListener(_onAnswers);
      _sortOut();
    }
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    final Review(:month, :isEverywhere) = widget.review;
    final before = item;
    final isStill =
        widget.place == oldWidget.place &&
        month == oldWidget.review.month &&
        isEverywhere == oldWidget.review.isEverywhere;
    if (!isStill) _lastId = null;
    if (widget.review != oldWidget.review) {
      answers.seen(widget.review.revision);
      _sortOut();
      if (!_goToWhatCameBack() && isStill && before is Asked && !_isAsked(before)) onGone();
    } else {
      _sortOut();
    }
    // Something else is open now, so what was chosen for the last one is void.
    if (item == null || before == null || idOf(item!) != idOf(before)) forgetOption();
  }

  void _onAnswers() => setState(_sortOut);

  @override
  void dispose() {
    _answers?.removeListener(_onAnswers);
    scroll.dispose();
    super.dispose();
  }

  /// Whether any of it is still a question.
  bool _isAsked(Asked before) {
    final ids = before.entryIds.toSet();
    return asked.any((asked) => asked.id == before.id || asked.entryIds.any(ids.contains));
  }

  void _sortOut() {
    final ReviewView(:review, :place) = widget;
    final id = place.entryId ?? _lastId;
    final hidden = answers.entryIds;
    _dropChanges(hidden);
    asked = review.left(answered: hidden, apart: {...apart, ?id}, changes: changesIn(review));
    matched = [
      for (final pair in review.matched)
        if (!hidden.contains(pair.id)) pair,
    ];
    final found = id == null ? -1 : _indexOf(id);
    chosen = found >= 0
        ? found
        : asked.isEmpty
        ? null
        : min(id == null ? 0 : _last, asked.length - 1);
    _last = chosen ?? 0;
    _lastId = item == null ? null : idOf(item!);
  }

  /// Forgets the changes to what has an answer, isn't asked any more, or has another proposal now.
  void _dropChanges(Set<String> hidden) {
    final changes = changesIn(widget.review);
    if (changes.isEmpty) return;
    final proposed = {
      for (final asked in widget.review.asked)
        for (final part in switch (asked) {
          AskedAll(:final parts) => parts,
          final AskedFor asked => [asked],
          _ => const <AskedFor>[],
        })
          for (final id in part.entryIds)
            if (!hidden.contains(id)) id: part.proposal?.purpose,
    };
    changes.removeWhere((id, change) => proposed[id] != change.proposed);
  }

  int _indexOf(String id) {
    for (var i = 0; i < count; i++) {
      final item = at(i);
      if (idOf(item) == id) return i;
      if (item is AskedFor && item.entryIds.contains(id)) return i;
    }
    return -1;
  }

  /// To the question that an undo asks again, if there is one.
  bool _goToWhatCameBack() {
    for (final asked in this.asked) {
      final again = [
        for (final id in asked.entryIds)
          if (_answered[id] == asked is AskedWhich) id,
      ];
      if (again.isEmpty) continue;
      _answered.removeWhere((id, _) => again.contains(id));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) choose(asked);
      });
      return true;
    }
    return false;
  }

  /// The open question went away without an answer here, such as when it was answered on another
  /// device, and another one is in its place.
  @protected
  void onGone() {}

  // ---- Moving

  @mustCallSuper
  void choose(Object? item) {
    forgetOption();
    if (scroll.hasClients) scroll.jumpTo(0);
    final id = item == null ? null : idOf(item);
    _app.places.replace(
      widget.review.isEverywhere
          ? ReviewPlace.everywhere(entryId: id)
          : ReviewPlace(month: widget.review.month, entryId: id),
    );
    switch (item) {
      case final Asked asked:
        say('${asked.question} ${asked.explanation}');
      case final MatchedPair pair:
        say('${pair.question}. ${pair.explanation}');
      default:
        say(DoneView.titleOf(widget.review));
    }
  }

  @mustCallSuper
  void forgetOption() => withAccounts = false;

  void goOn() => _app.places.replace(ReviewPlace(month: widget.review.next!.month));

  void say(String text) =>
      unawaited(SemanticsService.sendAnnouncement(View.of(context), text, TextDirection.ltr));

  // ---- Answers

  /// What the money can have been for, in groups with their names.
  List<PurposeGroup> groupsFor(AskedFor asked) {
    final purposes = widget.review.purposes;
    final Purposes(:spending, :income, :refunded, :accounts) = purposes;
    final isOut = asked.isOut, owners = purposes.ownersFor(isOut: isOut);
    final usual = [
      if (!isOut) (null, [...income, ...owners]),
      (isOut ? null : 'Or money back for', [...spending, if (isOut) ...owners]),
      if (isOut && refunded.isNotEmpty) ('Or a refund of', refunded),
      if (withAccounts)
        (
          'Or my own account',
          [
            for (final own in accounts.where(_isOther(asked)))
              if (!owners.contains(own)) own,
          ],
        ),
    ];
    final proposed = asked.proposal?.purpose;
    if (proposed == null || usual.any((group) => group.$2.contains(proposed))) return usual;
    return [
      (null, [proposed, ...usual.first.$2]),
      ...usual.skip(1),
    ];
  }

  /// What a person finds by typing, and a new category if there is none of that name.
  List<Purpose> matching(AskedFor asked, String typed) => [
    ...widget.review.purposes
        .matching(typed, isOut: asked.isOut, wantsAccount: withAccounts)
        .where(_isOther(asked)),
  ];

  /// The same as [groupsFor] and [matching], for what is asked together with others. It also has the
  /// new categories that the person made for any of them, so that nobody has to spell them again.
  List<PurposeGroup> groupsToChange(AskedFor part, String typed) {
    final text = typed.trim();
    final usual = text.isEmpty ? groupsFor(part) : <PurposeGroup>[(null, matching(part, text))];
    bool has(Iterable<Purpose> purposes, Purpose one) =>
        purposes.any((purpose) => purpose.name.toLowerCase() == one.name.toLowerCase());
    final there = [
      for (final (_, purposes) in usual) ...purposes.where((purpose) => !purpose.isNew),
    ];
    final changed = {for (final change in changesIn(widget.review).values) change.purpose};
    final made = [
      for (final purpose in changed)
        if (purpose.isNew && !has(there, purpose)) purpose,
    ];
    final first = [
      // One of the person's own accounts isn't there unless they type.
      if (text.isEmpty)
        if (part.changedTo case final now? when !now.isNew && !there.contains(now)) now,
      ...text.isEmpty ? made : foundBy(text, made, (purpose) => purpose.name),
    ];
    if (first.isEmpty) return usual;
    final (name, purposes) = usual.first;
    return [
      (name, [...first, ...purposes.where((purpose) => !purpose.isNew || !has(first, purpose))]),
      ...usual.skip(1),
    ];
  }

  /// Money can't have gone to where it is.
  static bool Function(Purpose) _isOther(AskedFor asked) =>
      (purpose) => !asked.accounts.contains(purpose.account);

  void file(AskedFor asked, Purpose purpose) =>
      _answer(asked, asked.entryIds, () => answers.file([FiledAs.of(asked, purpose)]));

  void fileAll(AskedAll asked) =>
      _answer(asked, asked.entryIds, () => answers.file(FiledAs.allOf(asked)));

  /// [option] is one of the answers that [asked] has. The last is none of them.
  void answerWhich(AskedWhich asked, int option) => _answer(asked, [asked.id], () {
    final AskedWhich(:id, :candidates, :kind) = asked;
    answers.give(
      id,
      option < candidates.length
          ? SaySameMoney(id, candidates[option].entryId, kind: kind)
          : SayOtherMoney(id, [for (final other in candidates) other.entryId], kind: kind),
    );
  });

  /// Gives an answer, and goes on to the next question.
  void _answer(Asked answered, Iterable<String> ids, void Function() give) {
    final at = asked.indexOf(answered), wasApart = apart.contains(answered.id);
    for (final id in ids) {
      _answered[id] = answered is AskedWhich;
    }
    // Leaves it out of the list.
    give();
    final together = wasApart ? asked.whereType<AskedAll>().firstOrNull : null;
    choose(together ?? asked.elementAtOrNull(at) ?? asked.firstOrNull);
  }

  /// Remembers that [part] is for [purpose], until all it is asked with is filed. What was proposed
  /// takes the change back.
  void change(AskedFor part, Purpose purpose) {
    final proposed = part.proposal!.purpose, isBack = purpose == proposed;
    final changes = changesIn(widget.review);
    setState(() {
      for (final id in part.entryIds) {
        isBack ? changes.remove(id) : changes[id] = (proposed: proposed, purpose: purpose);
      }
      _sortOut();
    });
    // One that only its change kept in a list is a question of its own again.
    if (asked.whereType<AskedFor>().where((asked) => asked.id == part.id).firstOrNull
        case final alone?) {
      return choose(alone);
    }
    say('${part.title}: ${purpose.name}${isBack ? ' again' : ' instead of ${proposed.name}'}');
  }

  void askApart(AskedFor part) {
    apart.addAll(part.entryIds);
    changesIn(widget.review).removeWhere((id, _) => part.entryIds.contains(id));
    choose(part);
  }
}

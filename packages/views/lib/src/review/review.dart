import 'package:ledger/ledger.dart';

import '../files/held.dart';
import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/days.dart';
import '../shared/elsewhere.dart';
import '../shared/names.dart';
import '../shared/places.dart';
import '../shared/words.dart';
import 'alike.dart';
import 'answers.dart';
import 'asked.dart';
import 'owners.dart';
import 'seen.dart';

/// How many questions each month has, newest first, as the screen asks them: one for all rows that
/// are alike. The sidebar shows it.
Map<Month, int> questionsByMonth(LedgerNow now) => {
  for (final MapEntry(key: month, value: toAsk) in monthsToAsk(now).entries) month: toAsk.count,
};

/// Where to begin with the questions of some months: with all at once after many months were imported,
/// because a payee is then asked about only once, or else with the newest month.
ReviewPlace whereToReview(Iterable<Month> months) =>
    months.length > _fewMonths ? const ReviewPlace.everywhere() : const ReviewPlace();
const _fewMonths = 3;

/// What there is to ask about the rows of some files, after they were imported.
typedef QuestionsAbout = ({int count, ReviewPlace? place});

/// How many questions are about rows of the files with these ids, as the screen asks them, and where to
/// answer them. That is null if there are none.
class QuestionsInFilesQuery extends LedgerQuery<QuestionsAbout> {
  QuestionsInFilesQuery(Iterable<String> fileIds) : _fileIds = ([...fileIds]..sort()).join(' ');
  final String _fileIds;
  @override
  Object? get given => _fileIds;

  @override
  QuestionsAbout answer(LedgerNow now) {
    final HeldFiles(:rows) = HeldFiles.of(now);
    final entries = {
      for (final fileId in _fileIds.split(' '))
        for (final (:evidence, record: _) in rows[fileId] ?? const <HeldRow>[])
          ?entryIn(evidence.fields),
    };
    bool isAbout(Question question) => entries.contains(question.about.entry.id);
    bool isIn(Alike group) => group.questions.any(isAbout);
    int countIn(MonthToAsk toAsk) =>
        toAsk.which.where(isAbout).length +
        toAsk.single.where(isIn).length +
        toAsk.suggested.values.where((some) => some.any(isIn)).length +
        (toAsk.sure.any(isIn) ? 1 : 0) +
        (toAsk.guessed.any(isIn) ? 1 : 0);
    final byMonth = {
      for (final MapEntry(key: month, value: toAsk) in monthsToAsk(now).entries)
        if (countIn(toAsk) case final count when count > 0) month: count,
    };
    if (byMonth.isEmpty) return (count: 0, place: null);
    if (whereToReview(byMonth.keys) case final place when place.isEverywhere) {
      return (count: countIn(askedEverywhere(now)), place: place);
    }
    return (
      count: byMonth.values.fold(0, (sum, count) => sum + count),
      place: ReviewPlace(month: byMonth.keys.first),
    );
  }
}

/// What there is to review in one month.
class Review {
  const Review({
    required this.month,
    required this.asked,
    required this.matched,
    required this.purposes,
    required this.next,
    required this.newer,
    required this.older,
    required this.revision,
    this.isEverywhere = false,
  });

  /// Whether it is about all months at once. Then [month] is null.
  final bool isEverywhere;

  /// Whether there is anything to ask in another month than this one.
  bool get isAskedElsewhere => next != null;

  /// Null if there is nothing in the ledger.
  final Month? month;

  /// What is sure, what the rest depends on, what AI apps suggested, what is guessed, and then the
  /// largest first. Everywhere, the pairs come last.
  final List<Asked> asked;

  /// What was matched without asking, newest first.
  final List<MatchedPair> matched;
  final Purposes purposes;

  /// Where to go on when this month is done, with how many questions it has.
  final ({Month month, int questions})? next;

  /// The nearest months that have something here.
  final Month? newer, older;

  /// Of the ledger, as in [Answered].
  final int revision;

  /// What is still to be asked once [answered] entries have an answer that isn't in here yet. What
  /// is about any of the entries [apart] is asked by itself, and not together with others. The rest of
  /// those has what the person wants instead of what is proposed, from [changes] by entry.
  List<Asked> left({
    Set<String> answered = const {},
    Set<String> apart = const {},
    Map<String, Instead> changes = const {},
  }) {
    final first = <Asked>[], single = <AskedFor>[], last = <Asked>[];
    bool isApart(AskedFor part) => part.entryIds.any(apart.contains);
    for (final asked in this.asked) {
      switch (asked.without(answered)) {
        case AskedAll(:final parts, :final isSure, :final by):
          final together = [
            for (final part in parts)
              if (!isApart(part)) part.changedBy(changes),
          ];
          single.addAll(parts.where(isApart));
          // What the person changed stays in sight until they file it, even if nothing else is left. So
          // does one suggestion of an AI app, because here it says whose it is and can be ignored.
          if (together.length > 1 || together.any((part) => by != null || part.changedTo != null)) {
            first.add(AskedAll(together, isSure: isSure, by: by));
          } else {
            single.addAll(together);
          }
        // The last one of a list, once the ledger knows that the others have an answer.
        case final AskedFor asked when !isApart(asked) && asked.changedBy(changes) != asked:
          final Proposal(:isSure, :by) = asked.proposal!;
          first.add(AskedAll([asked.changedBy(changes)], isSure: isSure, by: by));
        case final AskedFor asked:
          single.add(asked);
        case final AskedWhich asked:
          (isEverywhere ? last : first).add(asked);
        case null:
          break;
      }
    }
    return [...first, ...single..sort(AskedFor.compare), ...last];
  }
}

class ReviewQuery extends LedgerQuery<Review> {
  const ReviewQuery(this.month, {this.entryId}) : isEverywhere = false;

  /// All months at once, with one question for each payee.
  const ReviewQuery.everywhere() : month = null, entryId = null, isEverywhere = true;

  /// Null is the one with the question about [entryId], or the newest one with questions.
  final Month? month;
  final String? entryId;
  final bool isEverywhere;
  @override
  Object? get given => (month, entryId, isEverywhere);

  @override
  Review answer(LedgerNow now) {
    final LedgerNow(:ledger) = now;
    final toAsk = monthsToAsk(now);
    if (isEverywhere) {
      return Review(
        month: null,
        isEverywhere: true,
        asked: _askedEverywhere(now),
        matched: const [],
        purposes: Purposes.of(now),
        next: null,
        newer: null,
        older: null,
        revision: revisionOf(ledger),
      );
    }
    final matched = _matchedByMonth(now);
    final months = {...toAsk.keys, ...matched.keys}.toList()..sort((a, b) => b.compareTo(a));
    final shown =
        month ??
        (entryId == null ? null : ledger.entry(entryId!)?.day.month) ??
        toAsk.keys.firstOrNull ??
        months.firstOrNull;
    final asked = shown == null ? null : toAsk[shown];
    Month? next;
    if (shown != null) {
      final others = toAsk.keys.where((month) => month != shown);
      next = others.where((month) => month.compareTo(shown) < 0).firstOrNull ?? others.firstOrNull;
    }
    return Review(
      month: shown,
      asked: asked == null ? const [] : _askedIn(now, asked),
      matched: [for (final pair in matched[shown] ?? const <_Pair>[]) _describe(now, pair)],
      purposes: Purposes.of(now),
      next: next == null ? null : (month: next, questions: toAsk[next]!.count),
      newer: shown == null ? null : months.where((m) => m.compareTo(shown) > 0).lastOrNull,
      older: shown == null ? null : months.where((m) => m.compareTo(shown) < 0).firstOrNull,
      revision: revisionOf(ledger),
    );
  }

  /// What is sure and what is guessed are each in one question, also if that is about one payee. What
  /// settles the most comes first, so the pairs, which settle one each, are the last.
  static List<Asked> _askedEverywhere(LedgerNow now) {
    final MonthToAsk(:which, :alike) = askedEverywhere(now);
    AskedFor askedFor(Alike group) => _askedFor(now, group, isEverywhere: true);
    AskedAll? together({required bool isSure, String? by}) {
      final parts = [
        for (final group in alike)
          if (group.proposed != null && group.isSure == isSure && group.by == by) askedFor(group),
      ];
      return parts.isEmpty ? null : AskedAll(parts, isSure: isSure, by: by);
    }

    return [
      ?together(isSure: true),
      for (final name in {for (final group in alike) ?group.by}) ?together(isSure: false, by: name),
      ?together(isSure: false),
      for (final group in alike)
        if (group.proposed == null) askedFor(group),
      for (final question in which) _askedWhich(now, question),
    ];
  }

  static AskedWhich _askedWhich(LedgerNow now, WhichEntry question) => AskedWhich(
    question.kind,
    SeenRow.of(question.about, now),
    [for (final other in question.candidates) SeenRow.of(other, now)],
  );

  static AskedFor _askedFor(LedgerNow now, Alike group, {bool isEverywhere = false}) {
    final names = now.names;
    final Alike(:key, :proposed, :isSure, :isFee, :by, :questions) = group;
    final suggestion = questions.first.suggestion, last = suggestion?.basedOn;
    final said = onOneLine(last?.payee ?? last?.text ?? ''), like = BankText.read(said);
    return AskedFor(
      key,
      [for (final question in questions) SeenRow.of(question.about, now)],
      isFee: isFee,
      // Everywhere, only what may not be for the same purpose is still apart.
      elsewhere: isFee || isEverywhere && (proposed != null || group.isOnePurpose)
          ? 0
          : allAlike(now, key).length - questions.length,
      saysWhen: isEverywhere && proposed == null,
      mayBeOwners: questions.any((q) => mayBeOwners(now).containsKey(q.about.entry.id)),
      proposal: proposed == null
          ? null
          : by != null
          ? Proposal(Purpose(names.of(proposed), account: proposed), by: by)
          : Proposal(
              Purpose(names.of(proposed), account: proposed),
              isSure: isSure,
              hasNumber: suggestion != null && last == null,
              last: last?.day,
              like: now.payees.likeness(like, said) == key.words ? null : like.title,
              service: readOf(questions.first.about.entry).service,
            ),
    );
  }

  static List<Asked> _askedIn(LedgerNow now, MonthToAsk toAsk) {
    AskedFor askedFor(Alike group) => _askedFor(now, group);

    final MonthToAsk(:sure, :which, :suggested, :guessed, :single) = toAsk;
    return [
      if (sure.isNotEmpty) AskedAll([for (final group in sure) askedFor(group)], isSure: true),
      for (final question in which) _askedWhich(now, question),
      for (final MapEntry(key: name, value: some) in suggested.entries)
        AskedAll([for (final group in some) askedFor(group)], isSure: false, by: name),
      if (guessed.isNotEmpty)
        AskedAll([for (final group in guessed) askedFor(group)], isSure: false),
      for (final group in single) askedFor(group),
    ];
  }

  static MatchedPair _describe(LedgerNow now, _Pair pair) {
    final (:first, :other, :kind, :reason, :named) = pair;
    var a = SeenRow.of(first, now, named: named), b = SeenRow.of(other, now, named: named);
    // A person can have written something else over the bank's text. Then there is nothing to mark.
    if (a.proof == null && b.proof == null) {
      a = SeenRow.of(first, now);
      b = SeenRow.of(other, now);
    }
    final isAsked = now.ledger.questions.any((q) => q.about.entry.id == first.entry.id);
    return MatchedPair(
      id: isAsked ? other.entry.id! : first.entry.id!,
      first: a,
      other: b,
      kind: kind,
      isCard: other.account.startsWith('Liabilities:') && !first.account.startsWith('Liabilities:'),
      why: switch (reason) {
        MatchReason.number => 'The bank’s text for one names the number of the other account.',
        MatchReason.place => 'The bank’s text for one names the bank of the other.',
        MatchReason.reference => 'The bank gave both the same reference.',
        MatchReason.amount => 'The bank’s text for one names the amount of the other.',
        _ when kind == MatchKind.typed => 'Only this one fits what you entered.',
        MatchReason.written => 'You said where the money went, and only this one fits.',
        _ => 'The bank’s texts for the two belong together.',
      },
    );
  }
}

typedef _Pair = ({
  Movement first,
  Movement other,
  MatchKind kind,
  MatchReason reason,
  NamedNumber? named,
});

final _matched = Expando<Map<Month, List<_Pair>>>();

/// What was matched without asking. Not what a person said, because they know that.
Map<Month, List<_Pair>> _matchedByMonth(LedgerNow now) => _matched[now] ??= () {
  final ledger = now.ledger, months = <Month, List<_Pair>>{};
  void add(String first, String other, MatchKind kind, MatchReason reason, [NamedNumber? named]) {
    if (reason == MatchReason.said) return;
    if ((ledger.movementOf(first), ledger.movementOf(other)) case (final a?, final b?)) {
      final pair = (first: a, other: b, kind: kind, reason: reason, named: named);
      (months[a.entry.day.month] ??= []).add(pair);
    }
  }

  for (final Transfer(:from, :to, :reason, :named) in ledger.transfers) {
    add(from, to, MatchKind.transfer, reason, named);
  }
  for (final TypedMatch(:row, :typed, :reason) in ledger.typedMatches) {
    add(row, typed, MatchKind.typed, reason);
  }
  for (final pairs in months.values) {
    pairs.sort((a, b) => b.first.entry.day.compareTo(a.first.entry.day));
  }
  return months;
}();

/// What money can be for, with what a person calls it.
class Purposes {
  const Purposes({
    required this.spending,
    required this.income,
    required this.accounts,
    this._banks,
    this.refunded = const [],
    this.owners = const [],
  });

  factory Purposes.of(LedgerNow now) => _purposes[now] ??= () {
    final names = now.names, banks = Banks.of(now);
    List<Purpose> under(String top) => [
      for (final (:account, :name) in names.categories)
        if (account.startsWith('$top:')) Purpose(name, account: account),
    ];
    return Purposes(
      spending: under('Expenses'),
      income: under('Income'),
      refunded: [
        for (final (:account, :name) in names.categories)
          if (names.isRefunded(account)) Purpose(name, account: account),
      ],
      owners: [
        for (final (:account, :name) in names.categories)
          if (isOwnersMoney(account)) Purpose(name, account: account),
      ],
      accounts: [
        for (final account in ownAccounts(now.ledger)) Purpose(names.of(account), account: account),
        for (final (:account, :name) in banks.waiting) Purpose(name, account: account),
      ],
      banks: banks,
    );
  }();
  static final _purposes = Expando<Purposes>();

  final List<Purpose> spending, income;

  /// The part of [income] that a business can have given back to a customer.
  final List<Purpose> refunded;

  /// What the owner of a business put in it or took out.
  final List<Purpose> owners;

  /// Those of [owners] that money which went out or came in is mostly for, and what is owed to the owner.
  List<Purpose> ownersFor({required bool isOut}) => [
    ...owners.where((purpose) => purpose.account == (isOut ? paidToOwner : putInByOwner)),
    if (owners.isNotEmpty) ...accounts.where((purpose) => purpose.account == loanFromOwner),
  ];

  /// Every category that money can be for.
  List<Purpose> categories({required bool isOut}) => [
    if (!isOut) ...income,
    ...spending,
    if (isOut) ...refunded,
    ...owners,
  ];

  /// A person's own accounts, which money can move to and from. Those at banks whose files aren't in
  /// yet come last.
  final List<Purpose> accounts;
  final Banks? _banks;

  /// Those that a person finds by typing, and then an account at a bank that has no file here, and a new
  /// category of that name if there is none. If the person [wantsAccount], the bank can be any.
  List<Purpose> matching(String typed, {required bool isOut, bool wantsAccount = false}) {
    final all = [...categories(isOut: isOut), ...accounts];
    final made = newNameFrom(typed, all.map((purpose) => purpose.name));
    return [
      ...foundBy(typed, all, (purpose) => purpose.name),
      for (final (:account, :name)
          in _banks?.matching(typed, takesAny: wantsAccount) ?? const <Category>[])
        if (!accounts.any((own) => own.name.toLowerCase() == name.toLowerCase()))
          Purpose(name, account: account, isToAdd: true),
      if (made != null) Purpose.made(made),
    ];
  }
}

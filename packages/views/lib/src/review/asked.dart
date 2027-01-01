import 'package:ledger/ledger.dart' show Day, MatchKind;

import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/words.dart';
import 'alike.dart';
import 'seen.dart';

/// Something in the list of questions. All texts are worked out from what is in it, so that they
/// are right again at once when a part of it was answered.
sealed class Asked {
  const Asked();

  /// Which question it is, for `ReviewPlace.entryId`: the id of an entry it is about, or a word for
  /// one about many different entries.
  String get id;

  /// The entries that an answer is about.
  Iterable<String> get entryIds;

  /// What is left once [answered] entries have an answer. Null if that is nothing.
  Asked? without(Set<String> answered);

  /// Its two lines in the list.
  String get title;
  String get subtitle;

  /// The question itself, and what a person needs to know to answer it.
  String get question;
  String get explanation;
}

/// What is proposed as an answer.
class Proposal {
  const Proposal(
    this.purpose, {
    this.isSure = false,
    this.hasNumber = false,
    this.last,
    this.like,
    this.service,
    this.by,
  });
  final Purpose purpose;

  /// The AI app that suggested it. Null if the app itself proposes it, from what is below.
  final String? by;

  /// Whether the person chose it for the same before, or the bank's text has the number of the loan
  /// that was paid.
  final bool isSure;

  /// Whether the bank's text has the number of the loan or the card that was paid.
  final bool hasNumber;

  /// The day of the row that they chose it for. Null if they never did.
  final Day? last;

  /// Who that was, if it was somebody else.
  final String? like;

  /// The service that was paid, if the text doesn't say for which shop.
  final String? service;

  /// Whether it is only from the text.
  bool get isGuess => last == null && !isSure && by == null;

  /// What it goes by, without a full stop. [near] is the day of what it is proposed for.
  String _by(Day near) => switch (last) {
    final last? =>
      'You filed ${like == null ? 'the same' : '“${_short(like!)}”'} under ${purpose.name} on '
          '${dayNear(last, near)}',
    null when hasNumber || isSure => 'The bank’s text has the number of ${purpose.name}',
    null => 'This looks like ${purpose.name}',
  };

  String get _mayBeAnother => '$service takes payments for many shops, so this may be another one.';
}

/// What a person says that a row was for, instead of what was proposed for it. Nothing is filed yet.
typedef Instead = ({Purpose proposed, Purpose purpose});

/// What was the money for? About one row, or several that are alike.
class AskedFor extends Asked {
  const AskedFor(
    this.key,
    this.rows, {
    this.proposal,
    this.changedTo,
    this.isFee = false,
    this.elsewhere = 0,
    this.saysWhen = false,
    this.mayBeOwners = false,
  });
  final AlikeKey key;

  /// Newest first.
  final List<SeenRow> rows;
  final Proposal? proposal;

  /// What the person wants instead of the [proposal], while it is asked together with others.
  final Purpose? changedTo;

  /// What it is filed under if all of it is right.
  Purpose? get purpose => changedTo ?? proposal?.purpose;

  /// Whether it is only about what didn't arrive of a transfer, or arrived in addition.
  final bool isFee;

  /// How many rows of other months are like these.
  final int elsewhere;

  /// Whether the list says which months it is about, because it has the questions of all of them.
  final bool saysWhen;

  /// Whether a large part of what came in is about these, so that the owner of the business can have put
  /// it in.
  final bool mayBeOwners;

  SeenRow get newest => rows.first;
  bool get isOut => key.isOut;

  /// Where the rows are, as the ledger calls it. It can be more than one account if this is about all
  /// months.
  Set<String> get accounts => {for (final row in rows) row.ledgerAccount};

  @override
  String get id => newest.entryId;
  @override
  Iterable<String> get entryIds => rows.map((row) => row.entryId);

  @override
  AskedFor? without(Set<String> answered) {
    final left = [
      for (final row in rows)
        if (!answered.contains(row.entryId)) row,
    ];
    if (left.isEmpty) return null;
    if (left.length == rows.length) return this;
    return _with(left, changedTo);
  }

  AskedFor _with(List<SeenRow> rows, Purpose? changedTo) => AskedFor(
    key,
    rows,
    proposal: proposal,
    changedTo: changedTo,
    isFee: isFee,
    elsewhere: elsewhere,
    saysWhen: saysWhen,
    mayBeOwners: mayBeOwners,
  );

  /// With what the person wants instead for any of the rows, unless something else is proposed by now.
  AskedFor changedBy(Map<String, Instead> changes) {
    for (final id in entryIds) {
      if (changes[id] case final change? when change.proposed == proposal?.purpose) {
        return _with(rows, change.purpose);
      }
    }
    return this;
  }

  /// All rows together.
  Money get total => Money(
    rows.map((row) => row.money.amount).reduce((sum, amount) => sum + amount),
    newest.money.currency,
  );
  Money get _size => isOut ? total.negated : total;

  @override
  String get title {
    if (isFee) return '${newest.size} ${isOut ? 'didn’t arrive' : 'too much arrived'}';
    final typed = {for (final row in rows) ?row.typed};
    return [
      name,
      if (typed.isNotEmpty) listedUpTo(3, [for (final text in typed) '“${hideAmountsIn(text)}”']),
    ].join(', ');
  }

  /// Who was paid or who paid, for all rows.
  String get name {
    final names = {for (final row in rows) row.name};
    if (names.length == 1) return names.single;
    if (newest.fee case final fee?) return fee;
    // A bank can cut names off. The words with numbers in them are left out, unless all have them.
    final longest = names.reduce((a, b) => b.length > a.length ? b : a);
    final words = [
      for (final word in longest.split(' '))
        if (!word.contains(_digit) || names.every((name) => name.contains(word))) word,
    ];
    return words.isEmpty ? longest : words.join(' ');
  }

  static final _digit = RegExp(r'\d');

  @override
  String get subtitle => [
    if (rows.length > 1) counted(rows.length, 'time'),
    '${rows.length == 1 ? newest.size : _size}',
    saysWhen ? _months : newest.account,
  ].join(', ');

  /// `Nov 2030`, or `Mar 2029 to Nov 2030`.
  String get _months => {
    for (final row in [rows.last, newest]) '${row.day.month.short} ${row.day.month.year}',
  }.join(' to ');

  @override
  String get question {
    final what = _short(name);
    return switch (rows.length) {
      _ when isFee => 'What was the ${newest.size} for?',
      _ when !isOut => 'What was the money from “$what”?',
      1 => 'What was “$what” for?',
      _ => 'What were these from “$what” for?',
    };
  }

  @override
  String get explanation {
    if (isFee) {
      return isOut
          ? 'This much less arrived than left ${newest.account}. That is usually a fee.'
          : 'This much more arrived in ${newest.account} than left the other account.';
    }
    final isOne = rows.length == 1;
    return switch (proposal) {
      final proposal? => switch (proposal) {
        Proposal(:final by?) =>
          '$by suggests ${proposal.purpose.name}. Nothing is filed until you say so.',
        Proposal(isSure: true, last: _?) => '${proposal._by(newest.day)}.',
        Proposal(isSure: true) =>
          '${proposal._by(newest.day)}, so ${isOne ? 'this went' : 'these went'} towards what you '
              'owe there.',
        Proposal(hasNumber: true) =>
          '${proposal._by(newest.day)}, so ${isOne ? 'this' : 'these'} most likely paid what you '
              'owed there.',
        Proposal(last: _?, service: _?) => '${proposal._by(newest.day)}. ${proposal._mayBeAnother}',
        Proposal(last: _?) => '${proposal._by(newest.day)}, but this may differ.',
        _ =>
          '${proposal._by(newest.day)}. That is only a guess, because you haven’t filed anything '
              'like it yet.',
      },
      null when mayBeOwners =>
        '${isOne ? 'It counts' : 'They count'} as income until you say what ${isOne ? 'it was' : 'they were'}. '
            'If an owner put ${isOne ? 'it' : 'them'} in or lent ${isOne ? 'it' : 'them'} to the business, '
            '${isOne ? 'it isn’t' : 'they aren’t'} income.',
      null when isOne => 'Your answer will be proposed for others like it.',
      null =>
        'One answer is for all ${rows.length}$_reach, and will be proposed for others like them.',
    };
  }

  /// In how many accounts the rows are and when they are from, if that is more than one account or
  /// month, because one answer then reaches far.
  String get _reach {
    final last = newest.day, first = rows.last.day, count = accounts.length;
    return [
      if (count > 1) ' in ${counted(count, 'account')}',
      if (first.month != last.month) ', from ${first.full} to ${last.full}',
    ].join();
  }

  /// The order in the list, where one is asked by itself.
  static int compare(AskedFor a, AskedFor b) {
    final bySize = b.rows.length.compareTo(a.rows.length);
    if (bySize != 0) return bySize;
    final byDay = b.newest.day.compareTo(a.newest.day);
    return byDay != 0 ? byDay : a.id.compareTo(b.id);
  }
}

/// Is everything that is proposed right? About many different rows, for one answer.
class AskedAll extends Asked {
  const AskedAll(this.parts, {required this.isSure, this.by});

  /// The largest first. Each has a proposal.
  final List<AskedFor> parts;

  /// Whether a person always chose the same before, or these are only guesses. A payment with the
  /// number of a loan is sure too.
  final bool isSure;

  /// The AI app that suggested all of them. Null if the app itself proposes them.
  final String? by;
  bool get _isAsBefore => isSure && parts.every((part) => part.proposal!.last != null);

  static const sureId = 'sure', guessedId = 'guessed';

  @override
  String get id => switch (by) {
    final by? => 'by $by',
    null => isSure ? sureId : guessedId,
  };
  @override
  Iterable<String> get entryIds => parts.expand((part) => part.entryIds);
  int get count => parts.fold(0, (sum, part) => sum + part.rows.length);

  /// The answer that all of it is right.
  String get answer => switch (count) {
    1 => 'Yes, file it',
    2 => 'Yes, file both',
    _ => 'Yes, file all $count',
  };

  /// How many of the rows the person changed.
  int get changed =>
      parts.fold(0, (sum, part) => part.changedTo == null ? sum : sum + part.rows.length);

  @override
  AskedAll? without(Set<String> answered) {
    final left = [for (final part in parts) ?part.without(answered)];
    return left.isEmpty ? null : AskedAll(left, isSure: isSure, by: by);
  }

  @override
  String get title => switch (isSure) {
    _ when by != null => 'Suggested by $by',
    true when _isAsBefore => 'The same as before',
    true => 'Nearly certain',
    false => 'Guesses',
  };
  @override
  String get subtitle => counted(count, 'transaction');
  @override
  String get question => switch (isSure) {
    _ when changed > 0 => count == 1 ? 'Is this right now?' : 'Are these $count right now?',
    _ when by != null => count == 1 ? 'Is this right?' : 'Are these $count right?',
    true when _isAsBefore => 'Are these $count the same as before?',
    true => 'Are these $count right?',
    false => 'Are these $count guesses right?',
  };

  /// Whether nothing but the text tells what any of them was for.
  bool get _isTextOnly =>
      parts.every((part) => part.proposal!.isGuess && !part.proposal!.hasNumber);

  /// What the proposal for one of [parts] goes by, unless the person changed it. Null if [explanation] says that already.
  String? reasonFor(AskedFor part) {
    if (part.changedTo != null) return null;
    final proposal = part.proposal!, near = part.newest.day;
    return switch (proposal) {
      Proposal(by: _?) || Proposal(isSure: true, last: _?) => null,
      Proposal(last: _?, service: _?) => '${proposal._by(near)}. ${proposal._mayBeAnother}',
      Proposal(last: _?) || Proposal(hasNumber: true) => '${proposal._by(near)}.',
      _ when _isTextOnly => null,
      _ => '${proposal._by(near)}, by the text alone.',
    };
  }

  @override
  String get explanation => changed > 0
      ? '${_whatChanged()} Nothing is filed until you say so.'
      : by != null
      ? '$by suggested them, and nothing is filed until you say so. Change what is wrong, then file '
            'them together.'
      : isSure
      ? '${_isAsBefore ? 'You filed each of them this way last time.' : 'You filed them this way last time, or the bank’s text has the number of the loan they paid.'} '
            'If one is different now, change it, then file them together.'
      : '${_isTextOnly ? 'You haven’t filed anything like these yet, so they go by the text alone. ' : ''}'
            'Change what is wrong, then file them together.';

  /// How much the person changed, and what the rest goes by if [reasonFor] doesn't say it.
  String _whatChanged() {
    final left = count - changed, isOne = left == 1;
    final what = switch (changed) {
      _ when left == 0 => switch (count) {
        1 => 'You changed it.',
        2 => 'You changed both.',
        _ => 'You changed all $count.',
      },
      1 => 'You changed one.',
      final many => 'You changed $many of them.',
    };
    if (left == 0) return what;
    final others = isOne ? 'the other' : 'the others';
    if (isSure) {
      return '$what You filed $others this way last time'
          '${_isAsBefore ? '' : ', or the bank’s text has the number of the loan ${isOne ? 'it' : 'they'} paid'}.';
    }
    if (!_isTextOnly) return what;
    return '$what ${isOne ? 'The other goes' : 'The others go'} by the text alone.';
  }

  /// The parts by what is proposed, so that one that was changed stays where it is, with the most rows first.
  List<(Purpose purpose, List<AskedFor> parts)> get byPurpose {
    final found = <Purpose, List<AskedFor>>{};
    for (final part in parts) {
      (found[part.proposal!.purpose] ??= []).add(part);
    }
    int count(List<AskedFor> parts) => parts.fold(0, (sum, part) => sum + part.rows.length);
    return [for (final MapEntry(:key, :value) in found.entries) (key, value)]
      ..sort((a, b) => count(b.$2).compareTo(count(a.$2)));
  }
}

/// Which row is about the same money?
class AskedWhich extends Asked {
  const AskedWhich(this.kind, this.about, this.candidates);
  final MatchKind kind;
  final SeenRow about;

  /// By day.
  final List<SeenRow> candidates;

  @override
  String get id => about.entryId;
  @override
  Iterable<String> get entryIds => [about.entryId];
  @override
  AskedWhich? without(Set<String> answered) => answered.contains(id) ? null : this;

  /// Whether it is about the two sides of a transfer.
  bool get isTransfer => kind == MatchKind.transfer;
  bool get _isOnly => candidates.length == 1;

  /// Money that was changed into another currency, or from one.
  bool get _isChanged =>
      isTransfer && candidates.every((c) => c.money.currency != about.money.currency);

  /// The one that is most likely: nearest in time.
  int get nearest {
    var best = 0;
    int daysTo(int i) => candidates[i].day.start.difference(about.day.start).inDays.abs();
    for (var i = 1; i < candidates.length; i++) {
      if (daysTo(i) < daysTo(best)) best = i;
    }
    return best;
  }

  /// What to call each of [candidates], and the answer that it is none of them.
  List<String> get answers {
    if (_isOnly) return ['Yes, the same', 'No'];
    final days = {for (final c in candidates) c.day}, seen = <Day, int>{};
    final what = isTransfer ? (about.isOut ? ' deposit' : ' payment') : '';
    return [
      for (final c in candidates)
        days.length == candidates.length
            ? '${c.day.short}$what'
            : '${c.day.short}$what, ${_place(seen[c.day] = (seen[c.day] ?? 0) + 1)}',
      candidates.length == 2 ? 'Neither' : 'None of these',
    ];
  }

  static String _place(int n) => const {1: 'first', 2: 'second', 3: 'third'}[n] ?? 'number $n';

  @override
  String get title => switch (kind) {
    MatchKind.typed when about.isAtBank => 'Did you enter this already?',
    MatchKind.typed => _isOnly ? 'Is it the one you entered?' : 'Which one did you enter?',
    _ when _isChanged => 'What was it changed ${about.isOut ? 'into' : 'from'}?',
    _ when _isOnly => 'Is it a transfer?',
    _ => 'Which ${about.isOut ? 'deposit' : 'payment'} is it?',
  };

  @override
  String get subtitle => '${about.size}, ${about.name}';

  @override
  String get question {
    final size = about.size, other = candidates.first.size;
    return switch (kind) {
      MatchKind.typed when about.isAtBank =>
        _isOnly
            ? 'Is this what you entered as “${_short(candidates.first.name)}”?'
            : 'Which of these did you enter for it?',
      MatchKind.typed =>
        _isOnly
            ? 'Is this the “${_short(about.name)}” you entered?'
            : 'Which one is the “${_short(about.name)}” you entered?',
      _ when _isChanged && _isOnly =>
        about.isOut ? 'Did your $size become $other?' : 'Was your $size changed from $other?',
      _ when _isChanged => 'What was your $size changed ${about.isOut ? 'into' : 'from'}?',
      _ when _isOnly =>
        about.isOut ? 'Did your $size arrive here?' : 'Did your $size come from here?',
      _ => 'Which ${about.isOut ? 'deposit' : 'payment'} is your $size?',
    };
  }

  @override
  String get explanation {
    final SeenRow(:account, :day, :size, :isOut) = about;
    if (kind == MatchKind.typed) {
      return about.isAtBank
          ? 'The bank shows it on ${day.long}. ${_isOnly ? 'You entered the same amount, too' : 'You entered the same amount ${_times(candidates.length)}'}. If it is the same, it should count once.'
          : 'You entered $size on ${day.long}, with $account. The bank shows '
                '${_isOnly ? 'the same amount' : 'that amount ${_times(candidates.length)}'}. If it is the same, it should count once.';
    }
    final places = {for (final c in candidates) c.account}, only = candidates.first;
    final where = places.length == 1 ? places.single : 'your other accounts';
    final went = isOut ? 'It left $account on ${day.long}.' : 'It reached $account on ${day.long}.';
    final verb = isOut ? 'reached' : 'left';
    if (_isOnly) {
      final days = daysFrom(day, only.day);
      return '$went ${only.size} $verb $where ${days == 'the same day' ? 'on $days' : days}. '
          'If it is the same money, it isn’t spending.';
    }
    final sizes = {for (final c in candidates) c.size};
    final what = isOut ? 'deposits' : 'payments';
    return '$went ${_number(candidates.length)} $what${sizes.length == 1 ? ' of ${sizes.single}' : ''} '
        '$verb $where around then, so only you can tell.';
  }
}

/// The start of a text that is long. All of it is shown below the question.
String _short(String text) {
  if (text.length <= 60) return text;
  final end = text.lastIndexOf(' ', 56);
  return '${text.substring(0, end < 30 ? 56 : end)}…';
}

String _times(int count) => count == 2 ? 'twice' : '$count times';

String _number(int count) =>
    const {2: 'Two', 3: 'Three', 4: 'Four', 5: 'Five', 6: 'Six'}[count] ?? '$count';

/// Two entries that were found to be about the same money, without asking.
class MatchedPair {
  const MatchedPair({
    required this.id,
    required this.first,
    required this.other,
    required this.kind,
    required this.isCard,
    required this.why,
  });

  /// Of one of the two, which no question is about.
  final String id;

  /// Where money left and where it arrived, or the bank's row and what the person entered.
  final SeenRow first, other;
  final MatchKind kind;

  /// Whether it paid what was owed on a card.
  final bool isCard;

  /// What it was found by, in a sentence.
  final String why;

  bool get isTransfer => kind == MatchKind.transfer;
  bool get _isChanged => first.money.currency != other.money.currency;

  String get title => switch (kind) {
    MatchKind.typed => 'You entered it, too',
    _ when _isChanged => 'Changed money',
    _ => isCard ? 'Card payment' : 'Transfer',
  };

  String get subtitle => switch (kind) {
    MatchKind.typed => '${first.size}, ${other.name}',
    _ when _isChanged => '${first.size} to ${other.size}',
    _ => '${first.size}, ${first.account} to ${other.account}',
  };

  String get question => switch (kind) {
    MatchKind.typed => 'One payment, entered by you and shown by the bank',
    _ when _isChanged => '${first.size} became ${other.size}',
    _ => _betweenPeople ?? 'One ${isCard ? 'payment' : 'transfer'}, seen from both sides',
  };

  /// Who gave money to whom, if that is what happened for certain.
  String? get _betweenPeople {
    final from = first.owners, to = other.owners;
    if (isCard || !isTransfer || first.size != other.size || from.isEmpty || to.isEmpty) {
      return null;
    }
    if (from.length == to.length && from.every(to.contains)) {
      return '${first.size} moved between ${listed(from)}’s accounts';
    }
    // Who shares one of the accounts didn't give anything away.
    return from.any(to.contains)
        ? null
        : '${first.size} went from ${listed(from)} to ${listed(to)}';
  }

  /// Whether the number is marked that shows why the two belong together.
  bool get isProven => first.proof != null || other.proof != null;

  /// What there is to do about it.
  String get toDo =>
      'Nothing to do if this is right. If you separate them, they count as two, and you may be asked '
      'what each was for.';

  String get explanation => isTransfer
      ? '$why It’s recorded once, so it doesn’t count as spending.'
      : '$why It’s recorded once.';
}

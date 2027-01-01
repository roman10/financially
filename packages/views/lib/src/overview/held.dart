import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';

import '../ledger/now.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/names.dart' show isOwnersMoney;
import '../shared/cover.dart';
import '../shared/whose.dart';

/// An account, and one of the things in it.
typedef PileKey = (String account, String unit);

/// What one transaction put in an account that holds money, or took out of it.
class Move {
  const Move(this.account, this.unit, this.number, {required this.owner, required this.isOpening});
  final String account, unit;
  final Decimal number;

  /// The account that says whose it is: this one, or for what is in transit the one that sent it.
  final String owner;

  /// Whether it is what the account held when its first file starts. It held that before too, as far
  /// as anybody knows. Otherwise the file would look like money that came in.
  final bool isOpening;
}

/// A transaction with its [moves].
class Moved {
  const Moved._(this.booked, this.day, this.moves);
  final BookedTransaction booked;

  /// Since when it counts. That is the day of the transaction, unless it is the first that says what
  /// isn't due yet: that was so since the thing was bought, however much later somebody says it.
  final Day day;
  final List<Move> moves;

  static final _known = Expando<List<Moved>>();

  /// Every one in the ledger, by [day]. Whatever counts money counts these, so that no two
  /// numbers disagree about what an opening is or whose the money on its way is.
  static List<Moved> allOf(LedgerNow now) => _known[now] ??= _read(now);

  static List<Moved> _read(LedgerNow now) {
    final senders = _sendersIn(now.ledger), seen = <PileKey>{}, bought = _boughtIn(now);
    // What is on its way, in a ledger that doesn't link the two transactions of a transfer.
    final sent = <({String unit, Decimal number, String owner})>[];
    final linked = {for (final transfer in now.ledger.transfers) transfer.from};
    String ownerOf(BookedTransaction booked, BookedPosting posting) {
      if (posting.account != inTransit) return posting.account;
      final BookedPosting(currency: unit, :number) = posting;
      if (senders[booked.entry.id] case final sender?) return sender;
      final at = sent.indexWhere((one) => one.unit == unit && one.number == -number);
      if (at >= 0) return sent.removeAt(at).owner;
      final owner = _senderOf(booked.postings.map((p) => (p.account, p.number)));
      if (!linked.contains(booked.entry.id)) sent.add((unit: unit, number: number, owner: owner));
      return owner;
    }

    Moved moved(BookedTransaction booked) {
      final postings = booked.postings, isStart = isFromEquity(booked);
      final isFirst = !postings.any((p) => seen.contains((p.account, p.currency)));
      final moves = [
        for (final posting in postings)
          if (isOwned(posting.account))
            Move(
              posting.account,
              posting.currency,
              posting.number,
              owner: ownerOf(booked, posting),
              // Nothing was agreed on before the thing was bought.
              isOpening:
                  seen.add((posting.account, posting.currency)) &&
                  isStart &&
                  !bought.containsKey(posting.account),
            ),
      ];
      final since = isStart && isFirst && postings.length == 2 && moves.length == 1
          ? bought[moves.single.account]
          : null;
      final isEarlier = since != null && since.compareTo(booked.day) < 0;
      return Moved._(booked, isEarlier ? since : booked.day, moves);
    }

    final all = [for (final booked in now.ledger.book.transactions) moved(booked)];
    if (bought.isEmpty) return all;
    final sorted = all.indexed.toList()
      ..sort((a, b) {
        final byDay = a.$2.day.compareTo(b.$2.day);
        return byDay != 0 ? byDay : a.$1 - b.$1;
      });
    return [for (final (_, one) in sorted) one];
  }

  /// When the thing was bought that isn't paid for yet, by the account of what isn't due. Those of
  /// things that were there already when the ledger starts aren't in it.
  static Map<String, Day> _boughtIn(LedgerNow now) {
    final LedgerNow(:paysFor, :ledger) = now;
    final things = {for (final debt in paysFor.notDue) ?paysFor.thingOf(debt)};
    if (things.isEmpty) return const {};
    final first = <String, BookedTransaction>{};
    for (final booked in ledger.book.transactions) {
      for (final BookedPosting(:account) in booked.postings) {
        if (things.contains(account)) first[account] ??= booked;
      }
    }
    return {
      for (final debt in paysFor.notDue)
        if (first[paysFor.thingOf(debt)] case final booked? when !isFromEquity(booked))
          debt: booked.day,
    };
  }

  /// Whether it says what was there, and not what happened. What is lost by rounding a cost says
  /// nothing about that, and what the owner of a business put in or took out did happen.
  static bool isFromEquity(BookedTransaction booked) => booked.postings.any(
    (p) => p.account.startsWith('Equity:') && p.account != rounding && !isOwnersMoney(p.account),
  );

  /// The account that sent what arrives by each transaction, by the id of that.
  static Map<String, String> _sendersIn(Ledger ledger) => {
    for (final Transfer(:from, :to) in ledger.transfers)
      if (ledger.entry(from) case Transaction(:final postings))
        to: _senderOf(postings.map((p) => (p.account, p.number ?? Decimal.zero))),
  };

  /// Where the money left, or else the first account that isn't on the way itself.
  static String _senderOf(Iterable<(String, Decimal)> postings) {
    final own = postings.where((p) => isOwned(p.$1) && p.$1 != inTransit);
    final left = own.where((p) => p.$2.isNegative).firstOrNull ?? own.firstOrNull;
    return left?.$1 ?? inTransit;
  }
}

/// How much of everything was held at the end of each of some months.
class Held {
  factory Held.of(LedgerNow now, List<Month> months) {
    final ends = [for (final month in months) month.last];
    final held = <PileKey, List<Decimal>>{}, units = <String>{};
    final sent = <PileKey, List<Decimal>>{};
    final openings = <PileKey, int>{};
    final last = ends.last;
    var month = 0;
    for (final Moved(:booked, :day, :moves) in Moved.allOf(now)) {
      if (day.compareTo(last) > 0) break;
      for (final BookedPosting(:currency, :lot) in booked.postings) {
        if (now.prices.assets.isOwnedThing(currency, lot)) units.add(currency);
      }
      while (ends[month].compareTo(day) < 0) {
        month++;
      }
      for (final Move(:account, :unit, :number, :owner, :isOpening) in moves) {
        if (isOpening) openings[(account, unit)] = month;
        // For now only what this month brings.
        final changes = held[(account, unit)] ??= List.filled(ends.length, Decimal.zero);
        changes[isOpening ? 0 : month] += number;
        if (account == inTransit) {
          final sums = sent[(owner, unit)] ??= List.filled(ends.length, Decimal.zero);
          sums[isOpening ? 0 : month] += number;
        }
      }
    }
    for (final amounts in [...held.values, ...sent.values]) {
      for (var i = 1; i < amounts.length; i++) {
        amounts[i] += amounts[i - 1];
      }
    }
    return Held._(held, sent, openings, units);
  }

  const Held._(this._held, this._sent, this._openings, this._units);

  final Map<PileKey, List<Decimal>> _held;

  /// What is in transit, by the account that it left. Until it arrives it belongs to whoever sent
  /// it.
  final Map<PileKey, List<Decimal>> _sent;

  /// The index of the month that the first file of something starts in.
  final Map<PileKey, int> _openings;

  /// What isn't money: shares, funds and the like.
  final Set<String> _units;

  bool isUnits(String unit) => _units.contains(unit);
  Iterable<PileKey> get keys => _held.keys;

  /// At the end of the month with this [index]. Zero if there was none.
  Decimal of(PileKey key, int index) => _held[key]?[index] ?? Decimal.zero;

  /// What was in transit then, by the account that it left.
  Iterable<(String account, String unit, Decimal amount)> sentBefore(int index) => [
    for (final MapEntry(key: (account, unit), value: amounts) in _sent.entries)
      if (!amounts[index].isZero) (account, unit, amounts[index]),
  ];

  /// Whether the month with this [index] is before the first file, so that what was held then is
  /// only what that file starts with.
  bool isBeforeFiles(PileKey key, int index) => index < (_openings[key] ?? 0);

  /// Whether there was some at the end of any of the months, or of those from the index [from] until
  /// before [to].
  bool isEver(PileKey key, {int from = 0, int? to}) =>
      _held[key]?.getRange(from, to ?? _held[key]!.length).any((amount) => !amount.isZero) ?? false;
}

/// Something held at the end of a month, and what it was worth. [worth] and [quote] are null if no
/// price leads to the main currency.
typedef Pile = ({String account, Money amount, bool isUnits, Money? worth, Quote? quote});

/// What an estimate is about.
typedef Guessed = ({Set<String> accounts, Set<String> units});

/// What people own and owe at the end of each of some months, in one currency.
class Wealth {
  Wealth(LedgerNow now, List<Month> months)
    : this._(now, months, Held.of(now, months), now.of(const Everyone()));
  Wealth._(this._now, this.months, this._held, this.belongings);
  final LedgerNow _now;
  final List<Month> months;
  final Held _held;

  /// Whose it is.
  final Belongings belongings;

  /// What of it belongs to [whose]. All that is worked out once for everyone.
  Wealth of(Whose whose) => within(_now.of(whose));
  Wealth within(Belongings belongings) => Wealth._(_now, months, _held, belongings);

  /// Whether any of the account is theirs. What is on its way has no owner of its own.
  bool has(String account) =>
      belongings.of(account) != null ||
      account == inTransit &&
          months.indexed.any((month) => at(month.$1).any((pile) => pile.account == inTransit));

  /// Money in accounts where nobody knows what they held before the first row, or that no file is about.
  late final Set<PileKey> unknown = unknownIn(_now);
  static Set<PileKey> unknownIn(LedgerNow now) => {
    for (final AccountCover(:needsBalance, :state) in now.cover.accounts)
      if (needsBalance) (state.name, state.currency),
    // What went there may be spent long since.
    for (final Moved(:moves) in Moved.allOf(now))
      for (final Move(:account, :unit) in moves)
        if (isElsewhere(account)) (account, unit),
  };

  bool isEver(PileKey key, {int from = 0, int? to}) => _held.isEver(key, from: from, to: to);

  /// What of the month with this [index] is only an estimate: accounts that no file is about yet, and
  /// things whose first price is from later. Null if that is too little of it to matter.
  Guessed? guessedAt(int index) {
    final end = months[index].last;
    final accounts = <String, Decimal>{}, units = <String, Decimal>{};
    var all = Decimal.zero, guessed = Decimal.zero;
    for (final Pile(:account, :amount, :worth, :quote) in at(index)) {
      if (worth == null) continue;
      final size = worth.amount.abs(), unit = amount.currency;
      all += size;
      final isBefore = _held.isBeforeFiles((account, unit), index);
      final isLater = quote!.steps.any((step) => step.day.compareTo(end) > 0);
      if (isBefore) accounts[account] = (accounts[account] ?? Decimal.zero) + size;
      if (isLater) units[unit] = (units[unit] ?? Decimal.zero) + size;
      if (isBefore || isLater) guessed += size;
    }
    // A forgotten account with a few dollars in it doesn't put years in doubt.
    bool matters(Decimal size) => !size.isZero && size * _hundred >= all;
    if (!matters(guessed)) return null;
    Set<String> most(Map<String, Decimal> of) => {
      for (final MapEntry(:key, value: size) in of.entries)
        if (matters(size)) key,
    };
    return (accounts: most(accounts), units: most(units));
  }

  /// Whether what was held at the end of the month with this [index] is only what its first file
  /// starts with.
  bool isBeforeFiles(PileKey key, int index) => _held.isBeforeFiles(key, index);

  /// Whether there was none at the end of the month with this [index], as far as is known.
  bool isNothing(PileKey key, int index) => _held.of(key, index).isZero && !unknown.contains(key);
  bool isUnits(String unit) => _held.isUnits(unit);
  Iterable<PileKey> get keys => _held.keys.where((key) => has(key.$1));

  /// What was held at the end of the month with this [index], without what is [unknown].
  List<Pile> at(int index) => _piles[index] ??= _pilesAt(index, months[index].last);
  late final _piles = List<List<Pile>?>.filled(months.length, null);
  List<Pile> _pilesAt(int index, Day on) => [
    for (final key in _held.keys)
      if (_held.of(key, index) case final amount when !amount.isZero && !unknown.contains(key))
        if (belongings.of(key.$1) case final share?)
          _pile(key, amount, on, share)
        else if (key.$1 == inTransit)
          ?_sent(key.$2, index, on),
  ];

  /// Their part of what is in transit.
  Pile? _sent(String unit, int index, Day on) {
    final piles = [
      for (final (from, of, amount) in _held.sentBefore(index))
        if (of == unit)
          if (belongings.of(from) case final share?) _pile((inTransit, unit), amount, on, share),
    ];
    if (piles.isEmpty) return null;
    final Pile(:account, :isUnits, :quote) = piles.first;
    return (
      account: account,
      amount: sumOf([for (final pile in piles) pile.amount], unit),
      isUnits: isUnits,
      worth: quote == null ? null : sumOf([for (final p in piles) ?p.worth], _now.mainCurrency),
      quote: quote,
    );
  }

  Pile _pile(PileKey key, Decimal amount, Day on, Share share) {
    final (account, unit) = key;
    final currency = _now.mainCurrency;
    final quote = _now.prices.of(unit, currency: currency, on: on);
    return (
      account: account,
      amount: share.ofMoney(_now.names.amount(amount, unit)),
      isUnits: isUnits(unit),
      worth: quote == null ? null : share.ofMoney(inCents(amount * quote.number, currency)),
      quote: quote,
    );
  }

  /// All of it together.
  Money totalAt(int index) => sumOf([for (final pile in at(index)) ?pile.worth], _now.mainCurrency);
}

/// An amount that was worked out, with no more digits than people pay in.
Money inCents(Decimal amount, String currency) =>
    Money(amount.scale > 2 ? amount.withScale(2) : amount, currency);

Money sumOf(Iterable<Money> amounts, String currency) =>
    Money(amounts.fold(Decimal.zero, (sum, money) => sum + money.amount), currency);

final _hundred = Decimal.parse('100');

import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';

import '../ledger/now.dart';
import '../review/review.dart';
import '../review/seen.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/names.dart';
import '../shared/words.dart';
import 'line.dart';
import 'own.dart';
import 'understood.dart';

/// What [text] means if it is about shares that came in or were sold, such as “10 acme at 20.50
/// dividend” or “sold 10 acme at 25 into kestrel”. Null if it isn't about shares.
///
/// Only investments that the ledger has already are known, with the account that they are in and the
/// currency of their price.
Understood? understandShares(String text, LedgerNow now, {required Day today}) {
  final all = KnownShares.of(now)._all;
  if (all.isEmpty) return null;
  final own = OwnAccounts.of(now);
  final LineWithPrice(:line, :price, currency: priceCurrency) = LineWithPrice.of(
    text,
    today: today,
    names: own.numbers,
  );
  final Line(:words, amount: number, :currency) = line;

  final hasShares = _takeOut(words, const {'share', 'shares'});
  var fitting = _takeNamed(words, all);
  if (fitting.isEmpty && !hasShares) return null;
  if (fitting.isEmpty) fitting = all.where((one) => one.isHeld).toList();
  if (fitting.isEmpty) return null;
  final isSale = _takeOut(words, const {'sold', 'sell', 'sale'}) || _minus.hasMatch(text);
  _takeOut(words, const {'bought', 'buy', 'of'});
  final isDividend = _takeOut(words, const {'dividend', 'dividends', 'reinvested'});

  Understood needs(String what) => Understood(text, what);
  // Where the shares are, and the account that paid for them or got the money.
  Own? holder, payer;
  while (holder == null || payer == null) {
    final found = own.atEndOf(words, orShares: true);
    if (found == null) break;
    final rest = words.sublist(0, words.length - found.length);
    final before = rest.lastOrNull?.toLowerCase();
    final holding = [
      for (final one in found.fitting)
        if (fitting.any((investment) => investment._held.containsKey(one.account))) one,
    ];
    // Shares that are sold leave their account, and the money goes into the other.
    final (ofMoney, ofShares) = isSale ? (intoWords, fromWords) : (fromWords, intoWords);
    // A dividend comes from the account that the shares are in.
    final isPayer =
        (isSale || !isDividend) &&
        !ofShares.contains(before) &&
        (ofMoney.contains(before) || holding.isEmpty);
    if ((isPayer ? payer : holder) != null) break;
    final can = isPayer ? found.fitting.where((one) => one.hasMoney).toList() : holding;
    if (can.isEmpty) {
      final name = found.fitting.first.name;
      return needs(switch (isPayer) {
        true when isSale => '$name can’t get the money for them.',
        true => '$name can’t pay for shares.',
        false => '$name has none of these shares.',
      });
    }
    if (can.length > 1) {
      return needs(OwnAccounts.whichOf((said: found.said, length: found.length, fitting: can)));
    }
    isPayer ? payer = can.single : holder = can.single;
    while (joiningWords.contains(rest.lastOrNull?.toLowerCase())) {
      rest.removeLast();
    }
    words
      ..clear()
      ..addAll(rest);
  }

  // “5 apple juice” isn't about shares of Apple.
  final isSure = hasShares || (price != null && number != null) || words.isEmpty;
  if (!isSure || (price == null && currency != null)) return null;

  final named = holder?.account;
  if (named != null) fitting = fitting.where((one) => one._held.containsKey(named)).toList();
  if (fitting.length > 1) {
    final names = [for (final one in fitting.take(3)) '“${one._short(all)}”'];
    return needs('Which shares? Add ${either(names)}.');
  }
  final KnownShare(:code, currency: known) = fitting.single;
  final example = '“10 ${fitting.single._short(all)} at 20.50”';
  if (number == null || currency != null) return needs('Type how many there were, as in $example.');
  if (price == null) {
    return needs('Type what one of them ${isSale ? 'was sold for' : 'cost'}, as in $example.');
  }
  if (number.isZero || price.isZero) return needs('Type numbers above zero.');
  final day = line.day ?? today;
  if (day.compareTo(today) > 0) return needs('${day.full} hasn’t come yet.');

  final pricedIn = known ?? now.mainCurrency, symbol = currencySymbols[pricedIn] ?? pricedIn;
  if (priceCurrency != null &&
      priceCurrency != pricedIn &&
      !(priceCurrency == r'$' && symbol.endsWith(r'$'))) {
    return needs('$code has its price in $symbol. Type it in that.');
  }

  final account = named ?? fitting.single._onlyAccount;
  if (account == null) {
    final names = either(fitting.single._held.keys.map(now.names.of).toList());
    return needs('Which account are they in? Add $names.');
  }
  if (isSale) {
    // Many brokers keep the money.
    payer ??= switch (own.of(account)) {
      final broker? when broker.hasMoney => broker,
      _ => null,
    };
    if (payer == null) {
      return needs('Which account got the money? Add it at the end, as in “into savings”.');
    }
    final most = fitting.single._mostToSell(account, day);
    if (most.compareTo(number) < 0) {
      final there = most.sign > 0 ? 'only ${Shares.textOf(most, code)}' : 'no $code';
      return needs('${now.names.of(account)} had $there to sell ${whenOf(day, today)}.');
    }
  }
  final purpose = switch (payer) {
    (:final account, :final name, words: _, others: _, hasMoney: _) => Purpose(
      name,
      account: account,
    ),
    null when isDividend => _dividends(now),
    null => purposeNamed(words.join(' '), Purposes.of(now).income),
  };
  if (purpose == null) {
    return needs('Add “dividend” if that paid for them, or the account that did.');
  }
  if (payer != null) {
    final held = own.currenciesOf(payer);
    if (held.isNotEmpty && !held.contains(pricedIn)) {
      final has = held.map((currency) => currencySymbols[currency] ?? currency).toList();
      return needs('${payer.name} is in ${listed(has)}, and $code has its price in $symbol.');
    }
  }

  final shares = Shares(number, code, price: Money(price, pricedIn)), cost = number * price;
  final title = [if (isDividend && !isSale) 'dividend', ...words].join(' ');
  final entry = NewEntry(
    title: title.isEmpty ? code : capital(title),
    day: day,
    // As a bank writes it.
    money: Money(cost.scale > 2 ? cost.withScale(2) : cost, pricedIn),
    account: Purpose(now.names.of(account), account: account),
    purpose: purpose,
    isOut: isSale,
    shares: shares,
  );
  final same = fitting.single._like(entry);
  if (isSale) {
    return Understood(
      text,
      [
        '${shares.text} sold at ${shares.price}, ${entry.money} in all.',
        'From ${entry.account.name} into ${purpose.account == cashAccount ? 'cash' : purpose.name},',
        '${whenOf(day, today)}.',
        if (same != null) 'The ledger has a sale of ${shares.text} on ${same.near(today)} already.',
      ].join(' '),
      entry,
    );
  }
  return Understood(
    text,
    [
      '${shares.text} at ${shares.price}, ${entry.money} in all.',
      payer == null ? 'Filed under ${purpose.name},' : 'Paid ${_with(purpose)},',
      'into ${entry.account.name}, ${whenOf(day, today)}.',
      if (same != null) 'The ledger has ${shares.text} from ${same.near(today)} already.',
    ].join(' '),
    entry,
  );
}

String _with(Purpose own) => own.account == cashAccount ? 'in cash' : 'with ${own.name}';

final _minus = RegExp(r'(?<!\S)[-−]\d');

/// Takes those of [some] out of [words], and says whether there were any.
bool _takeOut(List<String> words, Set<String> some) {
  final before = words.length;
  words.removeWhere((word) => some.contains(word.toLowerCase()));
  return words.length < before;
}

/// Takes the first name of an investment out of [words]: its code, or the start of it, as “gsu” is
/// for GSU-CLASS-C. Gives all that it can be, and none if there is no such name.
List<KnownShare> _takeNamed(List<String> words, List<KnownShare> all) {
  for (var start = 0; start < words.length; start++) {
    for (var length = (words.length - start).clamp(0, 4); length > 0; length--) {
      final said = wordsOfName(words.skip(start).take(length).join(' ')).toList();
      if (said.isEmpty) continue;
      final fitting = all.where((one) => one._startsWith(said)).toList();
      if (fitting.isEmpty) continue;
      words.removeRange(start, start + length);
      final exact = fitting.where((one) => one._words.length == said.length).toList();
      return exact.isEmpty ? fitting : exact;
    }
  }
  return const [];
}

/// The category of that name, which is made if a person has none.
Purpose? _dividends(LedgerNow now) {
  final account = now.names.accountFor('Dividends', isIncome: true)!;
  return Purpose(now.names.of(account), account: account);
}

/// The names that can be typed for everything that a person has, or had, and that isn't money.
class KnownShares {
  factory KnownShares.of(LedgerNow now) =>
      _known[now] ??= KnownShares._(now.ledger.book, now.prices.assets);
  KnownShares._(Book book, Assets assets) {
    final byCode = <String, KnownShare>{};
    for (final BookedTransaction(:entry, :day, :postings) in book.transactions) {
      // Such as before a split. Then nothing new came.
      final left = {
        for (final posting in postings)
          if (posting.lot != null && posting.number.isNegative) posting.currency,
      };
      final came = {
        for (final BookedPosting(:account, :currency, :number, :lot) in postings)
          if (lot != null && number.sign > 0) (account, currency),
      };
      final isMerger = eventIn(entry) == Merger.kind, sold = <(String, String), Decimal>{};
      for (final posting in postings) {
        final BookedPosting(:account, currency: code, :lot) = posting;
        if (!isOwned(account) || !assets.isOwnedThing(code, lot)) continue;
        final one = byCode[code] ?? KnownShare._(code);
        final isArrival = posting.number.sign > 0 && !left.contains(code);
        // Those that came in last are last.
        if (isArrival) byCode.remove(code);
        (byCode[code] = one)._add(
          day,
          posting,
          isArrival: isArrival,
          isExchange:
              left.contains(code) &&
              (came.contains((account, code)) || isMerger && posting.number.isNegative),
        );
        if (posting.number.isNegative && eventIn(entry) == null && !came.any((c) => c.$2 == code)) {
          sold[(account, code)] = (sold[(account, code)] ?? Decimal.zero) - posting.number;
        }
      }
      sold.forEach((key, number) => byCode[key.$2]!._sales.add((day, key.$1, number)));
    }
    _all = byCode.values.toList();
  }
  static final _known = Expando<KnownShares>();

  late final List<KnownShare> _all;

  /// How a line about shares looks, with those that came in last. Null if there are none.
  late final String? example = switch (_all.where((one) => one.isHeld).lastOrNull) {
    final one? => '“10 ${one._short(_all)} at 20.50 dividend”',
    null => null,
  };
}

/// What a transaction did to how many are in an account. It [isExchange] if they became others there,
/// as in a split, which the app works out from however many there are then.
typedef _Change = ({Day day, String account, Decimal number, bool isArrival, bool isExchange});

/// One of them.
class KnownShare {
  KnownShare._(this.code) : _words = wordsOfName(code).toList();
  final String code;
  final List<String> _words;

  /// What it had a price in the last time. Null if it never had one.
  String? currency;

  /// How many are in each account that ever had some.
  final _held = <String, Decimal>{};
  final _changes = <_Change>[];

  /// What each sale took out of an account, from however many lots.
  final _sales = <(Day, String account, Decimal number)>[];

  void _add(Day day, BookedPosting posting, {required bool isArrival, required bool isExchange}) {
    final BookedPosting(:account, :number, :lot, :priceCurrency) = posting;
    currency = priceCurrency ?? lot?.currency ?? currency;
    _held[account] = (_held[account] ?? Decimal.zero) + number;
    _changes.add((
      day: day,
      account: account,
      number: number,
      isArrival: isArrival,
      isExchange: isExchange,
    ));
  }

  bool get isHeld => _held.values.any((number) => number.sign > 0);

  /// The one that has some now, or else the one that had.
  String? get _onlyAccount {
    final now = [
      for (final MapEntry(key: account, value: number) in _held.entries)
        if (number.sign > 0) account,
    ];
    return (now.isEmpty ? _held.keys : now).singleOrNull;
  }

  bool _startsWith(List<String> said) =>
      said.length <= _words.length && said.indexed.every((word) => _words[word.$1] == word.$2);

  /// As few words of the code as tell it from [all] others.
  String _short(List<KnownShare> all) {
    for (var length = 1; length < _words.length; length++) {
      final start = _words.take(length).toList();
      if (all.where((one) => one._startsWith(start)).length == 1) return start.join(' ');
    }
    return _words.join(' ');
  }

  /// How many could be sold from [account] on [day], so that there are enough for everything after it
  /// too, until they became others.
  Decimal _mostToSell(String account, Day day) {
    var held = Decimal.zero;
    Decimal? least;
    for (final change in _changes) {
      if (change.account != account) continue;
      if (change.day.compareTo(day) > 0) {
        least ??= held;
        if (change.isExchange) break;
        held += change.number;
        if (held.compareTo(least) < 0) least = held;
      } else {
        held += change.number;
      }
    }
    return least ?? held;
  }

  /// The day that as many came into the same account, or left it if they were sold, if that is only a
  /// few days from [entry].
  Day? _like(NewEntry entry) {
    final NewEntry(:account, :shares, :isOut, :day) = entry;
    final all = isOut
        ? _sales
        : [
            for (final one in _changes)
              if (one.isArrival) (one.day, one.account, one.number),
          ];
    return all
        .where((one) => one.$2 == account.account && one.$3 == shares!.number)
        .where((one) => day.start.difference(one.$1.start).inDays.abs() <= _fewDays)
        .lastOrNull
        ?.$1;
  }

  static const _fewDays = 5;
}

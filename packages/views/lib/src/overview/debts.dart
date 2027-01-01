import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/days.dart';
import '../shared/message.dart';
import '../shared/money.dart';
import '../shared/names.dart';
import '../shared/opens.dart';
import '../shared/places.dart';
import '../shared/typed.dart';
import 'accounts.dart';
import 'held.dart';

/// The accounts with something that can be paid for bit by bit, such as a home or a car: what has a
/// price that only a person can say, and whatever a debt pays for already.
Set<String> thingsIn(LedgerNow now) {
  final assets = now.prices.assets;
  return {
    for (final Holding(:account, :currency, :lot) in now.ledger.book.holdings())
      if (account.startsWith('Assets:') &&
          assets.isOwnedThing(currency, lot) &&
          !assets[currency].kind.isTraded)
        account,
    for (final Open(:account) in now.ledger.entries.whereType<Open>())
      if (now.paysFor.debtsFor(account).isNotEmpty) account,
  };
}

/// What to say about an account that is paid for with debts, or that is one.
sealed class DebtsShown {
  const DebtsShown();
}

/// Something that can be paid for bit by bit.
class ThingShown extends DebtsShown {
  const ThingShown({
    required this.name,
    required this.lines,
    required this.notDue,
    required this.currency,
  });
  final String name;

  /// What it is worth, less each debt for it, and what is left. Empty if there is no debt.
  final List<ThingLine> lines;

  /// What isn't due yet. Null if nothing is.
  final Money? notDue;

  /// What it is paid for in.
  final String currency;
}

/// A line of a sum. [opens] is null for one that is about this account itself.
typedef ThingLine = ({String name, Money? amount, Place? opens});

/// Something that is owed.
class DebtShown extends DebtsShown {
  const DebtShown({
    required this.thing,
    required this.isNotDue,
    required this.canBeNotDue,
    required this.things,
  });

  /// What it pays for. Null if nobody has said.
  final Category? thing;
  final bool isNotDue;

  /// Not if a bank has lent it already.
  final bool canBeNotDue;

  /// What it can be for.
  final List<Category> things;
}

/// Null for an account that this says nothing about, such as one with money in it.
class DebtsQuery extends LedgerQuery<DebtsShown?> {
  const DebtsQuery(this.account, {required this.today});
  final String account;
  final Day today;
  @override
  Object? get given => (account, today);

  @override
  DebtsShown? answer(LedgerNow now) {
    if (openOf(now.ledger, account) == null) return null;
    if (account.startsWith('Liabilities:')) return _debt(now);
    return thingsIn(now).contains(account) ? _thing(now) : null;
  }

  DebtsShown? _debt(LedgerNow now) {
    final LedgerNow(:ledger, :names, :paysFor) = now;
    final bank = ledger.bankAccounts.where((state) => state.name == account).firstOrNull?.account;
    if (isCard(account, bank)) return null;
    final thing = paysFor.thingOf(account);
    final things = [for (final thing in thingsIn(now)) (account: thing, name: names.of(thing))]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (things.isEmpty) return null;
    return DebtShown(
      thing: thing == null ? null : (account: thing, name: names.of(thing)),
      isNotDue: paysFor.isNotDue(account),
      canBeNotDue: bank == null,
      things: things,
    );
  }

  ThingShown _thing(LedgerNow now) {
    final LedgerNow(:names, :paysFor, mainCurrency: main) = now;
    final balances = now.ledger.book.balances(on: today);

    /// Null if something in it has no price.
    Money? worthOf(String account) {
      var sum = Decimal.zero;
      for (final MapEntry(key: unit, value: number)
          in (balances[account] ?? const <String, Decimal>{}).entries) {
        final quote = now.prices.of(unit, currency: main, on: today);
        if (quote == null) return null;
        sum += inCents(number * quote.number, main).amount;
      }
      return Money(sum, main);
    }

    final debts = [
      for (final debt in paysFor.debtsFor(account))
        if (balances.containsKey(debt)) debt,
    ];
    final worth = worthOf(account), owed = [for (final debt in debts) worthOf(debt)];
    final all = [worth, ...owed], currency = _currencyOf(now, account);
    final notDue = _notDueFor(now, account, currency, on: today);
    return ThingShown(
      name: names.of(account),
      lines: debts.isEmpty
          ? const []
          : [
              (name: 'Worth', amount: worth, opens: null),
              for (final (i, debt) in debts.indexed)
                (
                  name: paysFor.isNotDue(debt) ? 'Not due yet' : names.of(debt),
                  amount: owed[i],
                  opens: AccountsPlace(account: debt),
                ),
              (
                name: 'Yours',
                amount: all.contains(null) ? null : sumOf(all.nonNulls, main),
                opens: null,
              ),
            ],
      notDue: notDue.isZero ? null : Money(notDue, currency),
      currency: currency,
    );
  }
}

/// How much of what is in [thing] wasn't due yet at the end of [on], in [currency].
Decimal _notDueFor(LedgerNow now, String thing, String currency, {required Day on}) {
  final balances = now.ledger.book.balances(on: on);
  return now.paysFor
      .debtsFor(thing)
      .where(now.paysFor.isNotDue)
      .fold(Decimal.zero, (sum, debt) => sum - (balances[debt]?[currency] ?? Decimal.zero));
}

/// What [thing] is paid for in: what isn't due yet is in, or else what it cost, or its newest price. The
/// main currency if nothing says.
String _currencyOf(LedgerNow now, String thing) {
  final LedgerNow(:ledger, :paysFor, :prices) = now;
  final balances = ledger.book.balances();
  final owed = [
    for (final debt in paysFor.debtsFor(thing).where(paysFor.isNotDue)) ...?balances[debt]?.keys,
  ];
  if (owed.isNotEmpty) return owed.first;
  final held = [
    for (final holding in ledger.book.holdings())
      if (holding.account == thing && prices.assets.isOwnedThing(holding.currency, holding.lot))
        holding,
  ];
  if (held.map((holding) => holding.lot).nonNulls.firstOrNull case final lot?) return lot.currency;
  final units = {for (final Holding(:currency) in held) currency};
  final quotes = ledger.entries.whereType<Price>().where((p) => units.contains(p.currency));
  return quotes.isEmpty
      ? now.mainCurrency
      : quotes.reduce((a, b) => b.day.compareTo(a.day) < 0 ? a : b).quote;
}

/// Whether [booked] only says how much in [account] isn't due yet. Nothing was paid with it.
bool saysNotDue(BookedTransaction booked, String account) => switch (booked.postings) {
  [final a, final b] =>
    a.account == account && b.account.startsWith('Equity:') ||
        b.account == account && a.account.startsWith('Equity:'),
  _ => false,
};

/// The entry that says that [number] more in [account] isn't due yet for [thing], which is a name, since
/// [day].
Transaction notDueEntry(
  String account, {
  required String? id,
  required Day day,
  required Decimal number,
  required String currency,
  required String thing,
}) => Transaction(
  Head(day, id: id),
  flag: '*',
  narration: 'Not due yet for $thing',
  postings: [
    Posting(account, number: -number, currency: currency),
    Posting(openingBalances, number: number, currency: currency),
  ],
);

/// How much [booked] adds to what is owed in [account], in [currency]. Null if it isn't about that.
Decimal? owedMoreBy(BookedTransaction booked, String account, String currency) {
  final numbers = [
    for (final posting in booked.postings)
      if (posting.account == account && posting.currency == currency) posting.number,
  ];
  return numbers.isEmpty ? null : -numbers.reduce((a, b) => a + b);
}

/// Says what a debt pays for, and whether it isn't due yet.
class SetDebt extends LedgerChange<Message> {
  const SetDebt(this.account, {required this.thing, this.isNotDue = false});
  final String account;

  /// The account of what it pays for. Null for nothing in particular.
  final String? thing;
  final bool isNotDue;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final LedgerNow(:ledger, :names) = now;
    final open = openOf(ledger, account);
    if (open == null) throw ArgumentError('Nothing has used this account yet.');
    if (thing case final thing? when !thingsIn(now).contains(thing)) {
      throw ArgumentError('${names.of(thing)} isn’t something that can be paid for.');
    }
    final batch = ledger.save('Said what ${names.of(account)} pays for', [
      openWithAll(open, {
        paysForKey: thing == null ? null : AccountValue(thing!),
        notDueKey: isNotDue ? const BoolValue(true) : null,
      }),
    ]);
    final what = thing == null ? 'nothing in particular' : names.of(thing!);
    return Message('Pays for $what${isNotDue ? ', not due yet' : ''}', undo: batch?.id);
  }
}

/// Says how much of what something costs isn't due yet, such as the stages of a home that is being
/// built. It is owed in an account of its own, which this adds if there is none.
class SetNotDue extends LedgerChange<Message> {
  const SetNotDue(this.thing, {required this.amount, required this.day, required this.today});

  /// The account of what it is for.
  final String thing;

  /// How much isn't due yet now, and since when that is so, as the person writes them. See [amountFrom]
  /// and [dayFrom].
  final String amount, day;
  final Day today;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final LedgerNow(:ledger, :names) = now;
    final wanted = amountFrom(amount), on = dayFrom(day), name = names.of(thing);
    if (wanted.isNegative) throw const FormatException('Type an amount that isn’t below zero.');
    if (on.compareTo(today) > 0) throw FormatException('${on.full} hasn’t come yet.');
    final currency = _currencyOf(now, thing), before = _accountIn(now, currency);
    final account = before ?? _newAccount(ledger);
    final mine = wanted - _inOthers(now, account, currency);
    if (mine.isNegative) {
      throw FormatException(
        '${Money(wanted - mine, currency).text} of it is somewhere else than in '
        '“${names.of(account)}”. Change it there.',
      );
    }

    // What was said for later days doesn't hold any more, or it would count in addition.
    final replaced = <BookedTransaction>[];
    var left = Decimal.zero, isUsed = false;
    for (final booked in ledger.book.transactions) {
      final more = owedMoreBy(booked, account, currency);
      if (more == null) continue;
      isUsed = true;
      if (booked.day.compareTo(on) >= 0 && saysNotDue(booked, account)) {
        replaced.add(booked);
      } else if (booked.day.compareTo(on) > 0) {
        throw FormatException(
          'That changed on ${booked.day.full}, so choose that day or a later one.',
        );
      } else {
        left += more;
      }
    }
    final number = mine - left, said = '${Money(wanted, currency).text} for $name isn’t due yet';
    final isSo = switch (replaced) {
      [] => number.isZero,
      [final one] => one.day == on && owedMoreBy(one, account, currency) == number,
      _ => false,
    };
    if (isSo) return Message(said);
    final ids = [for (final booked in replaced) booked.entry.id!];
    if (number.isZero) {
      final batch = ledger.delete(said, ids);
      ledger.settle();
      return Message(said, undo: batch?.id);
    }
    final batch = ledger.enter(
      said,
      notDueEntry(
        account,
        id: ids.firstOrNull ?? _idFor(ledger, account, isUsed ? on : null),
        day: on,
        number: number,
        currency: currency,
        thing: name,
      ),
      without: ids.skip(1),
      also: [
        if (before == null)
          Open(
            Head(
              on,
              id: IdMaker.of(['not due yet', 'open', account]),
              meta: {paysForKey: AccountValue(thing), notDueKey: const BoolValue(true)},
            ),
            account,
          ),
      ],
    );
    return Message(said, undo: batch.id);
  }

  /// The account that most of what isn't due yet for it is in. Null if there is none.
  String? _accountIn(LedgerNow now, String currency) {
    final LedgerNow(:ledger, :paysFor) = now;
    final closed = {for (final close in ledger.entries.whereType<Close>()) close.account};
    final balances = ledger.book.balances(on: today);
    Decimal owed(String account) => -(balances[account]?[currency] ?? Decimal.zero);
    final accounts = paysFor
        .debtsFor(thing)
        .where((debt) => paysFor.isNotDue(debt) && !closed.contains(debt));
    return accounts.isEmpty ? null : accounts.reduce((a, b) => owed(b) > owed(a) ? b : a);
  }

  /// What isn't due yet for it in other accounts than [account].
  Decimal _inOthers(LedgerNow now, String account, String currency) =>
      _notDueFor(now, thing, currency, on: today) +
      (now.ledger.book.balances(on: today)[account]?[currency] ?? Decimal.zero);

  /// The same on every device, so that it counts once if two of them say it before they sync. Null if
  /// something else has it.
  static String? _idFor(Ledger ledger, String account, Day? day) {
    final id = IdMaker.of(['not due yet', account, ?day?.iso]);
    return ledger.entry(id) == null ? id : null;
  }

  /// `Liabilities:Property:Bedok-Flat` for `Assets:Property:Bedok-Flat`.
  String _newAccount(Ledger ledger) {
    final account = 'Liabilities:${thing.substring('Assets:'.length)}';
    var free = account;
    for (var count = 2; openOf(ledger, free) != null; count++) {
      free = '$account-$count';
    }
    return free;
  }
}

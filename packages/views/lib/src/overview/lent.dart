import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/cover.dart';
import '../shared/days.dart';
import '../shared/message.dart';
import '../shared/money.dart';
import '../shared/names.dart';
import '../shared/opens.dart';
import '../shared/typed.dart';
import '../transactions/choices.dart';
import 'debts.dart';

/// The metadata of an entry whose amount the app worked out, and a person agreed to. No file shows it.
const workedOutKey = 'worked-out';

/// A loan of which more is owed than payments and interest explain. So the bank lent more, and nothing
/// says what for: money for the next stage of a home that is being built, for example, goes straight to
/// the developer.
typedef LoanRise = ({
  String account,
  String name,
  String currency,

  /// How much more is owed, and the first and last day on which it can have been lent.
  Decimal rise,
  Day from,
  Day to,

  /// How much was most likely lent, and when. The rest is interest.
  Decimal likely,
  Day day,

  /// What the bank can have paid, by account. What the loan pays for is first, if that is known.
  List<Category> choices,

  /// The account of the choice that it most likely was. Null if nothing says so.
  String? guess,
});

/// What [mismatch] says about the loan in [state], which is called [name]. Null if it isn't about a
/// loan that rose.
LoanRise? loanRise(LedgerNow now, BankAccountState state, Mismatch mismatch, String name) {
  final BalanceGap(:from, :to, :missing) = mismatch.gap;
  if (mismatch.isOneBalance || from == null) return null;
  final likely = now.ledger.likelyLentIn(mismatch.gap), last = to.addDays(-1);
  if (likely == null) return null;
  final choices = _paidWith(now, state, last);
  return (
    account: state.name,
    name: name,
    currency: state.currency,
    rise: -missing,
    from: from,
    to: last,
    likely: likely.amount,
    day: likely.day,
    choices: choices,
    guess: _guess(now, state, likely.amount, from: from, to: last),
  );
}

/// The account that a file shows [amount] coming into, or else what isn't due yet for what the loan pays
/// for. Null if there is no such account, or more than one.
String? _guess(
  LedgerNow now,
  BankAccountState loan,
  Decimal amount, {
  required Day from,
  required Day to,
}) {
  final arrivals = {
    for (final booked in _arrivals(now, amount, loan.currency, from: from, to: to))
      if (booked.postings.any((posting) => posting.account == incomeToReview))
        for (final BookedPosting(:account) in booked.postings)
          if (isOwned(account)) account,
  };
  if (arrivals.isNotEmpty) return arrivals.length == 1 ? arrivals.single : null;
  final paysFor = now.paysFor, thing = paysFor.thingOf(loan.name);
  if (thing == null) return null;
  final notDue = paysFor.debtsFor(thing).where((debt) => _isOwed(now, debt, loan.currency, on: to));
  final fitting = notDue.where(paysFor.isNotDue).toList();
  return fitting.length == 1 ? fitting.single : null;
}

/// Each time that [amount] came into an own account from outside, or into [into] if that is given.
Iterable<BookedTransaction> _arrivals(
  LedgerNow now,
  Decimal amount,
  String currency, {
  required Day from,
  required Day to,
  String? into,
}) => now.ledger.book.transactions.where(
  (booked) =>
      booked.day.compareTo(from) >= 0 &&
      booked.day.compareTo(to) <= 0 &&
      booked.postings.length == 2 &&
      booked.postings.any((p) => p.account.startsWith('Income:')) &&
      booked.postings.any(
        (p) =>
            isOwned(p.account) &&
            p.account == (into ?? p.account) &&
            p.currency == currency &&
            p.number == amount,
      ),
);

/// Whether anything was owed in [account] on that day, or is now.
bool _isOwed(LedgerNow now, String account, String currency, {required Day on}) {
  final book = now.ledger.book;
  return [
    book.balances(on: on),
    book.balances(),
  ].any((balances) => balances[account]?.containsKey(currency) ?? false);
}

List<Category> _paidWith(LedgerNow now, BankAccountState loan, Day on) {
  final LedgerNow(:ledger, :names, :paysFor) = now;
  final things = thingsIn(now);
  bool canBePaid(String account) {
    if (account == loan.name || things.contains(account)) return false;
    // All of it can be paid already.
    if (paysFor.isNotDue(account)) return _isOwed(now, account, loan.currency, on: on);
    final states = ledger.bankAccounts.where((state) => state.name == account);
    return states.isEmpty || states.any((s) => s.currency == loan.currency && !s.onlyTrades);
  }

  final thing = paysFor.thingOf(loan.name);
  int rank(Category own) => switch (own.account) {
    final account when !paysFor.isNotDue(account) => 2,
    final account when thing != null && paysFor.thingOf(account) == thing => 0,
    _ => 1,
  };
  return [
    ...[
      for (final account in ownAccounts(ledger))
        if (canBePaid(account)) (account: account, name: names.of(account)),
    ]..sort((a, b) {
      final byRank = rank(a) - rank(b);
      return byRank != 0 ? byRank : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    }),
    ...categoriesFor(now, isIncome: false),
  ];
}

/// Says what the bank paid when it lent more.
class SayLent extends LedgerChange<Message> {
  const SayLent(this.of, {required this.to, required this.amount, required this.day});
  final LoanRise of;

  /// The account of one of the choices.
  final String to;

  /// As the person writes them. See [amountFrom] and [dayFrom].
  final String amount, day;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final LedgerNow(:ledger, :names, :paysFor) = now;
    final LoanRise(account: loan, :name, :currency, :rise, :from, to: last, :likely) = of;
    final number = amountFrom(amount), on = dayFrom(day), text = Money(number, currency).text;
    if (number.sign <= 0) throw const FormatException('Type an amount above zero.');
    if (number > rise) {
      throw FormatException(
        'Only ${Money(rise, currency).text} more is owed, so it can’t be $text.',
      );
    }
    if (on.compareTo(from) < 0 || on.compareTo(last) > 0) {
      throw FormatException('It was between ${from.full} and ${last.full}, as the balances say.');
    }
    final isNotDue = paysFor.isNotDue(to), thing = paysFor.thingOf(isNotDue ? to : loan);
    final what = thing == null ? 'Lent by the bank' : 'Lent for ${names.of(thing)}';
    final arrivals = isOwned(to)
        ? _arrivals(now, number, currency, from: from, to: last, into: to).toList()
        : const <BookedTransaction>[];
    if (arrivals.isNotEmpty) {
      // The row is there already. It only has to say where the money came from.
      final row = arrivals.length == 1
          ? arrivals.single
          : arrivals.where((booked) => booked.day == on).singleOrNull;
      if (row == null) {
        throw FormatException(
          '$text came into ${names.of(to)} more than once. Type the day on which the bank paid it.',
        );
      }
      final batch = ledger.categorise({row.entry.id!: loan}, label: what);
      return Message('$text of $name went to ${names.of(to)}', undo: batch?.id);
    }

    final said = isNotDue ? _saidBefore(now, on, number) : null;
    if (isNotDue && said == null) {
      final left = _left(ledger, to, currency);
      if (number > left) {
        throw FormatException('Only ${Money(left, currency).text} is still to pay there.');
      }
    }
    final open = openOf(ledger, loan);
    final batch = ledger.enter(
      what,
      Transaction(
        Head(on, meta: {if (number == likely) workedOutKey: const BoolValue(true)}),
        flag: '*',
        narration: what,
        postings: [
          Posting(to, number: number, currency: currency),
          Posting(loan, number: -number, currency: currency),
        ],
      ),
      also: [
        ?said,
        // What it paid says what it is for.
        if (isNotDue && thing != null && paysFor.thingOf(loan) == null && open != null)
          openWithAll(open, {paysForKey: AccountValue(thing)}),
      ],
    );
    return Message(
      isNotDue && thing != null
          ? '$text lent for ${names.of(thing)}, '
                '${Money(_left(ledger, to, currency), currency).text} not due yet'
          : '$text of $name went to ${names.of(to)}',
      undo: batch.id,
    );
  }

  static Decimal _left(Ledger ledger, String account, String currency) =>
      -(ledger.book.balances()[account]?[currency] ?? Decimal.zero);

  /// What was said about how much isn't due yet if that was for a later day than [on]. Until the bank
  /// paid [number], it was more by that. Null if it was said for that day or before.
  Transaction? _saidBefore(LedgerNow now, Day on, Decimal number) {
    final booked = now.ledger.book.transactions.where(
      (booked) => owedMoreBy(booked, to, of.currency) != null,
    );
    final first = booked.firstOrNull;
    if (first == null || first.day.compareTo(on) <= 0) return null;
    final thing = now.names.of(now.paysFor.thingOf(to) ?? to);
    if (!saysNotDue(first, to)) {
      throw FormatException('Nothing was still to pay for $thing before ${first.day.full}.');
    }
    return notDueEntry(
      to,
      id: first.entry.id,
      day: on,
      number: owedMoreBy(first, to, of.currency)! + number,
      currency: of.currency,
      thing: thing,
    );
  }
}

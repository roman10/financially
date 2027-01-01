import '../book.dart';
import '../day.dart';
import '../decimal.dart';
import '../model.dart';
import '../pays_for.dart';
import 'loan_interest.dart';

// A bank can lend more on a loan that is there already: for the next stage of a home that is being
// built, or because somebody borrows more. If its statements only say what is owed, nothing tells but
// that. So the app says how much it most likely was, and a person says what it paid. What is left is
// the interest, as always.

/// How much a bank most likely lent, and on which day.
typedef LikelyLent = ({Decimal amount, Day day});

/// What the bank most likely lent in [gap], which is between two balances of a loan. Null if that isn't
/// why it is there: if less is owed than expected, or if interest explains it.
///
/// [entries] are those that [book] is of, and [isInterest] tells which of them the app worked out as
/// interest.
LikelyLent? likelyLent(
  BalanceGap gap, {
  required Book book,
  required Iterable<Entry> entries,
  required bool Function(String id) isInterest,
}) {
  if (gap.from == null || !gap.missing.isNegative) return null;
  final loan = _Loan(gap, book, entries.toList(), isInterest);
  if (interestIn(gap, owedDays: loan.owedDays) != null) return null;
  final amount = loan.lent;
  return (amount: amount, day: loan.dayOf(amount));
}

class _Loan {
  _Loan(this.gap, this.book, this.entries, this.isInterest);
  final BalanceGap gap;
  final Book book;
  final List<Entry> entries;
  final bool Function(String id) isInterest;

  /// The newest first.
  late final List<Balance> balances = [
    for (final entry in entries)
      if (entry case Balance(:final account, :final currency)
          when account == gap.account && currency == gap.currency)
        entry,
  ]..sort((a, b) => b.day.compareTo(a.day));

  /// What was owed in the gap as far as the ledger knows, times the days it was owed for.
  late final Decimal owedDays = _owedDays(
    -balances.firstWhere((balance) => balance.day == gap.from).number,
    gap.from!,
    gap.to,
  );

  Decimal _owedDays(Decimal owed, Day from, Day to) => owedDaysIn(
    book,
    owed: owed,
    isInterest: isInterest,
    account: gap.account,
    currency: gap.currency,
    from: from,
    to: to,
  );

  late final Decimal more = -gap.missing, _days = daysOwed(gap.from!, gap.to);

  Decimal get lent {
    final rate = _rateBefore;
    Decimal interest(Decimal owedDays, Decimal rate) => owedDays * rate / hundredYears;
    // The rate can have changed since, and nobody knows for how long the new money was owed.
    final least = rate == null || rate <= Decimal.one
        ? Decimal.zero
        : interest(owedDays, rate - Decimal.one);
    final most = interest(owedDays + more * _days, rate == null ? mostInAYear : rate + Decimal.one);
    for (final step in [
      // The stages of a home are parts of a hundred of its price.
      if (_price case final price?) price / _hundred,
      // People borrow round amounts.
      for (final round in [10000, 1000, 100]) Decimal(BigInt.from(round)),
    ]) {
      final lent = _whole((more - least) / step) * step;
      // Only if it is the only one that fits.
      if (lent.sign > 0 && lent >= more - most && lent - step < more - most) return _inCents(lent);
    }
    if (rate == null) return more;
    final lent = _whole(more - interest(owedDays, rate));
    return lent.sign > 0 ? lent : more;
  }

  /// The day on which the bank lent [amount] if the rest is interest as before: the more there is, the
  /// longer it was owed. The first day it can have been if nobody knows what the loan costs.
  Day dayOf(Decimal amount) {
    final rate = _rateBefore;
    if (rate == null || rate.sign <= 0) return gap.from!;
    final since = ((more - amount) * hundredYears - owedDays * rate) / (amount * rate);
    if (since >= _days) return gap.from!;
    // Rounded up, so that the interest isn't above that rate.
    return gap.to.addDays(since.sign <= 0 ? -1 : -(_whole(since).unscaled.toInt() + 1));
  }

  /// What a year of the loan cost, in percent, when the app last worked it out for a time in which
  /// nothing was lent. Null if it never has.
  late final Decimal? _rateBefore = _findRate();

  Decimal? _findRate() {
    final before = balances.where((balance) => balance.day.compareTo(gap.from!) <= 0).toList();
    for (var i = 0; i + 1 < before.length; i++) {
      final Balance(day: from, number: held) = before[i + 1];
      final to = before[i].day;
      if (!held.isNegative || from == to) continue;
      final owedDays = -held * daysOwed(from, to);
      if (_owedDays(-held, from, to) != owedDays) continue;
      for (final entry in entries) {
        if (entry is! Transaction || entry.day != to.addDays(-1)) continue;
        if (!isInterest(entry.id!)) continue;
        for (final Posting(:account, :number) in entry.postings) {
          if (account == gap.account && number != null) {
            return -number * hundredYears / owedDays;
          }
        }
      }
    }
    return null;
  }

  /// What the thing cost that the loan pays for. Null if that isn't known.
  Decimal? get _price {
    final thing = entries
        .whereType<Open>()
        .where((open) => open.account == gap.account)
        .map(paysForIn)
        .nonNulls
        .firstOrNull;
    if (thing == null) return null;
    final price = [
      for (final Holding(:account, :number, :lot) in book.holdings())
        if (account == thing && lot != null && lot.currency == gap.currency) number * lot.cost,
    ].fold(Decimal.zero, (sum, cost) => sum + cost);
    return price.sign > 0 ? price : null;
  }

  static final _hundred = Decimal(BigInt.from(100));

  static Decimal _inCents(Decimal amount) =>
      (amount.scale > 2 ? amount.withScale(2) : amount).trimmed;

  /// Without what is after the point.
  static Decimal _whole(Decimal amount) =>
      Decimal(amount.unscaled ~/ BigInt.from(10).pow(amount.scale));
}

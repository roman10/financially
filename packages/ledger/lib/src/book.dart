import 'booking/accounts.dart';
import 'booking/balances.dart';
import 'booking/booked.dart';
import 'booking/booker.dart';
import 'booking/inventory.dart';
import 'booking/problem_codes.dart';
import 'booking/rules.dart';
import 'booking/sorting.dart';
import 'day.dart';
import 'decimal.dart';
import 'model.dart';

export 'booking/booked.dart';
export 'booking/problem_codes.dart';

/// The worked-out state of a ledger: every amount filled in, every sale matched to its lots.
/// Derived from entries and never stored.
class Book {
  const Book._(this.transactions, this.problems, this.gaps);

  /// Works out [entries], in any order. Problems are collected, never thrown: a transaction that
  /// can't be booked is left out of [transactions] and reported.
  factory Book.of(Iterable<Entry> entries, {Iterable<Setting> settings = const []}) {
    final problems = <Problem>[];
    final rules = Rules(settings, problems);
    final ordered = stableSorted(entries, Entry.compare);

    final methods = <String, BookingMethod>{};
    for (final entry in ordered) {
      if (entry is Raw) {
        problems.add(
          Problem(
            BookProblem.entryIgnored,
            'This entry isn\'t understood, so it doesn\'t count towards any amount.',
            entry: entry,
          ),
        );
      }
      if (entry case Open(:final account, :final booking?)) {
        final method = BookingMethod.named(booking);
        if (method != null) {
          methods[account] = method;
        } else {
          problems.add(
            Problem(
              BookProblem.bookingMethodUnknown,
              '"$booking" isn\'t a known way to match sales, so $account uses the usual one.',
              entry: entry,
            ),
          );
        }
      }
    }

    final booker = Booker(rules, methods, problems);
    final booked = Map<Transaction, BookedTransaction>.identity();
    for (final entry in ordered.whereType<Transaction>()) {
      if (booker.book(entry) case final done?) booked[entry] = done;
    }
    final padded = rules.raw
        ? const <Pad, List<BookedTransaction>>{}
        : fillPads(ordered, booked, rules, problems);
    final transactions = [
      for (final entry in ordered)
        if (entry is Pad) ...?padded[entry] else ?booked[entry],
    ];
    final gaps = rules.raw
        ? const <BalanceGap>[]
        : checkBalances(ordered, transactions, rules, problems);
    checkAccounts(ordered, transactions, rules, problems);

    return Book._(
      List.unmodifiable(transactions),
      List.unmodifiable(problems),
      List.unmodifiable(gaps),
    );
  }

  /// In the order applied.
  final List<BookedTransaction> transactions;
  final List<Problem> problems;

  /// The causes of the wrong balances in [problems], by day. Each is behind all of the account's
  /// wrong balances from there to its next one, so there are usually far fewer.
  final List<BalanceGap> gaps;

  /// Everything held at the end of [on], or at the end of the ledger. Zero holdings are left out.
  /// Sorted by account, currency, then lot day.
  List<Holding> holdings({Day? on}) {
    final inventories = <String, Inventory>{};
    for (final BookedTransaction(:day, :postings) in transactions) {
      if (on != null && day.compareTo(on) > 0) break;
      for (final BookedPosting(:account, :currency, :lot, :number) in postings) {
        (inventories[account] ??= Inventory()).add(currency, lot, number);
      }
    }
    return stableSorted(inventories.entries.expand((e) => e.value.holdings(e.key)), (a, b) {
      final byAccount = a.account.compareTo(b.account);
      if (byAccount != 0) return byAccount;
      final byCurrency = a.currency.compareTo(b.currency);
      if (byCurrency != 0) return byCurrency;
      return (a.lot?.day.iso ?? '').compareTo(b.lot?.day.iso ?? '');
    });
  }

  /// Totals by account and currency at the end of [on], with lots added together.
  Map<String, Map<String, Decimal>> balances({Day? on}) {
    final totals = <String, Map<String, Decimal>>{};
    for (final Holding(:account, :number, :currency) in holdings(on: on)) {
      final held = totals[account] ??= {};
      held[currency] = (held[currency] ?? Decimal.zero) + number;
    }
    for (final held in totals.values) {
      held.removeWhere((_, total) => total.isZero);
    }
    return totals..removeWhere((_, held) => held.isEmpty);
  }
}

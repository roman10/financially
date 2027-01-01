import '../book.dart';
import '../day.dart';
import '../decimal.dart';
import 'dealing.dart';
import 'dividend.dart';
import 'paid_days.dart';
import 'reading.dart';

export 'dealing.dart';
export 'dividend.dart' show Dividend;

/// What became of everything that was bought, sold or received at a cost.
///
/// All of it is read from the postings of a [Book], so it is the same for what a bank file said, what
/// a person typed and what came with a Beancount file. Nothing of it is stored.
///
/// A gain is what units were sold for, before any fee, less what they had cost. The fees are apart,
/// if the ledger has them apart. If a broker only says how much money moved, they are in the cost or
/// the gain already. What is left after fees is the same either way.
///
/// A dividend belongs to the investment that the transaction names, by its code or by what people call
/// it.
class Investments {
  const Investments._(this.positions, this.dividendsApart);

  /// With what happened until the end of [on], or all of it. [names] has what people call each
  /// investment, by its code.
  factory Investments.of(Book book, {Day? on, Map<String, String> names = const {}}) {
    final positions = <(String, String, String), Position>{};
    final paid = <(Dividend, Set<String>)>[], paidDays = PaidDays();
    for (final transaction in book.transactions) {
      if (on != null && transaction.day.compareTo(on) > 0) break;
      for (final dealing in paidDays.read(dealingsIn(transaction), transaction.day)) {
        final Dealing(:account, :commodity, :currency) = dealing;
        (positions[(account, commodity, currency)] ??= Position._(
          account,
          commodity,
          currency,
        ))._add(dealing);
      }
      paid.addAll(dividendsIn(transaction));
    }
    int compare(Position a, Position b) {
      final byAccount = a.account.compareTo(b.account);
      if (byAccount != 0) return byAccount;
      final byCommodity = a.commodity.compareTo(b.commodity);
      return byCommodity != 0 ? byCommodity : a.currency.compareTo(b.currency);
    }

    final all = List<Position>.unmodifiable(positions.values.toList()..sort(compare));
    final payers = Payers(all.map((position) => position.commodity), names), apart = <Dividend>[];
    for (final (dividend, units) in paid) {
      final payer = units.length == 1 ? units.single : payers.of(dividend.entry);
      final from = _bestFor(dividend, all.where((position) => position.commodity == payer));
      from == null ? apart.add(dividend) : from.dividends.add(dividend);
    }
    return Investments._(all, List.unmodifiable(apart));
  }

  /// Which of [some], all in one investment, most likely paid it. It makes no difference for all of
  /// them together.
  static Position? _bestFor(Dividend dividend, Iterable<Position> some) {
    final Dividend(:currency, :into) = dividend;
    int fit(Position one) => (one.currency == currency ? 2 : 0) + (one.account == into ? 1 : 0);
    return some.fold(null, (best, one) => best == null || fit(one) > fit(best) ? one : best);
  }

  /// Also those of which nothing is left, sorted by account and commodity.
  final List<Position> positions;

  /// Those that don't say which investment paid them.
  final List<Dividend> dividendsApart;
}

/// Everything that happened to one investment in one account, with costs in one [currency].
class Position {
  Position._(this.account, this.commodity, this.currency);
  final String account, commodity, currency;

  /// In the order they happened.
  final dealings = <Dealing>[];

  /// What it paid, in the order it came.
  final dividends = <Dividend>[];
  final _held = <Lot, Decimal>{};
  bool _wasShort = false;

  void _add(Dealing dealing) {
    dealings.add(dealing);
    for (final (lot, number) in dealing.lots) {
      final left = (_held[lot] ?? Decimal.zero) + number;
      _held[lot] = left;
      if (left.isNegative) _wasShort = true;
    }
  }

  /// Whether more was sold at some time than was there, so that what it cost says nothing about
  /// what was gained.
  bool get wasShort => _wasShort;

  /// How many are left.
  Decimal get units => _held.values.fold(Decimal.zero, (sum, number) => sum + number);

  /// What those that are left had cost.
  Decimal get cost =>
      _held.entries.fold(Decimal.zero, (sum, held) => sum + held.value * held.key.cost);

  bool get isHeld => _held.values.any((number) => !number.isZero);
}

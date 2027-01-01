import '../day.dart';
import '../decimal.dart';
import '../model.dart';

/// Where a held lot came from: what one unit cost, when, and an optional label.
class Lot {
  const Lot(this.cost, this.currency, this.day, [this.label]);
  final Decimal cost;
  final String currency;
  final Day day;
  final String? label;

  @override
  bool operator ==(Object other) =>
      other is Lot &&
      other.cost == cost &&
      other.currency == currency &&
      other.day == day &&
      other.label == label;
  @override
  int get hashCode => Object.hash(cost, currency, day.iso, label);
}

/// A posting with every amount known.
class BookedPosting {
  const BookedPosting(
    this.account,
    this.number,
    this.currency, {
    this.lot,
    this.price,
    this.priceCurrency,
    this.source,
  });
  final String account;
  final Decimal number;
  final String currency;
  final Lot? lot;

  /// Per unit, whether it was written with `@` or `@@`.
  final Decimal? price;
  final String? priceCurrency;

  /// The posting as written. Null when a pad created it. One written posting can become several.
  final Posting? source;
}

class BookedTransaction {
  const BookedTransaction(this.entry, this.postings);

  /// A [Transaction], or the [Pad] that created it.
  final Entry entry;
  final List<BookedPosting> postings;
  Day get day => entry.day;
}

/// Two balances of an account where the transactions between them don't lead from one to the other.
/// Either something from those days is missing or wrong, or one of the balances is.
class BalanceGap {
  const BalanceGap(
    this.account,
    this.currency, {
    required this.from,
    required this.to,
    required this.missing,
  });
  final String account, currency;

  /// The days at whose start the two balances were held. There is no first one if the earliest
  /// balance is already wrong.
  final Day? from;
  final Day to;

  /// What would have to be added to the account between them.
  final Decimal missing;
}

/// An amount of one currency held in an account, split by lot.
class Holding {
  const Holding(this.account, this.number, this.currency, [this.lot]);
  final String account;
  final Decimal number;
  final String currency;
  final Lot? lot;
}

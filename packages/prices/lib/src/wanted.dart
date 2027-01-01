import 'package:ledger/ledger.dart';

import 'price_ref.dart';

/// Prices to fetch: those of one thing on each day from [from] to [to].
class Wanted {
  /// How much of [currency] one [of] is, which is another currency.
  const Wanted.rate(this.of, String this.currency, {required this.from, required this.to})
    : ref = null;

  /// The price of [of] at the source that [ref] names, in whatever currency that has it.
  const Wanted.asset(this.of, PriceRef this.ref, {required this.from, required this.to})
    : currency = null;

  final String of;

  /// Null if it isn't a currency, because then the source knows.
  final String? currency;

  /// Null for a currency, because any source of rates will do.
  final PriceRef? ref;
  final Day from, to;

  /// What it is, whatever the days.
  String get key => '$of ${ref ?? currency}';

  bool includes(Day day) => day.compareTo(from) >= 0 && day.compareTo(to) <= 0;
}

/// A price that a source gave.
class FoundPrice {
  const FoundPrice(this.of, this.number, this.currency, this.day, {required this.source});
  final String of;
  final Decimal number;
  final String currency;
  final Day day;

  /// The id of the source.
  final String source;
}

/// What came of asking for prices.
class Fetched {
  const Fetched({
    this.prices = const [],
    this.done = const [],
    this.later = const [],
    this.troubles = const {},
  });
  final List<FoundPrice> prices;

  /// Those with all that there is for their days. A source that only has some days leaves them out,
  /// so that they are asked for again another day.
  final List<Wanted> done;

  /// Those to ask for again in a while, because the source can't be asked so much at once, or
  /// couldn't be reached.
  final List<Wanted> later;

  /// Why something couldn't be fetched, in words for the person, by [Wanted.key].
  final Map<String, String> troubles;
}

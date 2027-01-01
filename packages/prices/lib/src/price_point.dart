import 'package:ledger/ledger.dart';

/// Who says what something is worth. Of several prices from one day, the last kind here counts.
enum PriceOrigin {
  /// Somebody paid it. It can have a fee in it, or be from the start of the day.
  trade,

  /// It was fetched from a source on the internet.
  fetched,

  /// A bank's file says it.
  statement,

  /// A person says it, here or in a Beancount file.
  entered,
}

/// What one unit of [of] was worth on a day.
class PricePoint {
  const PricePoint(
    this.of,
    this.number,
    this.currency,
    this.day, {
    required this.origin,
    this.entryId,
    this.source,
  });

  /// The code of an [Asset].
  final String of;
  final Decimal number;

  /// What [number] is in. Mostly a currency.
  final String currency;
  final Day day;
  final PriceOrigin origin;

  /// The transaction that says so, if it is from a trade.
  final String? entryId;

  /// The id of the source that it was fetched from.
  final String? source;

  /// The same in the units that there are on another day, if one of the [splits] is in between.
  PricePoint inUnitsOf(Day other, Splits splits) {
    final forOne = splits.unitsFor(of, from: day, to: other);
    final inOne = splits.unitsFor(currency, from: day, to: other);
    if (forOne == inOne) return this;
    return PricePoint(
      of,
      number * inOne / forOne,
      currency,
      day,
      origin: origin,
      entryId: entryId,
      source: source,
    );
  }

  PricePoint get reversed => PricePoint(
    currency,
    Decimal.one / number,
    of,
    day,
    origin: origin,
    entryId: entryId,
    source: source,
  );
}

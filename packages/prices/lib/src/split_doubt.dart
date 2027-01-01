import 'price_point.dart';

/// Trades of a share at a price that differs from its price then as if there were a share split
/// between the two that the ledger doesn't know. Either the units in the trades or the price are as
/// they were on another day, and so what the units were worth is wrong as many times.
class SplitDoubt {
  const SplitDoubt(this.code, this.times, this.trade, this.price);
  final String code;

  /// Such as 20 for 20 new units for one, or for one new unit for 20.
  final int times;

  /// The last of them, and the price that it doesn't fit, in the units of the day of [trade].
  final PricePoint trade, price;
}

import 'package:ledger/ledger.dart';

import 'prices.dart';

/// What came of one investment until some day, in the currency that it was bought in. What nobody can
/// tell is null.
class Gains {
  const Gains._(
    this.positions, {
    required this.units,
    required this.cost,
    required this.quote,
    required this.worth,
    required this.onHeld,
    required this.onSold,
    required this.dividends,
    required this.fees,
  });

  /// Of [positions] in one commodity and one currency, which can be in several accounts.
  factory Gains.of(List<Position> positions, Prices prices, {required Day on}) {
    final Position(:commodity, :currency) = positions.first;
    var units = Decimal.zero, cost = Decimal.zero;
    Decimal? onSold = Decimal.zero, dividends = Decimal.zero, fees = Decimal.zero;
    // At the rate on the day it was paid.
    Decimal? inCurrency(Decimal amount, String paidIn, Day day) =>
        prices.worthIn(currency, amount, paidIn, on: day);
    for (final position in positions) {
      units += position.units;
      cost += position.cost;
      for (final Dealing(:entry, :isOut, :gain, fees: paid) in position.dealings) {
        if (isOut) onSold = _sum(onSold, gain);
        for (final MapEntry(key: paidIn, value: fee) in paid.entries) {
          fees = _sum(fees, inCurrency(fee, paidIn, entry.day));
        }
      }
      for (final Dividend(:entry, :amount, currency: paidIn) in position.dividends) {
        dividends = _sum(dividends, inCurrency(amount, paidIn, entry.day));
      }
    }
    final isKnown = !positions.any((position) => position.wasShort);
    final quote = prices.of(commodity, currency: currency, on: on);
    final worth = units.isZero
        ? Decimal.zero
        : quote == null
        ? null
        : units * quote.number;
    return Gains._(
      positions,
      units: units,
      cost: cost,
      quote: quote,
      worth: worth,
      onHeld: isKnown && worth != null ? worth - cost : null,
      onSold: isKnown ? onSold : null,
      dividends: dividends,
      fees: fees,
    );
  }

  /// What this is about.
  final List<Position> positions;

  String get currency => positions.first.currency;

  /// What is left, and what it had cost.
  final Decimal units, cost;

  /// What one of those that are left had cost, on average, with four digits after the point, or more
  /// if it is next to nothing. Null if none are left.
  Decimal? get averageCost {
    if (units.sign <= 0) return null;
    final each = cost / units;
    var digits = 4;
    for (var least = _tenth; !each.isZero && each.abs() < least; least *= _tenth) {
      digits++;
    }
    return each.withScale(digits);
  }

  static final _tenth = Decimal.parse('0.1');

  /// The price of one, and what those that are left are worth.
  final Quote? quote;
  final Decimal? worth;

  /// How much more those that are left are worth than they had cost, and how much more the others
  /// were sold for. Both are before [fees].
  final Decimal? onHeld, onSold;

  /// What they paid, before tax.
  final Decimal? dividends;

  /// What trades cost in addition, as far as the ledger has it apart.
  final Decimal? fees;

  /// All that was gained, with dividends and after fees.
  Decimal? get afterFees =>
      _sum(_sum(_sum(onHeld, onSold), dividends), fees == null ? null : -fees!);

  static Decimal? _sum(Decimal? a, Decimal? b) => a == null || b == null ? null : a + b;
}

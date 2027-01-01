import '../day.dart';
import '../decimal.dart';
import '../model.dart';
import 'booked.dart';
import 'tolerance.dart';

enum Fill { done, nothingNeeded, priceAtCost, impossible }

/// A posting while it is being worked out.
class Leg {
  Leg(
    this.index,
    this.source, {
    required this.day,
    this.costCurrency,
    required this.hasPrice,
    this.price,
    this.priceCurrency,
  }) : number = source.number,
       currency = source.currency {
    _setUnitCost();
  }

  void _setUnitCost() {
    final CostSpec(:perUnit, :total) = cost ?? const CostSpec();
    final amount = number?.abs();
    if (total == null) {
      unitCost = perUnit;
    } else if (amount != null && !amount.isZero) {
      unitCost = ((perUnit ?? Decimal.zero) * amount + total) / amount;
    }
  }

  /// Its place in the transaction.
  final int index;
  final Posting source;

  /// When its lot was bought, if this is a purchase.
  final Day day;

  Decimal? number;
  String? currency;
  Decimal? unitCost;
  String? costCurrency;
  final bool hasPrice;

  /// Per unit.
  Decimal? price;
  String? priceCurrency;

  /// The lot a sale takes from.
  Lot? _taken;

  /// Whether a number was worked out rather than written.
  bool filled = false;

  String get account => source.account;
  CostSpec? get cost => source.cost;
  bool get isEmpty => number == null && currency == null && cost == null && !hasPrice;

  /// The currency it counts in when the transaction is added up. Null if that isn't clear yet.
  String? get weightCurrency => cost != null
      ? costCurrency
      : hasPrice
      ? priceCurrency
      : currency;

  set weightCurrency(String? value) {
    if (cost != null) {
      costCurrency = value;
      if (hasPrice) priceCurrency ??= value;
    } else if (hasPrice) {
      priceCurrency = value;
    } else {
      currency = value;
    }
  }

  Leg forCurrency(String currency) =>
      Leg(index, source, day: day, hasPrice: false)..currency = currency;

  Leg fromLot(Lot lot, Decimal amount) =>
      Leg(
          index,
          source,
          day: day,
          costCurrency: costCurrency,
          hasPrice: hasPrice,
          price: price,
          priceCurrency: priceCurrency,
        )
        ..number = amount
        ..currency = currency
        .._taken = lot;

  bool matches(Lot lot) =>
      lot.currency == costCurrency &&
      (unitCost == null || lot.cost == unitCost) &&
      (cost!.day == null || lot.day == cost!.day) &&
      (cost!.label == null || lot.label == cost!.label);

  Lot? get lot => _taken ?? (cost == null ? null : Lot(unitCost!, costCurrency!, day, cost!.label));

  /// How many numbers have to be worked out. A total cost without an amount counts once: the
  /// amount gives the cost of each unit.
  int get missing =>
      (number == null ? 1 : 0) +
      (_missingCost && !(number == null && cost!.total != null) ? 1 : 0) +
      (hasPrice && price == null ? 1 : 0);

  bool get _missingCost => cost != null && _taken == null && unitCost == null;

  Decimal get weight {
    if (lot case final lot?) return number! * lot.cost;
    return hasPrice ? number! * price! : number!;
  }

  /// Sets the missing number so that [weight] comes out as given.
  Fill fill(Decimal weight, Tolerances tolerances) {
    final number = this.number;
    if (number == null) {
      final each = cost != null ? cost!.perUnit ?? Decimal.zero : price ?? Decimal.one;
      if (each.isZero) return Fill.impossible;
      if (weight.isZero) return Fill.nothingNeeded;
      final amount = tolerances.round((weight - (cost?.total ?? Decimal.zero)) / each, currency!);
      if (amount.isZero && cost?.total != null) return Fill.impossible;
      this.number = amount;
      _setUnitCost();
    } else if (_missingCost) {
      if (number.isZero) return cost!.total == null ? Fill.nothingNeeded : Fill.impossible;
      unitCost = weight / number;
    } else {
      if (cost != null) return Fill.priceAtCost;
      if (number.isZero) return Fill.impossible;
      price = (weight / number).abs();
    }
    filled = true;
    return Fill.done;
  }

  BookedPosting booked() => BookedPosting(
    account,
    number!,
    currency!,
    lot: lot,
    price: price,
    priceCurrency: price == null ? null : priceCurrency,
    source: source,
  );
}

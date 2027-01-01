import '../../bank/app_accounts.dart';
import '../../booking/booked.dart';
import '../../day.dart';
import '../../decimal.dart';
import '../../model.dart';
import 'event.dart';

/// Takes [units] of a lot out of its account, for this [price] each if they were given up for one.
Posting takenFrom(Holding holding, Decimal units, {Decimal? price}) {
  final Holding(:account, :currency, :lot!) = holding;
  return Posting(
    account,
    number: -units,
    currency: currency,
    cost: _costOf(lot, lot.cost),
    price: price == null ? null : PriceSpec(number: price, currency: lot.currency),
  );
}

/// Puts [units] into [account] that come from [lot] and cost [perUnit] now. The day stays, because
/// that is how long a person has had them.
Posting putInto(
  String account,
  String commodity,
  Lot lot, {
  required Decimal units,
  Decimal? perUnit,
}) => Posting(account, number: units, currency: commodity, cost: _costOf(lot, perUnit ?? lot.cost));

CostSpec _costOf(Lot lot, Decimal perUnit) =>
    CostSpec(perUnit: perUnit, currency: lot.currency, day: lot.day, label: lot.label);

/// One of the things that units become: how many there are for some of the old ones, and which part
/// of what those had cost is in them, up to 1.
typedef Becoming = ({String commodity, Decimal Function(Decimal units) unitsFor, Decimal costPart});

/// Exchanges every lot of [commodity] in [before] for what it became, in the same account.
List<Posting> exchanged(List<Holding> before, String commodity, List<Becoming> became) {
  final postings = <Posting>[];
  // How many there are up to each lot. Only the sum is rounded, so that three lots of a third are one.
  final sums = <(String, String), Decimal>{};
  // Some, such as coins, have more digits than are rounded to, and those that stay keep them.
  final digits = before
      .where((one) => one.lot != null && one.currency == commodity)
      .fold(_unitDigits, (most, one) => one.number.scale > most ? one.number.scale : most);
  for (final holding in before) {
    final Holding(:account, :number, :lot) = holding;
    if (lot == null || holding.currency != commodity || number.isZero) continue;
    final key = (account, lot.currency), sum = sums[key] ?? Decimal.zero;
    final next = sums[key] = sum + number;
    final came = [
      for (final (commodity: code, :unitsFor, :costPart) in became)
        if (_rounded(unitsFor(next), digits) - _rounded(unitsFor(sum), digits) case final units
            when !units.isZero)
          putInto(
            account,
            code,
            lot,
            units: units,
            perUnit: costOfOne(number * lot.cost * costPart, units),
          ),
    ];
    if (came.isNotEmpty) postings.addAll([takenFrom(holding, number), ...came]);
  }
  return postings;
}

/// What one of [units] cost that cost [all] together.
Decimal costOfOne(Decimal all, Decimal units) => _rounded(all / units, _costDigits);

/// One third isn't exact. This is more than any broker has.
const _unitDigits = 8, _costDigits = 12;
Decimal _rounded(Decimal number, int digits) =>
    number.scale > digits ? number.withScale(digits).trimmed : number;

/// The first [units] of [commodity] to have come into [account], by lot.
///
/// Throws a [CannotHappen] if there are fewer. [what] says what happened to them, such as
/// `that moved`.
List<(Holding, Decimal units)> firstOf(
  List<Holding> before,
  String commodity,
  Decimal units, {
  required String account,
  required Day day,
  required String what,
}) {
  final held = [
    for (final (index, holding) in before.indexed)
      if (holding case Holding(:final number, :final lot?))
        if (holding.account == account && holding.currency == commodity && number.sign > 0)
          (lot.day, index, holding),
  ]..sort((a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1));
  var left = units;
  final first = <(Holding, Decimal)>[];
  for (final (_, _, holding) in held) {
    if (left.isZero) break;
    final part = holding.number.compareTo(left) < 0 ? holding.number : left;
    first.add((holding, part));
    left -= part;
  }
  if (left.isZero) return first;
  final there = (units - left).trimmed;
  throw CannotHappen(
    '${there.isZero ? 'None' : 'Only $there'} of the ${units.trimmed} $commodity $what were in '
    '$account on ${day.iso}, so import older files or add the purchase.',
  );
}

/// Throws a [CannotHappen] if any of [held] had a cost in another currency than the money, because
/// nobody could tell what was gained. An empty one isn't known yet, as for units that left without
/// saying which lots they were of.
void checkCurrency(Iterable<Holding> held, String currency) {
  for (final Holding(currency: commodity, :lot) in held) {
    if (lot != null && lot.currency.isNotEmpty && lot.currency != currency) {
      throw CannotHappen(
        '$commodity has its cost in ${lot.currency}, so give the money in that and not in $currency.',
      );
    }
  }
}

/// What is left over in each currency, put into [account] so that [postings] add up to zero to the
/// last digit. Beancount asks for that. It is what was gained if money came, and else only there
/// because a cost can't be divided exactly.
List<Posting> restOf(List<Posting> postings, {String account = rounding}) {
  final left = <String, Decimal>{};
  for (final Posting(:number, :currency, :cost) in postings) {
    final (worth, of) = cost == null
        ? (number!, currency!)
        : (number! * cost.perUnit!, cost.currency!);
    left[of] = (left[of] ?? Decimal.zero) + worth;
  }
  return [
    for (final MapEntry(key: currency, value: sum) in left.entries)
      if (!sum.isZero) Posting(account, number: -sum, currency: currency),
  ];
}

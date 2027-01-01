import '../booking/booked.dart';
import '../day.dart';
import '../decimal.dart';
import '../model.dart';

/// What happened to units of an investment.
enum DealingKind {
  /// They came in for money.
  bought,

  /// They came in without money of the person's own, such as from an employer or as a dividend.
  received,

  /// They left for money.
  sold,

  /// They left without money, such as a gift.
  given,

  /// They are in another account now, there are more or fewer of them, or they became others, for the
  /// same cost. There is one of these for what left and one for what came.
  moved,
}

/// What one transaction did to one investment in one account.
class Dealing {
  const Dealing(
    this.entry,
    this.kind, {
    required this.account,
    required this.commodity,
    required this.currency,
    required this.lots,
    this.gain,
    this.fees = const {},
    this.paidBefore = const {},
  });
  final Entry entry;
  final DealingKind kind;

  /// The [currency] is that of the cost.
  final String account, commodity, currency;

  /// How many came into each lot. Negative for those that left.
  final List<(Lot, Decimal number)> lots;

  /// What the units that left were sold for, before the [fees], less what they had cost. Null for
  /// all others, and if the transaction doesn't say enough.
  final Decimal? gain;

  /// What the transaction cost in addition, by currency.
  final Map<String, Decimal> fees;

  /// How much of the cost was paid on days before this, by those days, as for units that only moved or
  /// that became others. Never negative. If they left, this is the part that goes with the others.
  final Map<Day, Decimal> paidBefore;

  /// The same with another [paidBefore].
  Dealing paidOn(Map<Day, Decimal> paidBefore) => Dealing(
    entry,
    kind,
    account: account,
    commodity: commodity,
    currency: currency,
    lots: lots,
    gain: gain,
    fees: fees,
    paidBefore: paidBefore,
  );

  /// Negative if they left.
  Decimal get units => lots.fold(Decimal.zero, (sum, lot) => sum + lot.$2);

  /// What the units had cost. Negative if they left.
  Decimal get cost => lots.fold(Decimal.zero, (sum, lot) => sum + lot.$2 * lot.$1.cost);

  /// Whether they left for good, so that there is a gain or a loss.
  bool get isOut => kind == DealingKind.sold || kind == DealingKind.given;
}

import 'package:ledger/ledger.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/money.dart';
import 'debts.dart' show thingsIn;
import 'held.dart' show inCents;

/// What something such as a home cost, and what it is worth now.
class CostShown {
  const CostShown({required this.parts, required this.total, required this.worth});

  /// Such as its price and the stamp duty, in the order of the ledger. Empty if nobody has said, or if
  /// they aren't all of it.
  final List<({String name, Money amount})> parts;
  final Money total;

  /// In what it was paid in. Null if no price is known.
  final Money? worth;

  /// How much more it is worth than it cost.
  Money? get difference => switch (worth) {
    final worth? => Money(worth.amount - total.amount, total.currency),
    null => null,
  };
}

/// Null for an account without such a thing, or if nobody knows what all of it cost.
class CostQuery extends LedgerQuery<CostShown?> {
  const CostQuery(this.account, {required this.today});
  final String account;
  final Day today;
  @override
  Object? get given => (account, today);

  @override
  CostShown? answer(LedgerNow now) {
    if (!thingsIn(now).contains(account)) return null;
    final book = now.ledger.book;
    final held = [
      for (final holding in book.holdings())
        if (holding.account == account && !holding.number.isZero) holding,
    ];
    final lots = {for (final Holding(:currency, :lot) in held) (currency, lot)};
    final currency = lots.firstOrNull?.$2?.currency;
    if (currency == null || lots.any((one) => one.$2?.currency != currency)) return null;

    var cost = Decimal.zero;
    Decimal? worth = Decimal.zero;
    for (final Holding(:number, currency: unit, :lot) in held) {
      cost += number * lot!.cost;
      final quote = now.prices.of(unit, currency: currency, on: today);
      worth = quote == null || worth == null ? null : worth + number * quote.number;
    }
    final total = inCents(cost, currency);

    final parts = <String, Decimal>{};
    for (final BookedTransaction(:postings) in book.transactions) {
      final isPurchase = postings.any(
        (p) => p.account == account && p.number.sign > 0 && lots.contains((p.currency, p.lot)),
      );
      if (!isPurchase) continue;
      for (final BookedPosting(:source, :number, currency: paidIn) in postings) {
        final part = source == null ? null : costPartIn(source);
        if (part == null || paidIn != currency) continue;
        parts[part] = (parts[part] ?? Decimal.zero) - number;
      }
    }
    final named = parts.values.fold(Decimal.zero, (sum, part) => sum + part);
    return CostShown(
      parts: [
        if (inCents(named, currency).amount == total.amount)
          for (final MapEntry(:key, :value) in parts.entries)
            (name: key, amount: inCents(value, currency)),
      ],
      total: total,
      worth: worth == null ? null : inCents(worth, currency),
    );
  }
}

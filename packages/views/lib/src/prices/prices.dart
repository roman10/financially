import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../overview/held.dart';
import '../shared/days.dart';
import '../shared/money.dart';
import '../shared/owners.dart';

export 'package:prices/prices.dart' show PriceOrigin;

/// An account that something is in, with its name on screen.
class AssetAccount {
  const AssetAccount({required this.account, required this.name, required this.hasMore});
  final String account, name;

  /// Whether there is anything else in it, such as money or other shares.
  final bool hasMore;
}

/// Something that somebody owns and that isn't money, with what one of it is worth.
class AssetShown {
  const AssetShown({
    required this.code,
    required this.name,
    required this.kind,
    required this.units,
    required this.currency,
    required this.price,
    required this.day,
    required this.origin,
    required this.source,
    required this.worth,
    required this.isOld,
    required this.follows,
    required this.trouble,
    required this.flat,
    required this.accounts,
  });
  final String code, name;
  final AssetKind kind;

  /// How many there are in all accounts.
  final Decimal units;

  /// The currency that its next price will probably be in.
  final String currency;

  /// For one unit. Null if nobody has said what it's worth.
  final Money? price;
  final Day? day;
  final PriceOrigin? origin;

  /// The id of the source that the price was fetched from. Null if it wasn't.
  final String? source;

  /// All units together, in the main currency. Null if nothing leads there.
  final Money? worth;

  /// Whether [price] is too old to say much.
  final bool isOld;

  /// Where its price is fetched, if a person chose that.
  final PriceRef? follows;

  /// Why its price couldn't be fetched.
  final String? trouble;

  /// Which flat of the HDB it is, if a person said.
  final String? flat;

  /// Those that it is in and that can be somebody's, by name.
  final List<AssetAccount> accounts;

  /// Whether there is just one, so that nobody has to think about what one of them is worth.
  bool get isOne => units == Decimal.one;
}

/// A currency that the ledger has, with its newest rate.
class RateShown {
  const RateShown(this.currency, this.rate, this.day, {required this.source, required this.isOld});
  final String currency;

  /// How much one of it is in the main currency. Null if nobody knows.
  final Money? rate;
  final Day? day;

  /// As in [AssetShown.source].
  final String? source;
  final bool isOld;
}

/// What everything is worth, and where that is from.
class PricesShown {
  const PricesShown({
    required this.isCompany,
    required this.mainCurrency,
    required this.assets,
    required this.rates,
    required this.isFetching,
    required this.newest,
    required this.trouble,
  });

  /// Whether the ledger is that of a business.
  final bool isCompany;
  final String mainCurrency;

  /// What is worth the most first.
  final List<AssetShown> assets;
  final List<RateShown> rates;

  /// Whether exchange rates are fetched on this device.
  final bool isFetching;

  /// The day of the newest prices that were fetched. Null if none were.
  final Day? newest;

  /// Why the rates couldn't be fetched the last time.
  final String? trouble;
}

class PricesQuery extends LedgerQuery<PricesShown> {
  const PricesQuery({required this.today});
  final Day today;
  @override
  Object? get given => today;

  @override
  PricesShown answer(LedgerNow now) {
    final fetched = FetchedPrices(now.ledger.local), troubles = fetched.troubles;
    final units = unitsHeld(now, on: today), balances = now.ledger.book.balances(on: today);
    final assets = [
      for (final MapEntry(key: code, value: number) in units.entries)
        _asset(now, code, number, troubles, balances),
    ];
    int byWorth(AssetShown a, AssetShown b) {
      final (one, other) = (a.worth?.amount ?? Decimal.zero, b.worth?.amount ?? Decimal.zero);
      return one == other ? a.name.compareTo(b.name) : other.compareTo(one);
    }

    return PricesShown(
      isCompany: now.names.isCompany,
      mainCurrency: now.mainCurrency,
      assets: assets..sort(byWorth),
      rates: _rates(now),
      isFetching: fetched.isOn,
      newest: fetched.newest,
      trouble: [
        for (final MapEntry(:key, :value) in troubles.entries)
          if (now.prices.assets.isMoney(key.split(' ').first)) value,
      ].firstOrNull,
    );
  }

  AssetShown _asset(
    LedgerNow now,
    String code,
    Decimal units,
    Map<String, String> troubles,
    Map<String, Map<String, Decimal>> balances,
  ) {
    final LedgerNow(:prices, :mainCurrency) = now;
    final asset = prices.assets[code];
    final point = prices.newestOf(code, on: today);
    final quote = prices.of(code, currency: mainCurrency, on: today);
    final follows = asset.refs.firstOrNull;
    return AssetShown(
      code: code,
      name: asset.name ?? code,
      kind: asset.kind,
      units: units,
      currency: follows?.currency ?? point?.currency ?? mainCurrency,
      price: point == null ? null : Money(point.number, point.currency),
      day: point?.day,
      origin: point?.origin,
      source: point?.source,
      worth: quote == null ? null : inCents(units * quote.number, mainCurrency),
      isOld: point != null && isPriceOld(asset, point.day, today),
      follows: follows,
      trouble: follows == null
          ? null
          : troubles[Wanted.asset(code, follows, from: today, to: today).key],
      flat: asset.home,
      accounts: _accountsWith(code, now, balances),
    );
  }

  static List<AssetAccount> _accountsWith(
    String code,
    LedgerNow now,
    Map<String, Map<String, Decimal>> balances,
  ) => [
    for (final MapEntry(key: account, value: amounts) in balances.entries)
      if (canBeOwned(account) && amounts.containsKey(code))
        AssetAccount(account: account, name: now.names.of(account), hasMore: amounts.length > 1),
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  List<RateShown> _rates(LedgerNow now) {
    final LedgerNow(:prices, :mainCurrency) = now;
    final codes = {
      for (final amounts in now.ledger.book.balances(on: today).values) ...amounts.keys,
      for (final BookedTransaction(:postings) in now.ledger.book.transactions)
        for (final BookedPosting(:currency) in postings) currency,
    };
    return [
      for (final code in codes.toList()..sort())
        if (code != mainCurrency && prices.assets.isMoney(code))
          switch (prices.of(code, currency: mainCurrency, on: today)) {
            final quote? => RateShown(
              code,
              Money(quote.number, mainCurrency),
              quote.day,
              source: quote.steps.lastOrNull?.source,
              isOld: quote.isOld,
            ),
            null => RateShown(code, null, null, source: null, isOld: false),
          },
    ];
  }
}

/// How much a person has of everything that isn't money.
Map<String, Decimal> unitsHeld(LedgerNow now, {required Day on}) {
  final units = <String, Decimal>{}, things = <String>{}, assets = now.prices.assets;
  for (final Holding(:account, :currency, :number, :lot) in now.ledger.book.holdings(on: on)) {
    if (!isOwned(account)) continue;
    units[currency] = (units[currency] ?? Decimal.zero) + number;
    if (assets.isOwnedThing(currency, lot)) things.add(currency);
  }
  return {
    for (final MapEntry(key: code, value: number) in units.entries)
      if (!number.isZero && things.contains(code)) code: number,
  };
}

/// Whether a price from [day] says too little about what [asset] is worth [today].
bool isPriceOld(Asset asset, Day day, Day today) =>
    day.addDays(asset.kind.goodFor).compareTo(today) < 0;

/// How a person writes a price: `S$1,234.50 on 3 Nov`.
String pricedOn(Money price, Day day, Day today) => '${price.text} on ${day.near(today)}';

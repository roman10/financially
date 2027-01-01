import 'package:ledger/ledger.dart';
import 'package:prices/prices.dart';

import '../ledger/now.dart';
import '../ledger/requests.dart';
import '../shared/message.dart';

/// Which prices this device should fetch now. The ledger doesn't fetch them itself, so that nothing
/// waits for the internet.
class WantedPricesQuery extends LedgerQuery<List<Wanted>> {
  const WantedPricesQuery({required this.today, required this.sources, this.isAgain = false});
  final Day today;

  /// The ids of those sources that things are looked up at by name, and that can be asked.
  final Set<String> sources;

  /// Whether to ask again for what was tried today.
  final bool isAgain;
  @override
  Object? get given => (today, (sources.toList()..sort()).join(' '), isAgain);

  @override
  List<Wanted> answer(LedgerNow now) => FetchedPrices(now.ledger.local).missingOf(
    wantedFor(now.ledger, mainCurrency: now.mainCurrency, today: today, sources: sources),
    today: today,
    isAgain: isAgain,
  );
}

/// Keeps what was fetched on this device. It isn't something that a person can undo.
class KeepPrices extends LedgerChange<void> {
  const KeepPrices(this.asked, this.fetched, {required this.today});
  final List<Wanted> asked;
  final Fetched fetched;
  final Day today;

  @override
  void make(LedgerNow now, void Function(Object) tell) =>
      FetchedPrices(now.ledger.local).keep(asked, fetched, today: today);
}

/// Whether exchange rates are fetched on this device.
class FetchesRatesQuery extends LedgerQuery<bool> {
  const FetchesRatesQuery();

  @override
  bool answer(LedgerNow now) => FetchedPrices(now.ledger.local).isOn;
}

/// Turns fetching of exchange rates on or off on this device. Those it has stay.
class FetchRates extends LedgerChange<Message> {
  const FetchRates({required this.isOn, this.ledger});
  final bool isOn;

  /// What this ledger is called, for the message. Null if it is the only one.
  final String? ledger;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    FetchedPrices(now.ledger.local).isOn = isOn;
    final what = ledger == null ? 'Exchange rates' : 'Exchange rates for $ledger';
    return Message(
      isOn ? '$what are fetched on this device' : '$what aren’t fetched on this device any more',
    );
  }
}

/// Says what a source calls something, so that its price is fetched there, or that it isn't any more
/// if [symbol] is empty.
class FollowPrice extends LedgerChange<Message> {
  const FollowPrice(
    this.code, {
    required this.source,
    required this.symbol,
    required this.currency,
    required this.today,
  });

  /// [source] is the id of one.
  final String code, source, symbol;

  /// What its price is in there. If that turns out to be wrong, it's another share.
  final String currency;
  final Day today;

  @override
  Message make(LedgerNow now, void Function(Object) tell) {
    final assets = now.prices.assets, name = assets[code].name ?? code;
    final said = symbol.trim().toUpperCase().replaceAll(RegExp(r'\s'), '');
    final ref = said.isEmpty ? null : PriceRef(currency: currency, source: source, symbol: said);
    if (ref != null && PriceRef.parse('$ref').singleOrNull != ref) {
      throw const FormatException('Type its ticker, such as ACME, or ACME:NYSE with the exchange.');
    }
    final batch = now.ledger.save(
      ref == null ? 'Stopped fetching the price of $name' : 'Fetching the price of $name',
      [
        assets.entryWith(code, {Asset.refKey: ref?.toString()}, day: today),
      ],
    );
    return Message(
      ref == null ? 'The price of $name isn’t fetched any more' : 'The price of $name is fetched',
      undo: batch?.id,
    );
  }
}

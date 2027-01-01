import 'package:ledger/ledger.dart' show Day, Decimal;

import '../price_ref.dart';
import '../wanted.dart';
import 'price_source.dart';
import 'web.dart';

/// Prices of shares and funds from twelvedata.com, with a key that a person got there for themselves.
/// The app has none of its own: what a key may be used for is between them and Twelve Data.
///
/// The symbol is the ticker, and the exchange after a colon if several have one: `D05:SGX`, or its
/// code `D05:XSES`.
class TwelveData implements PriceSource {
  const TwelveData(this._web, {required this.key});
  final Web _web;
  final String key;

  /// What a [PriceRef] calls it.
  static const sourceId = 'twelvedata';
  @override
  String get id => sourceId;
  @override
  String get name => 'Twelve Data';

  @override
  bool has(Wanted wanted) => wanted.ref?.source == id;

  @override
  Future<Fetched> fetch(List<Wanted> wanted) async {
    final prices = <FoundPrice>[], done = <Wanted>[], troubles = <String, String>{};
    final later = <Wanted>[];
    for (final one in wanted) {
      try {
        prices.addAll(await _pricesOf(one));
        done.add(one);
      } on SourceException catch (e) {
        troubles[one.key] = '$name ${e.message}';
        if (!e.isWait) continue;
        // The free plan has 8 answers a minute, and 800 a day.
        later.addAll(wanted.skip(wanted.indexOf(one)));
        break;
      }
    }
    return Fetched(prices: prices, done: done, later: later, troubles: troubles);
  }

  Future<List<FoundPrice>> _pricesOf(Wanted wanted) async {
    final [symbol, ...exchange] = wanted.ref!.symbol.split(':');
    final answer = await _web.json(
      Uri.https('api.twelvedata.com', '/time_series', {
        'symbol': symbol,
        if (exchange case [final code, ...])
          (_marketCode.hasMatch(code) ? 'mic_code' : 'exchange'): code,
        'interval': '1day',
        'start_date': wanted.from.iso,
        'end_date': wanted.to.addDays(1).iso,
        'outputsize': '$_most',
        // What one was worth on that day. The ledger has old trades in the units of their day too, and
        // knows of the splits since.
        'adjust': 'none',
      }),
      headers: {'Authorization': 'apikey $key'},
    );
    // It can say what is wrong in an answer that looks fine.
    switch (answer) {
      case {'code': 401 || 403}:
        throw const SourceException('didn’t accept the key, or your plan there doesn’t have this.');
      case {'code': 429}:
        throw const SourceException('was asked too often, so the rest comes later.', isWait: true);
      case {'code': 400 || 404}:
        throw SourceException('has no prices for “${wanted.ref!.symbol}”.');
      case {'meta': {'currency': final String currency}, 'values': final List<Object?> values}:
        // It is shown to the person, and kept.
        if (currency.length > 10) throw Web.unreadable;
        final (code, parts) = _inWhole(currency);
        if (code != wanted.ref!.currency) {
          throw SourceException(
            'has “${wanted.ref!.symbol}” in $code and not in ${wanted.ref!.currency}, so it may be '
            'another share.',
          );
        }
        return [
          for (final value in values.take(_most))
            if (value case {'datetime': final String time, 'close': final close})
              if ((Day.tryParse(time.split(' ').first), priceFrom(close))
                  case (final day?, final number?) when wanted.includes(day))
                FoundPrice(wanted.of, (number / parts).trimmed, code, day, source: id),
        ];
      default:
        throw Web.unreadable;
    }
  }

  /// How many days it gives at once.
  static const _most = 5000;

  static final _marketCode = RegExp(r'^X[A-Z]{3}$');

  /// London has prices in pence, and a few others in cents too.
  static (String code, Decimal parts) _inWhole(String currency) => switch (currency) {
    'GBp' || 'GBX' => ('GBP', _hundred),
    'ILA' => ('ILS', _hundred),
    'ZAc' || 'ZAC' => ('ZAR', _hundred),
    _ => (currency, Decimal.one),
  };
  static final _hundred = Decimal.parse('100');
}

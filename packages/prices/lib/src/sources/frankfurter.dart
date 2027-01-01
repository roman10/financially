import 'package:ledger/ledger.dart' show Day, Decimal;

import '../wanted.dart';
import 'price_source.dart';
import 'web.dart';

/// Exchange rates of central banks, each day since long ago, from frankfurter.dev. It is free, needs
/// no key, and anybody can run one of their own.
///
/// It is always asked for the same currencies and whole years, so it can't tell what anybody has.
class Frankfurter implements PriceSource {
  Frankfurter(this._web, {Uri? address})
    : _address = address ?? Uri.https('api.frankfurter.dev', '/v2/rates');
  final Web _web;
  final Uri _address;

  @override
  String get id => 'frankfurter';
  @override
  String get name => 'Frankfurter';

  static const _base = 'EUR';
  static const _quotes = [
    ...['AED', 'AUD', 'BRL', 'CAD', 'CHF', 'CNY', 'CZK', 'DKK', 'GBP', 'HKD', 'HUF', 'IDR', 'ILS'],
    ...['INR', 'JPY', 'KRW', 'MXN', 'MYR', 'NOK', 'NZD', 'PHP', 'PLN', 'QAR', 'SAR', 'SEK', 'SGD'],
    ...['THB', 'TRY', 'TWD', 'USD', 'VND', 'ZAR'],
  ];

  static bool _isKnown(String? code) => code == _base || _quotes.contains(code);

  @override
  bool has(Wanted wanted) => wanted.ref == null && _isKnown(wanted.of) && _isKnown(wanted.currency);

  @override
  Future<Fetched> fetch(List<Wanted> wanted) async {
    final first = wanted.map((one) => one.from).reduce((a, b) => a.compareTo(b) < 0 ? a : b);
    final last = wanted.map((one) => one.to).reduce((a, b) => a.compareTo(b) > 0 ? a : b);
    final perEuro = <Day, Map<String, Decimal>>{};
    for (var year = first.start.year; year <= last.start.year; year++) {
      final start = Day(year, 1, 1);
      await _fetch(
        from: start.compareTo(first) < 0 ? first : start,
        // Today can be another day there.
        to: year == last.start.year ? null : Day(year, 12, 31),
        into: perEuro,
      );
    }
    return Fetched(
      prices: ratesFrom(perEuro, wanted, source: id),
      done: wanted,
    );
  }

  Future<void> _fetch({
    required Day from,
    required Day? to,
    required Map<Day, Map<String, Decimal>> into,
  }) async {
    final answer = await _web.json(
      _address.replace(
        queryParameters: {
          'from': from.iso,
          'to': ?to?.iso,
          'base': _base,
          'quotes': _quotes.join(','),
        },
      ),
    );
    if (answer is! List) throw Web.unreadable;
    for (final row in answer) {
      if (row case {'date': final String date, 'quote': final String quote, 'rate': final rate}) {
        final day = Day.tryParse(date), number = priceFrom(rate);
        if (day != null && number != null) (into[day] ??= {})[quote] = number;
      }
    }
  }
}

/// The rates that are [wanted], from how much of each currency one euro was on each day.
List<FoundPrice> ratesFrom(
  Map<Day, Map<String, Decimal>> perEuro,
  List<Wanted> wanted, {
  required String source,
}) => [
  for (final MapEntry(key: day, value: rates) in perEuro.entries)
    for (final one in wanted.where((one) => one.includes(day)))
      if ((
            one.of == 'EUR' ? Decimal.one : rates[one.of],
            one.currency == 'EUR' ? Decimal.one : rates[one.currency],
          )
          case (final of?, final currency?))
        if (rounded(currency / of) case final rate when !rate.isZero)
          FoundPrice(one.of, rate, one.currency!, day, source: source),
];

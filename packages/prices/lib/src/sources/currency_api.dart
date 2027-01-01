import 'package:ledger/ledger.dart' show Day, Decimal;

import '../currencies.dart';
import '../wanted.dart';
import 'frankfurter.dart';
import 'price_source.dart';
import 'web.dart';

/// Exchange rates of nearly every currency, from the free files of fawazahmed0/exchange-api. Each has
/// one day, so this only gets the last day of each month, for when nothing better can be reached.
///
/// Everybody gets the same files, so nobody can tell from them what anybody has.
class CurrencyApi implements PriceSource {
  const CurrencyApi(this._web);
  final Web _web;

  @override
  String get id => 'currency-api';
  @override
  String get name => 'Currency API';

  /// The first day that there is a file for.
  static final _first = Day(2024, 3, 2);

  @override
  bool has(Wanted wanted) => wanted.ref == null && wanted.to.compareTo(_first) >= 0;

  @override
  Future<Fetched> fetch(List<Wanted> wanted) async {
    final from = wanted.map((one) => one.from).reduce((a, b) => a.compareTo(b) < 0 ? a : b);
    final to = wanted.map((one) => one.to).reduce((a, b) => a.compareTo(b) > 0 ? a : b);
    final perEuro = <Day, Map<String, Decimal>>{};
    // The newest first, because it says the most.
    await _fetch('latest', perEuro);
    for (
      var day = Day(to.start.year, to.start.month, 1).addDays(-1);
      day.compareTo(from) >= 0 && day.compareTo(_first) >= 0;
      day = Day(day.start.year, day.start.month, 1).addDays(-1)
    ) {
      try {
        await _fetch(day.iso, perEuro);
      } on SourceException {
        // What it gave already is still good.
        break;
      }
    }
    // Not done, so that the days in between are asked for again.
    return Fetched(prices: ratesFrom(perEuro, wanted, source: id));
  }

  Future<void> _fetch(String day, Map<Day, Map<String, Decimal>> into) async {
    const path = 'v1/currencies/eur.min.json';
    Object? answer;
    try {
      answer = await _web.json(
        Uri.https('cdn.jsdelivr.net', '/npm/@fawazahmed0/currency-api@$day/$path'),
      );
    } on SourceException {
      answer = await _web.json(Uri.https('$day.currency-api.pages.dev', '/$path'));
    }
    if (answer case {'date': final String date, 'eur': final Map<String, Object?> rates}) {
      final about = Day.tryParse(date);
      if (about == null) throw Web.unreadable;
      into[about] = {
        for (final MapEntry(key: code, value: rate) in rates.entries)
          if (isCurrency(code.toUpperCase())) code.toUpperCase(): ?priceFrom(rate),
      };
    } else {
      throw Web.unreadable;
    }
  }
}
